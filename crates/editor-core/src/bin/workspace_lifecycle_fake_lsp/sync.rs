//! A protocol-side mirror for the negotiated document synchronization tests.

use std::collections::HashMap;
use std::io::BufRead;
use std::path::Path;

use serde_json::{json, Value};

pub(super) fn run(
    reader: &mut impl BufRead,
    encoding: &str,
    sync: u32,
    trace: &Path,
    read: impl Fn(&mut dyn BufRead) -> Option<Value>,
    notify: impl Fn(&Value),
) {
    let mut documents: HashMap<String, (i64, String)> = HashMap::new();
    let mut target_uri = String::new();
    while let Some(message) = read(reader) {
        let method = message["method"].as_str().unwrap_or_default();
        let reply = |result: Value| {
            notify(&json!({"jsonrpc": "2.0", "id": message["id"], "result": result}));
        };
        let params = &message["params"];
        match method {
            "initialize" => {
                target_uri = format!(
                    "{}/other%20file.rs",
                    params["rootUri"].as_str().unwrap().trim_end_matches('/')
                );
                let offered = &params["capabilities"]["general"]["positionEncodings"];
                assert!(offered.as_array().unwrap().contains(&json!(encoding)));
                reply(json!({"capabilities": {
                    "positionEncoding": encoding,
                    "textDocumentSync": {"openClose": true,"change": sync,"save": {"includeText": true}},
                    "definitionProvider": true,
                    "semanticTokensProvider": {"legend": {"tokenTypes": ["function"], "tokenModifiers": []}, "full": true},
                }}));
            }
            "textDocument/didOpen" => {
                let document = &params["textDocument"];
                let uri = document["uri"].as_str().unwrap();
                let version = document["version"].as_i64().unwrap();
                let text = document["text"].as_str().unwrap();
                assert!(documents
                    .insert(uri.to_owned(), (version, text.to_owned()))
                    .is_none());
                report_diagnostic(uri, version, text, encoding, &notify);
                record(trace, &message);
            }
            "textDocument/didChange" => {
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let version = params["textDocument"]["version"].as_i64().unwrap();
                let (before, text) = documents.get_mut(uri).unwrap();
                assert!(version > *before);
                for change in params["contentChanges"].as_array().unwrap() {
                    let new_text = change["text"].as_str().unwrap();
                    match (sync, change.get("range")) {
                        (1, None) => *text = new_text.to_owned(),
                        (2, Some(range)) => {
                            let start = byte_at(text, &range["start"], encoding);
                            let end = byte_at(text, &range["end"], encoding);
                            text.replace_range(start..end, new_text);
                        }
                        _ => panic!("unexpected change shape: {message}"),
                    }
                }
                *before = version;
                report_diagnostic(uri, version, text, encoding, &notify);
                record(trace, &message);
            }
            "textDocument/didSave" => {
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                assert_eq!(params["text"], documents[uri].1);
                record(trace, &message);
            }
            "textDocument/didClose" => {
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                assert!(documents.remove(uri).is_some());
                record(trace, &message);
            }
            "textDocument/definition" => {
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = &documents[uri].1;
                let mark = text.find("MARK").unwrap();
                assert_eq!(byte_at(text, &params["position"], encoding), mark);
                let range = marker_range(text, encoding).unwrap();
                let target_range = marker_range("👩‍💻e\u{301} MARK", encoding).unwrap();
                reply(json!([
                    {"uri": uri, "range": range},
                    {"targetUri": target_uri, "targetRange": target_range, "targetSelectionRange": target_range},
                ]));
                record(trace, &message);
            }
            "textDocument/semanticTokens/full" => {
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let range = marker_range(&documents[uri].1, encoding).unwrap();
                reply(json!({"data": [0, range["start"]["character"], 4, 0, 0]}));
            }
            "test/mirror" => {
                let uri = params["uri"].as_str().unwrap();
                reply(documents.get(uri).map_or(
                    Value::Null,
                    |(version, text)| json!({"version": version, "text": text}),
                ));
            }
            "test/disconnect" => {
                reply(json!(true));
                break;
            }
            "shutdown" => reply(Value::Null),
            "exit" => break,
            _ => {}
        }
    }
}

fn units(text: &str, encoding: &str) -> usize {
    match encoding {
        "utf-8" => text.len(),
        "utf-16" => text.encode_utf16().count(),
        "utf-32" => text.chars().count(),
        _ => panic!("invalid test encoding {encoding}"),
    }
}

fn byte_at(text: &str, position: &Value, encoding: &str) -> usize {
    let wanted_line = position["line"].as_u64().unwrap() as usize;
    let wanted_column = position["character"].as_u64().unwrap() as usize;
    let mut start = 0;
    for _ in 0..wanted_line {
        let end = start + text[start..].find(['\r', '\n']).expect("valid line");
        start = end
            + if text[end..].starts_with("\r\n") {
                2
            } else {
                1
            };
    }
    let line = text[start..].split(['\r', '\n']).next().unwrap();
    let index = line
        .char_indices()
        .map(|(byte, _)| byte)
        .chain(std::iter::once(line.len()))
        .find(|byte| units(&line[..*byte], encoding) == wanted_column)
        .expect("valid column");
    start + index
}

fn marker_range(text: &str, encoding: &str) -> Option<Value> {
    let mark = text.find("MARK")?;
    let prefix = &text[..mark];
    assert!(!prefix.contains(['\r', '\n']));
    Some(json!({
        "start": {"line": 0, "character": units(prefix, encoding)},
        "end": {"line": 0, "character": units(&text[..mark + 4], encoding)},
    }))
}

fn report_diagnostic(
    uri: &str,
    version: i64,
    text: &str,
    encoding: &str,
    notify: &impl Fn(&Value),
) {
    if let Some(range) = marker_range(text, encoding) {
        notify(&json!({
            "jsonrpc": "2.0", "method": "textDocument/publishDiagnostics",
            "params": {"uri": uri, "version": version, "diagnostics": [
                {"range": range, "message": "mirrored marker"}
            ]},
        }));
    }
}

fn record(trace: &Path, message: &Value) {
    use std::io::Write;
    let mut file = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(trace)
        .unwrap();
    writeln!(file, "{message}").unwrap();
}
