//! A ticket exists before dispatch to the worker isolate so closing a root
//! can cancel even a probe which has not started running yet.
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
    running: bool,
    cancelled: Arc<AtomicBool>,
}

fn dispatch(request: Request) -> Result<Value, &'static str> {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    static TICKETS: OnceLock<Mutex<HashMap<u64, Ticket>>> = OnceLock::new();
    let tickets = TICKETS.get_or_init(Default::default);
    let mut active = tickets.lock().map_err(|_| "Internal")?;
    match request {
        Request::Begin => {
            if active.len() >= 32 {
                return Err("GitProbeBusy");
            }
            let ticket = NEXT.fetch_add(1, Ordering::Relaxed);
            active.insert(ticket, Ticket::default());
            Ok(json!({"ok":true,"ticket":ticket}))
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
        Request::Run { ticket, options } => {
            let Some(probe) = active.get_mut(&ticket) else {
                return Ok(json!({"ok":true,"status":"cancelled"}));
            };
            if probe.running {
                return Err("GitProbeBusy");
            }
            probe.running = true;
            let cancelled = probe.cancelled.clone();
            drop(active);
            let detection = std::panic::catch_unwind(|| editor_git::probe(options, &cancelled));
            tickets.lock().map_err(|_| "Internal")?.remove(&ticket);
            let mut reply = json!(detection.map_err(|_| "Internal")?);
            reply["ok"] = Value::Bool(true);
            Ok(reply)
        }
    }
}

/// Only the run action performs IO. Always dispatch it off the UI thread.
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
    fn cancellation_before_dispatch_prevents_spawn() {
        let ticket = dispatch(Request::Begin).unwrap()["ticket"]
            .as_u64()
            .unwrap();
        dispatch(Request::Cancel { ticket }).unwrap();
        let run=serde_json::from_value(json!({"action":"run","ticket":ticket,"enabled":true,"paths":["工具 😀\r\n"],"excludedRoots":[]})).unwrap();
        assert_eq!(dispatch(run).unwrap()["status"], "cancelled");
    }
}
