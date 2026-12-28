//! A single authenticated loopback endpoint per supervised Git invocation.
//! The runner polls it alongside its child. No server threads, files or
//! process-global environment changes survive a command.
mod description;
mod ssh;
mod terminal;
pub(crate) use description::server;

use crate::{Diagnostic, Failure};
use serde::Serialize;
use std::{
    env,
    io::{self, IsTerminal, Read, Write},
    net::{Ipv4Addr, SocketAddrV4, TcpListener, TcpStream},
    path::Path,
    process::Command,
    sync::{
        atomic::{AtomicBool, Ordering},
        Mutex,
    },
    time::{Duration, Instant},
};

const PORT: &str = "ALULA_GIT_ASKPASS_PORT";
const TOKEN: &str = "ALULA_GIT_ASKPASS_TOKEN";
const KEY: usize = 64;
const LIMIT: usize = 4096;
const FRAME: usize = KEY + 1 + LIMIT;
const MAX_REQUESTS: usize = 8;
const WAIT: Duration = Duration::from_secs(120);

#[derive(Clone, Serialize)]
pub struct Prompt {
    pub id: u64,
    pub pid: u32,
    pub kind: &'static str,
    pub host: String,
    // Set only by the supervised HTTPS endpoint after matching the target.
    // A local child or a terminal can supply convincing prompt text too.
    pub https: bool,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub fingerprint: String,
}

#[derive(Default)]
enum State {
    #[default]
    New,
    Idle,
    Pending {
        prompt: Prompt,
        claimed: bool,
        expires: Instant,
    },
    Answered(Option<Sensitive>),
    Closed,
}

struct Sensitive {
    text: String,
    username: bool,
}

#[derive(Default)]
pub struct Askpass {
    state: Mutex<State>,
    used: AtomicBool,
}

impl Askpass {
    pub fn used(&self) -> bool {
        self.used.load(Ordering::Acquire)
    }
    pub fn take_prompt(&self) -> Option<Prompt> {
        let mut state = self.state.lock().ok()?;
        let State::Pending {
            prompt,
            claimed,
            expires,
        } = &mut *state
        else {
            return None;
        };
        if *claimed || Instant::now() >= *expires {
            return None;
        }
        *claimed = true;
        Some(prompt.clone())
    }
    pub fn finish(&self, id: u64, answer: Option<String>) -> bool {
        let Ok(mut state) = self.state.lock() else {
            return false;
        };
        let State::Pending {
            prompt,
            claimed: true,
            expires,
        } = &*state
        else {
            return false;
        };
        if prompt.id != id
            || Instant::now() >= *expires
            || answer.as_ref().is_some_and(|s| {
                s.len() > LIMIT
                    || s.contains(['\0', '\r', '\n'])
                    || (prompt.kind == "confirm" && !matches!(s.as_str(), "yes" | "no"))
            })
        {
            return false;
        }
        *state = State::Answered(answer.map(|text| Sensitive {
            text,
            username: prompt.kind == "username",
        }));
        true
    }

    fn offer(&self, mut prompt: Prompt, expires: Instant) -> Result<(), Failure> {
        let mut bytes = [0u8; 8];
        getrandom::fill(&mut bytes).map_err(|_| Failure::Unavailable)?;
        prompt.id = (u64::from_le_bytes(bytes) >> 1) | 1;
        let mut state = self.state.lock().map_err(|_| Failure::Unavailable)?;
        if !matches!(*state, State::Idle) {
            return Err(Failure::Invalid);
        }
        *state = State::Pending {
            prompt,
            claimed: false,
            expires,
        };
        self.used.store(true, Ordering::Release);
        Ok(())
    }

    fn reply(&self) -> Option<Option<Sensitive>> {
        let mut state = self.state.lock().ok()?;
        let State::Answered(answer) = &mut *state else {
            return None;
        };
        let answer = answer.take();
        *state = State::Idle;
        Some(answer)
    }
}

struct Connection {
    socket: TcpStream,
    frame: Vec<u8>,
    read: usize,
    expires: Instant,
}

#[derive(Default)]
struct HttpsPrompts {
    host: String,
    username: bool,
    password: bool,
}

impl HttpsPrompts {
    // Git may already have a username from a helper. Do not retry either
    // question or send a response to a different host, protocol or port.
    fn accept(&mut self, text: &str, prompt: &mut Prompt) -> bool {
        fn canonical(host: &str) -> &str {
            host.strip_suffix(":443").unwrap_or(host)
        }
        if self.password || canonical(&self.host) != canonical(&prompt.host) {
            return false;
        }
        let text = text.trim().to_ascii_lowercase();
        match prompt.kind {
            "username" if !self.username && text.starts_with("username for 'https://") => {
                self.username = true
            }
            "password" if text.starts_with("password for 'https://") => self.password = true,
            _ => return false,
        }
        prompt.host.clone_from(&self.host);
        prompt.https = true;
        true
    }
}

pub(crate) struct Endpoint<'a> {
    owner: &'a Askpass,
    listener: Option<TcpListener>,
    key: String,
    connection: Option<Connection>,
    private: Vec<Sensitive>,
    declined: bool,
    https: Option<HttpsPrompts>,
    ssh: Option<ssh::SshPrompts>,
    rejected: Option<Diagnostic>,
}

impl<'a> Endpoint<'a> {
    pub fn open(cmd: &mut Command, owner: &'a Askpass, helper: &Path) -> Result<Self, Failure> {
        let name = if cfg!(windows) {
            "alula-askpass.exe"
        } else {
            "alula-askpass"
        };
        let path = helper.to_str().ok_or(Failure::Invalid)?;
        if !helper.is_absolute()
            || helper.file_name().is_none_or(|s| s != name)
            || path.contains(['\0', '\r', '\n'])
            || !helper.symlink_metadata().is_ok_and(|m| m.is_file())
        {
            return Err(Failure::Invalid);
        }
        let listener =
            TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).map_err(|_| Failure::Unavailable)?;
        listener
            .set_nonblocking(true)
            .map_err(|_| Failure::Unavailable)?;
        let port = listener
            .local_addr()
            .map_err(|_| Failure::Unavailable)?
            .port();
        let mut bytes = [0u8; 32];
        getrandom::fill(&mut bytes).map_err(|_| Failure::Unavailable)?;
        let key: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
        let mut state = owner.state.lock().map_err(|_| Failure::Unavailable)?;
        if !matches!(*state, State::New) {
            return Err(Failure::Invalid);
        }
        *state = State::Idle;
        // Both Git and OpenSSH take the literal executable path. Quoting it
        // as a shell fragment breaks paths containing spaces and apostrophes.
        cmd.env("GIT_ASKPASS", path)
            .env("SSH_ASKPASS", path)
            .env("SSH_ASKPASS_REQUIRE", "force")
            .env_remove("SSH_ASKPASS_PROMPT")
            .env(PORT, port.to_string())
            .env(TOKEN, &key);
        Ok(Self {
            owner,
            listener: Some(listener),
            key,
            connection: None,
            private: Vec::new(),
            declined: false,
            https: None,
            ssh: None,
            rejected: None,
        })
    }

    pub fn require_https(&mut self, host: &str) {
        self.https = Some(HttpsPrompts {
            host: host.to_owned(),
            ..HttpsPrompts::default()
        });
    }

    pub fn require_ssh(&mut self, host: &str) {
        self.ssh = Some(ssh::SshPrompts::new(host));
    }

    pub fn rejected(&mut self) -> Option<Diagnostic> {
        self.rejected.take()
    }

    fn close(&mut self) {
        self.listener.take();
        self.connection.take();
        if let Ok(mut state) = self.owner.state.lock() {
            *state = State::Closed;
        }
    }

    pub fn declined(&self) -> bool {
        self.declined
    }

    pub fn poll(&mut self, pid: u32, cancelled: bool, deadline: Instant) -> Result<(), Failure> {
        let Some(listener) = &self.listener else {
            return Ok(());
        };
        if cancelled {
            self.close();
            return Ok(());
        }
        if self.connection.is_none() {
            let socket = match listener.accept() {
                Ok((socket, _)) => socket,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(()),
                Err(_) => return Err(Failure::Unavailable),
            };
            socket
                .set_nonblocking(true)
                .map_err(|_| Failure::Unavailable)?;
            self.connection = Some(Connection {
                socket,
                frame: vec![0; FRAME],
                read: 0,
                expires: Instant::now() + Duration::from_secs(1),
            });
        }
        let Some(peer) = self.connection.as_mut() else {
            return Ok(());
        };
        if peer.read < FRAME {
            if Instant::now() >= peer.expires {
                self.connection.take();
                return Ok(());
            }
            match peer.socket.read(&mut peer.frame[peer.read..]) {
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(()),
                Ok(0) | Err(_) => {
                    self.connection.take();
                    return Ok(());
                }
                Ok(n) => peer.read += n,
            }
            if peer.read < FRAME {
                return Ok(());
            }
            if peer.frame[..KEY] != *self.key.as_bytes() || peer.frame[KEY] > 1 {
                self.connection.take();
                return Ok(());
            }
            if self.private.len() >= MAX_REQUESTS * 2 {
                return Err(Failure::OutputLimit);
            }
            let text = std::str::from_utf8(&peer.frame[KEY + 1..])
                .map_err(|_| Failure::Invalid)?
                .trim_end_matches('\0');
            peer.expires = deadline.min(Instant::now() + WAIT);
            let mut prompt = description::describe(0, pid, text, peer.frame[KEY] != 0);
            if self
                .https
                .as_mut()
                .is_some_and(|p| !p.accept(text, &mut prompt))
            {
                self.rejected = Some(Diagnostic::Authentication);
                self.close();
                return Ok(());
            }
            if let Some(ssh) = &mut self.ssh {
                let repeated = self
                    .private
                    .iter()
                    .step_by(2)
                    .any(|entry| entry.text == text.trim());
                if let Err(reason) = ssh.accept(&mut prompt, repeated) {
                    self.rejected = Some(reason);
                    self.close();
                    return Ok(());
                }
            }
            self.owner.offer(prompt, peer.expires)?;
            self.private.push(Sensitive {
                text: text.trim().to_owned(),
                username: false,
            });
            peer.frame.fill(0);
            return Ok(());
        }
        if Instant::now() >= peer.expires {
            return Err(Failure::Timeout);
        }
        // A helper which has gone away must not leave a reusable reply slot.
        if !matches!(peer.socket.peek(&mut [0u8; 1]), Err(e) if e.kind() == io::ErrorKind::WouldBlock)
        {
            self.declined = true;
            self.close();
            return Ok(());
        }
        let Some(answer) = self.owner.reply() else {
            return Ok(());
        };
        let Some(answer) = answer else {
            self.declined = true;
            self.close();
            return Ok(());
        };
        let sent = || -> io::Result<()> {
            peer.socket.set_nonblocking(false)?;
            peer.socket
                .set_write_timeout(Some(Duration::from_millis(250)))?;
            let mut stream = &peer.socket;
            stream.write_all(&(answer.text.len() as u16).to_be_bytes())?;
            stream.write_all(answer.text.as_bytes())
        };
        sent().map_err(|_| Failure::Unavailable)?;
        if self.ssh.as_ref().is_some_and(|ssh| ssh.confirming) && answer.text == "no" {
            self.rejected = Some(Diagnostic::HostKeyRejected);
            self.close();
        }
        self.private.push(answer);
        self.connection.take();
        Ok(())
    }

    // Preserve ordinary Git results. An untrusted helper can echo the prompt
    // or response in either stream; never return such output over the FFI.
    pub fn redact(&self, bytes: &mut Vec<u8>) -> bool {
        let text = String::from_utf8_lossy(bytes);
        let echoed = text.contains(&self.key)
            || self.private.iter().any(|entry| {
                let value = entry.text.as_str();
                if !entry.username && value.len() >= 4 {
                    text.contains(value)
                } else {
                    // Usernames can also be branch names and short answers
                    // occur naturally within ordinary filenames.
                    !value.is_empty()
                        && text.split(['\n', '\r', '\0']).any(|line| {
                            line == value
                                || line.strip_prefix("username=") == Some(value)
                                || line.strip_prefix("password=") == Some(value)
                        })
                }
            });
        if echoed {
            bytes.clear();
        }
        echoed
    }
}

impl Drop for Endpoint<'_> {
    fn drop(&mut self) {
        self.close();
    }
}

// Invoked only by the standalone askpass executable. Its sole successful
// output is the response line on the pipe Git or SSH provided.
pub fn run_helper() -> io::Result<()> {
    // Even a partial SCM environment belongs to the supervised request.
    // Never fall back to an unrelated terminal if that request is invalid.
    if env::var_os(PORT).is_none()
        && env::var_os(TOKEN).is_none()
        && env::var_os(terminal::PORT).is_some()
    {
        return terminal::run();
    }
    let invalid = || io::Error::from(io::ErrorKind::InvalidInput);
    let mut args = env::args_os().skip(1);
    let prompt = args
        .next()
        .and_then(|s| s.into_string().ok())
        .ok_or_else(invalid)?;
    let key = env::var(TOKEN).map_err(|_| invalid())?;
    let port = env::var(PORT)
        .ok()
        .and_then(|s| s.parse().ok())
        .ok_or_else(invalid)?;
    if args.next().is_some()
        || key.len() != KEY
        || prompt.len() > LIMIT
        || io::stdout().is_terminal()
    {
        return Err(invalid());
    }
    let confirm = env::var("SSH_ASKPASS_PROMPT").is_ok_and(|s| s == "confirm");
    let mut frame = [0u8; FRAME];
    frame[..KEY].copy_from_slice(key.as_bytes());
    frame[KEY] = u8::from(confirm);
    frame[KEY + 1..KEY + 1 + prompt.len()].copy_from_slice(prompt.as_bytes());
    let mut socket = TcpStream::connect_timeout(
        &SocketAddrV4::new(Ipv4Addr::LOCALHOST, port).into(),
        Duration::from_secs(2),
    )?;
    socket.set_read_timeout(Some(WAIT + Duration::from_secs(2)))?;
    socket.set_write_timeout(Some(Duration::from_secs(2)))?;
    socket.write_all(&frame)?;
    let mut size = [0u8; 2];
    socket.read_exact(&mut size)?;
    let size = u16::from_be_bytes(size) as usize;
    if size > LIMIT {
        return Err(invalid());
    }
    let mut answer = vec![0u8; size];
    socket.read_exact(&mut answer)?;
    if confirm && answer != b"yes" {
        return Err(invalid());
    }
    let mut stdout = io::stdout().lock();
    stdout.write_all(&answer)?;
    stdout.write_all(b"\n")
}
