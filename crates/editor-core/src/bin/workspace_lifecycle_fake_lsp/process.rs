use std::{
    io::{BufRead, Write},
    path::Path,
    process::{Command, Stdio},
    thread,
    time::Duration,
};

use serde_json::json;

use super::{read_message, send};

pub(super) fn run(reader: &mut impl BufRead, root: &Path, mode: &str) {
    if mode == "child" {
        thread::sleep(Duration::from_secs(30));
        return;
    }

    let mut child = None;
    while let Some(message) = read_message(reader) {
        let method = message["method"].as_str().unwrap_or_default();
        let id = &message["id"];
        match method {
            "initialize" => {
                let descendant = Command::new(std::env::current_exe().unwrap())
                    .arg(root)
                    .arg("process:child")
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn()
                    .unwrap();
                std::fs::write(
                    root.join("pids"),
                    format!("{} {}", std::process::id(), descendant.id()),
                )
                .unwrap();
                child = Some(descendant);
                match mode {
                    "hang-start" => continue,
                    "oversized" => {
                        let mut output = std::io::stdout().lock();
                        output
                            .write_all(b"Content-Length: 40000000\r\n\r\n")
                            .unwrap();
                        output.flush().unwrap();
                        continue;
                    }
                    _ => send(&json!({
                        "jsonrpc":"2.0", "id":id, "result":{"capabilities":{"textDocumentSync":1}},
                    })),
                }
            }
            "test/flood" => {
                let burst = json!({
                    "jsonrpc":"2.0","method":"window/logMessage",
                    "params":{"type":4,"message":"x".repeat(4096)},
                });
                for _ in 0..768 {
                    send(&burst);
                }
                send(&json!({"jsonrpc":"2.0","id":id,"result":768}));
            }
            "test/crash" => std::process::exit(47),
            "shutdown" => send(&json!({"jsonrpc":"2.0","id":id,"result":null})),
            "exit" if mode != "refuse-exit" => break,
            _ => {}
        }
    }
    if let Some(mut child) = child {
        let _ = child.kill();
        let _ = child.wait();
    }
}
