//! One invocation of the terminal Git helper. Authenticate the workbench
//! before disclosing a prompt's destination or the editor buffer.
mod editor;

use super::{description, LIMIT};
use serde::Serialize;
use std::{
    env,
    io::{self, IsTerminal, Read, Write},
    net::{Ipv4Addr, SocketAddrV4, TcpStream},
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

pub(super) const PORT: &str = "ALULA_GIT_TERMINAL_PORT";
const MESSAGE_LIMIT: usize = 1024 * 1024;
const FRAME_LIMIT: usize = 8 * MESSAGE_LIMIT;
const SETUP: Duration = Duration::from_secs(2);

#[derive(Serialize)]
struct Request<'a> {
    kind: &'static str,
    pid: u32,
    root: &'a str,
    host: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    text: Option<&'a str>,
}

fn invalid() -> io::Error {
    io::ErrorKind::InvalidInput.into()
}

fn root_dir(root: &str) -> io::Result<PathBuf> {
    let path = Path::new(root);
    if !path.is_absolute() || !path.symlink_metadata()?.is_dir() {
        return Err(invalid());
    }
    let path = path.canonicalize()?;
    if !env::current_dir()?.canonicalize()?.starts_with(&path) {
        return Err(invalid());
    }
    Ok(path)
}

pub(super) fn run() -> io::Result<()> {
    let root = env::var("ALULA_GIT_TERMINAL_ROOT").map_err(|_| invalid())?;
    let dir = root_dir(&root)?;
    let pid = std::process::id();
    let mut args = env::args_os().skip(1);
    let arg = args.next().ok_or_else(invalid)?;
    if arg == "--terminal-editor" {
        let target = args.next().ok_or_else(invalid)?;
        if args.next().is_some() {
            return Err(invalid());
        }
        let mut file = editor::Editor::open(&dir, Path::new(&target))?;
        let answer = exchange(
            Request {
                kind: "editor",
                pid,
                root: &root,
                host: "",
                text: Some(&file.text),
            },
            MESSAGE_LIMIT,
        )?;
        if root_dir(&root)? != dir {
            return Err(invalid());
        }
        return file.write(&answer);
    }

    let input = arg.to_str().ok_or_else(invalid)?;
    let lower = input.trim().to_ascii_lowercase();
    if args.next().is_some()
        || input.len() > LIMIT
        || io::stdout().is_terminal()
        || env::var_os("SSH_ASKPASS_PROMPT").is_some()
        || input.contains(['\r', '\n'])
        || !(lower.starts_with("username for ") || lower.starts_with("password for "))
        || lower.contains("ssh://")
    {
        return Err(invalid());
    }
    let prompt = description::describe(0, pid, input, false);
    if !matches!(prompt.kind, "username" | "password") {
        return Err(invalid());
    }
    let answer = exchange(
        Request {
            kind: prompt.kind,
            pid,
            root: &root,
            host: &prompt.host,
            text: None,
        },
        LIMIT,
    )?;
    if answer.contains(['\r', '\n']) || root_dir(&root)? != dir {
        return Err(invalid());
    }
    let mut out = io::stdout().lock();
    out.write_all(answer.as_bytes())?;
    out.write_all(b"\n")
}

// Recompute the remaining time for every partial read. A peer sending one
// byte at a time cannot extend the total waiting period.
fn read_until(socket: &mut TcpStream, mut bytes: &mut [u8], deadline: Instant) -> io::Result<()> {
    while !bytes.is_empty() {
        let left = deadline
            .checked_duration_since(Instant::now())
            .ok_or(io::ErrorKind::TimedOut)?;
        socket.set_read_timeout(Some(left))?;
        let count = socket.read(bytes)?;
        if count == 0 {
            return Err(io::ErrorKind::UnexpectedEof.into());
        }
        bytes = &mut bytes[count..];
    }
    Ok(())
}

fn exchange(request: Request<'_>, limit: usize) -> io::Result<String> {
    let port = env::var(PORT)
        .ok()
        .and_then(|v| v.parse::<u16>().ok())
        .filter(|&v| v > 0)
        .ok_or_else(invalid)?;
    let token = env::var("ALULA_GIT_TERMINAL_TOKEN").map_err(|_| invalid())?;
    if token.len() != 128 || !token.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(invalid());
    }
    let payload = serde_json::to_vec(&request).map_err(|_| invalid())?;
    if payload.len() > FRAME_LIMIT {
        return Err(invalid());
    }
    let mut socket =
        TcpStream::connect_timeout(&SocketAddrV4::new(Ipv4Addr::LOCALHOST, port).into(), SETUP)?;
    socket.set_write_timeout(Some(SETUP))?;
    socket.write_all(&token.as_bytes()[..64])?;
    let mut proof = [0u8; 64];
    read_until(&mut socket, &mut proof, Instant::now() + SETUP)?;
    if proof != token.as_bytes()[64..] {
        return Err(invalid());
    }
    socket.write_all(&(payload.len() as u32).to_be_bytes())?;
    socket.write_all(&payload)?;
    let deadline = Instant::now() + Duration::from_secs(302);
    let mut length = [0u8; 4];
    read_until(&mut socket, &mut length, deadline)?;
    let length = u32::from_be_bytes(length) as usize;
    if length > limit {
        return Err(invalid());
    }
    let mut data = vec![0; length];
    read_until(&mut socket, &mut data, deadline)?;
    if data.contains(&0) {
        return Err(invalid());
    }
    String::from_utf8(data).map_err(|_| invalid())
}
