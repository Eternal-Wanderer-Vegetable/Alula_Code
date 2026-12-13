use std::{io::BufRead, path::Path, thread, time::Duration};

use serde_json::{json, Value};

use super::{read_message, send};

pub(super) fn run(reader: &mut impl BufRead, directory: &Path) {
    let mut late = Vec::new();
    let mut stalled = 0;
    let mut cancellations = 0;
    let mut text_bytes = 0;
    let mut saves = 0;
    while let Some(message) = read_message(reader) {
        let method = message["method"].as_str().unwrap_or_default();
        let id = &message["id"];
        let params = &message["params"];
        let result = match method {
            "initialize" => json!({"capabilities":{
                "textDocumentSync":{"openClose":true,"change":1,"save":true},
                "definitionProvider":true,
            }}),
            "textDocument/didChange" => {
                text_bytes = params["contentChanges"][0]["text"].as_str().unwrap().len();
                continue;
            }
            "textDocument/didSave" => {
                saves += 1;
                continue;
            }
            "textDocument/definition" => {
                let character = params["position"]["character"].as_u64().unwrap();
                let target = json!({
                    "uri": params["textDocument"]["uri"],
                    "range": {
                        "start":{"line":0,"character":character},
                        "end":{"line":0,"character":character + 1},
                    }
                });
                if character == 0 {
                    late.push((id.clone(), target));
                    continue;
                }
                target
            }
            "test/stall" => {
                stalled += 1;
                continue;
            }
            "$/cancelRequest" => {
                // Acknowledge in the fixture state. Deliberately send no RPC response.
                cancellations += 1;
                continue;
            }
            "test/release" => {
                let released = late.len();
                for (old_id, target) in late.drain(..) {
                    send(&json!({"jsonrpc":"2.0","id":old_id,"result":target}));
                }
                json!(released)
            }
            "test/state" => json!({
                "stalled":stalled,
                "cancellations":cancellations,
                "late":late.len(),
                "textBytes":text_bytes,
                "saves":saves,
            }),
            "test/pause" => {
                send(&json!({"jsonrpc":"2.0","id":id,"result":null}));
                for _ in 0..1200 {
                    if directory.join("resume").exists() {
                        break;
                    }
                    thread::sleep(Duration::from_millis(10));
                }
                continue;
            }
            "shutdown" => Value::Null,
            "exit" => return,
            _ => continue,
        };
        send(&json!({"jsonrpc":"2.0","id":id,"result":result}));
    }
}
