//! Windows session registry. Never hold the registry lock during I/O or teardown.
use super::frame::Frame;
use base64::{engine::general_purpose::STANDARD, Engine};
use editor_terminal::{
    conpty::{
        supervisor::{Limits, TerminalSupervisor},
        BatchOutput, FlowStatus, Launch,
    },
    Exit, Session, SessionKey,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    io::{self, ErrorKind},
    path::PathBuf,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex, MutexGuard, OnceLock,
    },
    time::Duration,
};

#[derive(Deserialize)]
struct Request {
    window: u64,
    terminal: u64,
    generation: u64,
    #[serde(default)]
    handle: u64,
    #[serde(flatten)]
    command: Command,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
enum Command {
    Open {
        workspace: String,
        executable: PathBuf,
        arguments: String,
        cwd: PathBuf,
        environment: Option<std::collections::BTreeMap<String, String>>,
        #[serde(default)]
        inject: bool,
        cols: u16,
        rows: u16,
        scrollback: usize,
    },
    Read {
        timeout: u64,
        #[serde(default)]
        history: bool,
    },
    Write {
        bytes: String,
    },
    Resize {
        cols: u16,
        rows: u16,
    },
    Acknowledge {
        end: u64,
    },
    Scroll {
        lines: i32,
    },
    Status,
    ContentWidth,
    Commands {
        content: u64,
    },
    Find {
        content: u64,
        query: String,
        regex: bool,
        whole: bool,
        sensitive: bool,
    },
    CopyStyled {
        content: u64,
        from: [usize; 2],
        to: [usize; 2],
        column: bool,
    },
    Selection {
        content: u64,
        from: [usize; 2],
        to: [usize; 2],
        unit: String,
        separators: String,
        extract: bool,
    },
    Release,
}

struct Host {
    supervisor: TerminalSupervisor,
    frame: Frame,
    pending: Option<u64>,
}

struct Slot {
    key: SessionKey,
    workspace: String,
    owner: Arc<Mutex<Option<Host>>>,
}

type Registry = HashMap<u64, Slot>;

fn slots() -> MutexGuard<'static, Registry> {
    static SLOTS: OnceLock<Mutex<Registry>> = OnceLock::new();
    SLOTS
        .get_or_init(Mutex::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

fn reserve(
    key: SessionKey,
    workspace: String,
    owner: Arc<Mutex<Option<Host>>>,
) -> Result<(), &'static str> {
    let mut slots = slots();
    let limits = Limits::default();
    if slots
        .values()
        .any(|s| s.key.window == key.window && s.key.terminal == key.terminal)
    {
        return Err("AlreadyExists");
    }
    if slots.len() >= limits.total
        || slots
            .values()
            .filter(|s| s.key.window == key.window)
            .count()
            >= limits.per_window
        || slots.values().filter(|s| s.workspace == workspace).count() >= limits.per_workspace
    {
        return Err("QuotaExceeded");
    }
    slots.insert(
        key.request,
        Slot {
            key,
            workspace,
            owner,
        },
    );
    Ok(())
}

fn error(e: io::Error) -> &'static str {
    match e.kind() {
        ErrorKind::WouldBlock => "WouldBlock",
        ErrorKind::InvalidInput => "InvalidInput",
        ErrorKind::NotFound => "NotFound",
        ErrorKind::PermissionDenied => "PermissionDenied",
        ErrorKind::BrokenPipe => "BrokenPipe",
        ErrorKind::TimedOut => "TimedOut",
        ErrorKind::Unsupported => "UnsupportedPlatform",
        _ => "TerminalIo",
    }
}

fn stats(status: FlowStatus) -> Value {
    let s = status.output;
    json!({"backlog":s.backlog(),"received":s.accepted,"delivered":s.delivered,
        "acknowledged":s.acknowledged,"paused":s.paused,"pauses":s.pauses,"resumes":s.resumes,
        "inputBacklog":status.input.backlog()})
}

impl Host {
    fn execute(&mut self, key: SessionKey, command: Command) -> Result<Value, &'static str> {
        let pty = &mut self.supervisor;
        match command {
            Command::Read { timeout, history } => {
                if self.pending.is_some() {
                    return Err("AckRequired");
                }
                if timeout > 250 {
                    return Err("InvalidTimeout");
                }
                match pty
                    .recv_batch(key, Duration::from_millis(timeout))
                    .map_err(error)?
                {
                    None => Ok(json!({"event":"idle"})),
                    Some(BatchOutput::Bytes(batch)) => {
                        let changes = if history {
                            self.frame.vt.feed_with_history(&batch.bytes)
                        } else {
                            self.frame.vt.feed(&batch.bytes);
                            Default::default()
                        };
                        self.pending = Some(batch.end);
                        let replies = self.frame.vt.take_replies();
                        let mut event = json!({"event":"data","end":batch.end,"bytes":batch.bytes.len(),
                            "frame":self.frame.update(false),"replies":replies});
                        if !changes.is_empty() {
                            event["history"] = json!(changes);
                        }
                        Ok(event)
                    }
                    Some(BatchOutput::Exited(exit, status)) => {
                        self.frame.vt.finish();
                        let code = match exit {
                            Exit::Code(n) => json!({"code":n}),
                            Exit::Signal(n) => json!({"signal":n}),
                        };
                        Ok(
                            json!({"event":"exit","exit":code,"flow":stats(status),"frame":self.frame.update(false)}),
                        )
                    }
                }
            }
            Command::Acknowledge { end } => {
                if self.pending != Some(end) {
                    return Err("InvalidAck");
                }
                pty.acknowledge(key, end).map_err(error)?;
                self.pending = None;
                Ok(json!({"event":"ack","end":end}))
            }
            Command::Write { bytes } => {
                let data = STANDARD.decode(bytes).map_err(|_| "InvalidInput")?;
                pty.write(key, &data).map_err(error)?;
                Ok(json!({"event":"written","bytes":data.len()}))
            }
            Command::Resize { cols, rows } => {
                let size = Frame::size(cols, rows)?;
                pty.resize(key, size).map_err(error)?;
                self.frame.vt.resize(size).map_err(|_| "InvalidSize")?;
                Ok(json!({"event":"resize","frame":self.frame.update(true)}))
            }
            Command::Scroll { lines } => {
                Ok(json!({"event":"scroll","frame":self.frame.scroll(lines)}))
            }
            Command::Commands { content } => self.frame.commands(content),
            Command::Find {
                content,
                query,
                regex,
                whole,
                sensitive,
            } => self.frame.find(content, &query, regex, whole, sensitive),
            Command::CopyStyled {
                content,
                from,
                to,
                column,
            } => self.frame.copy_styled(content, from, to, column),
            Command::Selection {
                content,
                from,
                to,
                unit,
                separators,
                extract,
            } => self
                .frame
                .selection(content, from, to, &unit, &separators, extract),
            Command::ContentWidth => Ok(json!({
                "event": "contentWidth",
                "cols": self.frame.vt.longest_viewport_line(),
            })),
            Command::Status => {
                let mut flow = stats(pty.flow_status(key).map_err(error)?);
                let has_children = pty.has_child_processes(key).ok();
                flow["hasChildProcesses"] = json!(has_children);
                if has_children == Some(true) {
                    flow["childName"] = json!(pty.single_child_name(key));
                }
                Ok(json!({"event":"status","flow":flow}))
            }
            _ => Err("InvalidRequest"),
        }
    }
}

pub(super) fn dispatch(req: Value) -> Result<Value, &'static str> {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    let Request {
        window,
        terminal,
        generation,
        handle,
        command,
    } = serde_json::from_value(req).map_err(|_| "InvalidRequest")?;
    if generation == 0 {
        return Err("InvalidGeneration");
    }
    let mut key = SessionKey {
        window,
        terminal,
        generation,
        request: handle,
    };
    let result = if let Command::Open {
        workspace,
        executable,
        arguments,
        cwd,
        mut environment,
        inject,
        cols,
        rows,
        scrollback,
    } = command
    {
        if handle != 0
            || workspace.is_empty()
            || workspace.len() > 4096
            || !executable.is_absolute()
            || !cwd.is_absolute()
        {
            return Err("InvalidRequest");
        }
        let size = Frame::size(cols, rows)?;
        let mut frame = Frame::new(size)?;
        frame.vt.set_scrollback(scrollback);
        if inject {
            // Only a prepared shell adapter can request injection. No nonce in
            // a Dart object, restart plan, command line or diagnostic response.
            let env = environment.as_mut().ok_or("InvalidRequest")?;
            let mut bytes = [0u8; 16];
            getrandom::fill(&mut bytes).map_err(|_| "RandomUnavailable")?;
            let nonce = format!("{:032x}", u128::from_le_bytes(bytes));
            env.retain(|key, _| {
                !key.eq_ignore_ascii_case("VSCODE_NONCE")
                    && !key.eq_ignore_ascii_case("VSCODE_INJECTION")
            });
            env.insert("VSCODE_INJECTION".into(), "1".into());
            env.insert("VSCODE_NONCE".into(), nonce.clone());
            frame.vt.set_shell_nonce(nonce);
        }
        key.request = NEXT.fetch_add(1, Ordering::Relaxed);
        let owner = Arc::new(Mutex::new(None));
        let mut guard = owner.lock().unwrap();
        reserve(key, workspace.clone(), owner.clone())?;
        let mut supervisor = TerminalSupervisor::new(Limits::default());
        let session = Session::new(key, Some(workspace), size);
        let launch = Launch {
            executable: &executable,
            command_tail: arguments.as_ref(),
            environment: environment.as_ref(),
            cwd: &cwd,
        };
        let pid = match supervisor
            .begin(session, &launch)
            .and_then(|()| supervisor.wait_ready(key))
        {
            Ok(pid) => pid,
            Err(e) => {
                slots().remove(&key.request);
                return Err(error(e));
            }
        };
        let ready = json!({"event":"ready","pid":pid,"frame":frame.update(true)});
        *guard = Some(Host {
            supervisor,
            frame,
            pending: None,
        });
        ready
    } else {
        let owner = {
            let slots = slots();
            match slots.get(&handle) {
                Some(slot) if slot.key == key => Some(Arc::clone(&slot.owner)),
                None if matches!(command, Command::Release) => None,
                _ => return Err("StaleSession"),
            }
        };
        if let Some(owner) = owner {
            let mut guard = owner.lock().unwrap_or_else(|e| e.into_inner());
            if matches!(command, Command::Release) {
                if let Some(mut host) = guard.take() {
                    host.supervisor.close_window(window);
                }
                slots().remove(&handle);
                json!({"event":"released"})
            } else {
                let host = guard.as_mut().ok_or("StaleSession")?;
                let response = host.execute(key, command);
                if host.supervisor.occupied() == 0 {
                    guard.take();
                    slots().remove(&handle);
                }
                response?
            }
        } else {
            json!({"event":"released"})
        }
    };
    Ok(
        json!({"window":window,"terminal":terminal,"generation":generation,"handle":key.request,"result":result}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    fn invoke(mut request: Value) -> Value {
        request["abi"] = json!(crate::ffi::ALULA_ABI_VERSION);
        let c = CString::new(request.to_string()).unwrap();
        // SAFETY: the input remains live. Own, then drop, the fresh result once.
        let result = unsafe { CString::from_raw(super::super::alula_terminal_json(c.as_ptr())) };
        serde_json::from_slice(result.as_bytes()).unwrap()
    }

    #[test]
    fn stale_request_cannot_access_or_release_the_replacement() {
        let root = PathBuf::from(std::env::var_os("SystemRoot").unwrap());
        let cwd = root.join("System32");
        let mut open = json!({"action":"open","window":835,"terminal":1,"generation":7,"workspace":"fixture",
            "cwd":cwd,"executable":cwd.join("cmd.exe"),"arguments":"/d /q /k","cols":40,"rows":8,"scrollback":0});
        let first = invoke(open.clone());
        assert_eq!(first["data"]["result"]["event"], "ready", "{first}");
        let mut release = json!({"action":"release","window":835,"terminal":1,"generation":7,"handle":first["data"]["handle"]});
        assert_eq!(invoke(open.clone())["error"]["code"], "AlreadyExists");
        for _ in 0..2 {
            assert_eq!(
                invoke(release.clone())["data"]["result"]["event"],
                "released"
            );
        }
        open["generation"] = json!(8);
        let second = invoke(open);
        assert_eq!(second["data"]["result"]["event"], "ready", "{second}");
        assert_eq!(
            invoke(release.clone())["data"]["result"]["event"],
            "released"
        );
        release["handle"] = second["data"]["handle"].clone();
        assert_eq!(invoke(release.clone())["error"]["code"], "StaleSession");
        release["generation"] = json!(8);
        let mut selection = release.clone();
        selection["action"] = json!("selection");
        selection["from"] = json!([0, 0]);
        selection["to"] = json!([1, 0]);
        selection["content"] = second["data"]["result"]["frame"]["content"].clone();
        selection["unit"] = json!("character");
        selection["separators"] = json!(" ");
        selection["extract"] = json!(true);
        assert_eq!(invoke(selection.clone())["data"]["result"]["text"], "");
        let mut find = selection.clone();
        find["action"] = json!("find");
        find["query"] = json!("abc");
        find["regex"] = json!(false);
        find["whole"] = json!(true);
        find["sensitive"] = json!(true);
        assert_eq!(invoke(find.clone())["data"]["result"]["matches"], json!([]));
        find["generation"] = json!(7);
        assert_eq!(invoke(find)["error"]["code"], "StaleSession");
        selection["generation"] = json!(7);
        assert_eq!(invoke(selection)["error"]["code"], "StaleSession");
        let mut width = release.clone();
        width["action"] = json!("contentWidth");
        assert_eq!(invoke(width.clone())["data"]["result"]["cols"], 0);
        width["generation"] = json!(7);
        assert_eq!(invoke(width)["error"]["code"], "StaleSession");
        let mut status = release.clone();
        status["action"] = json!("status");
        assert_eq!(invoke(status.clone())["data"]["result"]["event"], "status");
        assert_eq!(invoke(release)["data"]["result"]["event"], "released");
        assert_eq!(invoke(status)["error"]["code"], "StaleSession");
    }
}
