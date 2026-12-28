//! A ticket exists before dispatch to the worker isolate so closing a root
//! can cancel even a command which has not started running yet.
use super::{err_json, read_c_str, to_c_ptr};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::ffi::c_char;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
enum Request {
    Begin,
    BeginCommand,
    ReadCloneProgress {
        ticket: u64,
    },
    ReadEditor {
        ticket: u64,
    },
    FinishEditor {
        ticket: u64,
        text: Option<String>,
    },
    ReadAskpass {
        ticket: u64,
    },
    FinishAskpass {
        ticket: u64,
        id: u64,
        answer: Option<String>,
    },
    Execute {
        #[serde(default)]
        editor: bool,
        ticket: u64,
        #[serde(default, rename = "logStdout")]
        log_stdout: bool,
        #[serde(default, rename = "retryStamp")]
        retry_stamp: Option<String>,
        #[serde(default, rename = "askpassPath")]
        askpass_path: Option<std::path::PathBuf>,
        #[serde(default, rename = "nonInteractive")]
        non_interactive: bool,
        #[serde(flatten)]
        invocation: editor_git::Invocation,
    },
    Scan {
        ticket: u64,
        options: editor_git::ScanOptions,
    },
    Run {
        ticket: u64,
        #[serde(flatten)]
        options: editor_git::Options,
    },
    Cancel {
        ticket: u64,
    },
}

#[derive(Default)]
struct Ticket {
    command: bool,
    running: bool,
    editor: Arc<editor_git::CommitEditor>,
    askpass: Arc<editor_git::Askpass>,
    cancelled: Arc<AtomicBool>,
    clone_progress: Option<Arc<editor_git::CloneProgress>>,
}

fn dispatch(request: Request) -> Result<Value, &'static str> {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    static TICKETS: OnceLock<Mutex<HashMap<u64, Ticket>>> = OnceLock::new();
    let tickets = TICKETS.get_or_init(Default::default);
    let mut active = tickets.lock().map_err(|_| "Internal")?;
    match request {
        Request::Begin | Request::BeginCommand => {
            let command = matches!(request, Request::BeginCommand);
            if command && active.values().filter(|t| t.command).count() >= 8 {
                return Ok(json!({"ok":true,"status":"busy"}));
            }
            if active.len() >= 32 {
                return Err("GitProbeBusy");
            }
            let ticket = NEXT.fetch_add(1, Ordering::Relaxed);
            active.insert(
                ticket,
                Ticket {
                    command,
                    ..Ticket::default()
                },
            );
            Ok(json!({"ok":true,"ticket":ticket}))
        }
        Request::ReadCloneProgress { ticket } => {
            let sample = active
                .get(&ticket)
                .filter(|t| t.running && !t.cancelled.load(Ordering::Acquire))
                .and_then(|t| t.clone_progress.as_ref())
                .map(|p| p.snapshot());
            drop(active);
            Ok(
                json!({"ok":true,"progress":sample.map(|(phase,percent)| json!({"phase":phase,"percent":percent}))}),
            )
        }
        Request::ReadEditor { ticket } => {
            let text = active
                .get(&ticket)
                .filter(|t| t.running && !t.cancelled.load(Ordering::Acquire))
                .and_then(|t| t.editor.take_text());
            drop(active);
            Ok(json!({"ok":true, "text":text}))
        }
        Request::FinishEditor { ticket, text } => {
            let accepted = active.get(&ticket).is_some_and(|t| {
                t.running && !t.cancelled.load(Ordering::Acquire) && t.editor.finish(text)
            });
            Ok(json!({"ok":true,"accepted":accepted}))
        }
        Request::ReadAskpass { ticket } => {
            let prompt = active
                .get(&ticket)
                .filter(|t| t.running && !t.cancelled.load(Ordering::Acquire))
                .and_then(|t| t.askpass.take_prompt());
            drop(active);
            Ok(json!({"ok":true,"prompt":prompt}))
        }
        Request::FinishAskpass { ticket, id, answer } => {
            let accepted = active.get(&ticket).is_some_and(|t| {
                t.running && !t.cancelled.load(Ordering::Acquire) && t.askpass.finish(id, answer)
            });
            Ok(json!({"ok":true,"accepted":accepted}))
        }
        Request::Cancel { ticket } => {
            if let Some(probe) = active.get(&ticket) {
                probe.cancelled.store(true, Ordering::Release);
                if !probe.running {
                    active.remove(&ticket);
                }
            }
            Ok(json!({"ok":true}))
        }
        Request::Scan { ticket, .. }
        | Request::Run { ticket, .. }
        | Request::Execute { ticket, .. } => {
            let Some(probe) = active.get_mut(&ticket) else {
                return Ok(json!({"ok":true,"status":"cancelled"}));
            };
            if probe.command != matches!(request, Request::Execute { .. }) {
                return Err("InvalidArgument");
            }
            if probe.running {
                return Err("GitProbeBusy");
            }
            if matches!(&request,Request::Execute { invocation,.. } if invocation.args.first().is_some_and(|name|name=="clone"))
            {
                probe.clone_progress = Some(Arc::default());
            }
            let progress = probe.clone_progress.clone();
            probe.running = true;
            let editor = probe.editor.clone();
            let askpass = probe.askpass.clone();
            let cancelled = probe.cancelled.clone();
            drop(active);
            let result = std::panic::catch_unwind(|| match request {
                Request::Scan { options, .. } => match editor_git::scan(options, &cancelled) {
                    Some(result) => json!({"status":"done","result":result}),
                    None => json!({"status":"cancelled"}),
                },
                Request::Run { options, .. } => json!(editor_git::probe(options, &cancelled)),
                Request::Execute {
                    editor: interactive,
                    invocation,
                    log_stdout,
                    retry_stamp,
                    askpass_path,
                    non_interactive,
                    ..
                } => {
                    use base64::{engine::general_purpose::STANDARD, Engine as _};
                    let log_stdout = log_stdout
                        && !matches!(invocation.args.as_slice(),
                        [op,..] if matches!(op.as_str(), "clone" | "fetch" | "pull" | "push") || (op=="remote" && invocation.args.len()>1)
                            || (op=="config" && (invocation.args.get(1).is_some_and(|a|a=="--local")
                                || invocation.args.last().is_some_and(|key|key=="remote.pushDefault" || key.ends_with(".pushRemote")))));
                    match editor_git::execute_with_progress(
                        invocation,
                        retry_stamp.as_deref(),
                        &cancelled,
                        interactive.then_some(&editor),
                        askpass_path.as_deref().map(|path| (askpass.as_ref(), path)),
                        non_interactive,
                        progress,
                    ) {
                        Ok(output) => json!({
                            "status":"done", "pid":output.pid, "exitCode":output.exit_code,
                            "retryStamp":output.retry_stamp,
                            "diagnostic":output.diagnostic.or_else(||editor_git::diagnose(&output.stderr, output.exit_code)),
                            "stdoutPreview":if log_stdout && !askpass.used() && output.command != "ls-remote" {
                                editor_git::stdout_preview(&output.command, &output.stdout)
                            } else { None },
                            "stdout":STANDARD.encode(&output.stdout)
                        }),
                        Err(status) => json!({"status":status}),
                    }
                }
                _ => unreachable!(),
            });
            tickets.lock().map_err(|_| "Internal")?.remove(&ticket);
            let mut reply = result.map_err(|_| "Internal")?;
            reply["ok"] = Value::Bool(true);
            Ok(reply)
        }
    }
}

/// Run, scan and execute perform IO. Always dispatch them off the UI thread.
///
/// # Safety
/// The argument must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_git_probe(request: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| {
        let input = match read_c_str(request) {
            Ok(text) if text.len() <= 128 * 1024 => text,
            Ok(_) => return err_json("RequestTooLarge", Value::Null),
            Err(err) => return err,
        };
        let Ok(request) = serde_json::from_str(input) else {
            return err_json("InvalidArgument", Value::Null);
        };
        match dispatch(request) {
            Ok(value) => to_c_ptr(value.to_string()),
            Err(code) => err_json(code, Value::Null),
        }
    })
    .unwrap_or_else(|_| err_json("Internal", Value::Null))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn command_slots_are_bounded_and_retired_before_dispatch() {
        let reserve = || dispatch(Request::BeginCommand).unwrap();
        let tickets: Vec<_> = (0..8)
            .map(|_| reserve()["ticket"].as_u64().unwrap())
            .collect();
        assert_eq!(reserve()["status"], "busy");
        for ticket in tickets {
            let call = |value| dispatch(serde_json::from_value(value).unwrap()).unwrap();
            let read = || call(json!({"action":"readAskpass","ticket":ticket}));
            let sample = || call(json!({"action":"readCloneProgress","ticket":ticket}));
            assert_eq!(sample(), json!({"ok":true,"progress":null}));
            assert_eq!(read(), json!({"ok":true,"prompt":null}));
            dispatch(Request::Cancel { ticket }).unwrap();
            assert_eq!(sample(), json!({"ok":true,"progress":null}));
            assert_eq!(read(), json!({"ok":true,"prompt":null}));
            for answer in [None, Some("\u{feff}已过期😀\r\n")] {
                let reply =
                    call(json!({"action":"finishAskpass","ticket":ticket,"id":1,"answer":answer}));
                assert_eq!(reply, json!({"ok":true,"accepted":false}));
            }
            assert!(dispatch(Request::ReadEditor { ticket }).unwrap()["text"].is_null());
            assert_eq!(
                dispatch(Request::FinishEditor {
                    ticket,
                    text: Some("late".into())
                })
                .unwrap()["accepted"],
                false
            );
            let mut input = json!({"action":"execute","ticket":ticket,
                "root":"仓库😀","executable":"missing","args":["commit","-m","\u{feff}e\u{301}👨‍💻\r\n"],
                "askpassPath":"/临时 目录😀/alula-askpass","timeoutMs":10});
            let request = serde_json::from_value(input.clone()).unwrap();
            assert!(matches!(
                request,
                Request::Execute {
                    non_interactive: false,
                    ..
                }
            ));
            assert_eq!(dispatch(request).unwrap()["status"], "cancelled");
            input["nonInteractive"] = json!(true);
            let request = serde_json::from_value(input).unwrap();
            assert!(matches!(
                request,
                Request::Execute {
                    non_interactive: true,
                    ..
                }
            ));
            assert_eq!(dispatch(request).unwrap()["status"], "cancelled");
        }
        let ticket = reserve()["ticket"].as_u64().unwrap();
        dispatch(Request::Cancel { ticket }).unwrap();
    }

    #[test]
    fn scan_ticket_roundtrip_and_cancel() {
        let ticket = || {
            dispatch(Request::Begin).unwrap()["ticket"]
                .as_u64()
                .unwrap()
        };
        let request = |ticket| {
            serde_json::from_value(json!({
                "action":"scan","ticket":ticket,"options":{
                    "folders":[],"ignored":["工具 😀"],"detectEditor":true,
                    "activeFile":"\u{feff}e\u{301}👨‍💻\r\n"
                }
            }))
            .unwrap()
        };
        let reply = dispatch(request(ticket())).unwrap();
        assert_eq!(reply["result"]["candidates"], json!([]));
        assert_eq!(reply["status"], "done");
        let id = ticket();
        dispatch(Request::Cancel { ticket: id }).unwrap();
        assert_eq!(dispatch(request(id)).unwrap()["status"], "cancelled");
    }

    #[test]
    fn cancellation_before_dispatch_prevents_spawn() {
        let ticket = dispatch(Request::Begin).unwrap()["ticket"]
            .as_u64()
            .unwrap();
        dispatch(Request::Cancel { ticket }).unwrap();
        let run=serde_json::from_value(json!({"action":"run","ticket":ticket,"enabled":true,"paths":["工具 😀\r\n"],"excludedRoots":[]})).unwrap();
        assert_eq!(dispatch(run).unwrap()["status"], "cancelled");
    }
}
