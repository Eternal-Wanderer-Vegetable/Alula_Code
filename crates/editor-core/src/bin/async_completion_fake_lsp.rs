//! P01 fixture for asynchronous completion, cancellation, and workspace cleanup.

use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    fs::OpenOptions,
    io::{BufRead, BufReader, Write},
    path::PathBuf,
    sync::{Arc, Condvar, Mutex},
    thread,
    time::{Duration, Instant},
};

fn read_message(reader: &mut impl BufRead) -> Option<Value> {
    let mut content_length = None;
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line).ok()? == 0 {
            return None;
        }
        let line = line.trim_end();
        if line.is_empty() {
            break;
        }
        if let Some(value) = line.strip_prefix("Content-Length:") {
            content_length = value.trim().parse::<usize>().ok();
        }
    }
    let mut body = vec![0; content_length?];
    reader.read_exact(&mut body).ok()?;
    serde_json::from_slice(&body).ok()
}

fn send(value: Value) {
    let body = serde_json::to_vec(&value).unwrap();
    let stdout = std::io::stdout();
    let mut lock = stdout.lock();
    write!(lock, "Content-Length: {}\r\n\r\n", body.len()).unwrap();
    lock.write_all(&body).unwrap();
    lock.flush().unwrap();
}

fn trace(path: &PathBuf, value: &str) {
    let mut file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
        .expect("open trace file");
    file.write_all(format!("{value}\n").as_bytes())
        .expect("write trace file");
    file.flush().expect("flush trace file");
}

fn publish_unopened_diagnostics(message: &Value) {
    let uri = message["params"]["textDocument"]["uri"]
        .as_str()
        .expect("test document URI");
    let (parent, _) = uri.rsplit_once('/').expect("file URI with parent");
    let marker = |severity, line, start, end, message: &str| {
        json!({
            "severity": severity,
            "range": {
                "start": { "line": line, "character": start },
                "end": { "line": line, "character": end },
            },
            "source": "fixture",
            "code": 30,
            "message": message,
        })
    };
    for (uri, diagnostics) in [
        (uri.to_owned(), vec![marker(1, 0, 0, 1, "open file")]),
        (
            format!("{parent}/a_unopened.rs"),
            vec![marker(1, 2, 5, 9, "😀 earlier marker")],
        ),
        (
            format!("{parent}/z_unopened.rs"),
            vec![
                marker(2, 0, 0, 1, "warning after errors"),
                marker(1, 0, 9, 4, "invalid reversed range"),
                marker(4, 0, 0, 1, "hint"),
                marker(1, 1, 3, 9, "😀 later marker"),
                marker(1, 1, 3, 9, "😀 later marker"),
            ],
        ),
        (
            "untitled:in-memory".to_owned(),
            vec![marker(1, 0, 0, 1, "non-file marker")],
        ),
    ] {
        send(json!({
            "jsonrpc": "2.0",
            "method": "textDocument/publishDiagnostics",
            "params": { "uri": uri, "diagnostics": diagnostics },
        }));
    }
}

fn publish_paged_diagnostics(message: &Value) {
    let document = &message["params"]["textDocument"];
    let uri = document["uri"].as_str().expect("test document URI");
    let (parent, name) = uri.rsplit_once('/').expect("file URI with parent");
    let marker = |severity, line, text: &str| {
        json!({
            "severity": severity, "source": "fixture", "message": text,
            "range": {
                "start": {"line": line, "character": 3},
                "end": {"line": line, "character": 8},
            },
        })
    };
    let publish = |name: &str, diagnostics: Vec<Value>| {
        let mut params = json!({"uri": format!("{parent}/{name}"), "diagnostics": diagnostics});
        if uri == params["uri"].as_str().unwrap() {
            params["version"] = document["version"].clone();
        }
        send(json!({
            "jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": params,
        }));
    };
    let fill = |limit| (0..limit).map(|line| marker(1, line, "filler")).collect();
    match name {
        "m_source.rs" => {
            publish("m_source.rs", vec![marker(1, 0, "source marker")]);
            publish("a_before.rs", vec![marker(1, 0, "first marker")]);
            publish("p_fill.rs", fill(130));
            publish("z_target.rs", vec![marker(2, 0, "page beacon")]);
        }
        "a_before.rs" => publish(name, vec![marker(1, 0, "first marker")]),
        "z_target.rs" => {
            publish("p_fill.rs", fill(129));
            publish(name, vec![marker(2, 0, "page beacon")]);
        }
        "refresh.rs" => {
            publish("p_fill.rs", fill(132));
            publish("z_target.rs", vec![marker(2, 0, "replacement beacon")]);
        }
        _ => {}
    }
}

// Responses are released independently so a test can send a reply for an
// earlier snapshot after the editor has received a new version.
fn scripted_semantic_reply(trace_path: PathBuf, id: Value, sequence: usize) {
    thread::spawn(move || {
        let input = trace_path.with_extension(format!("semantic-{sequence}.json"));
        let deadline = Instant::now() + Duration::from_secs(8);
        while Instant::now() < deadline {
            if let Some(data) = std::fs::read(&input)
                .ok()
                .and_then(|bytes| serde_json::from_slice::<Vec<u32>>(&bytes).ok())
            {
                send(json!({"jsonrpc": "2.0", "id": id, "result": {"data": data}}));
                trace(&trace_path, &format!("semantic:sent:{sequence}"));
                return;
            }
            thread::sleep(Duration::from_millis(10));
        }
        trace(&trace_path, &format!("semantic:timeout:{sequence}"));
    });
}

fn signature_fixture_result(text: &str, params: &Value) -> (bool, Value) {
    let line = params["position"]["line"].as_u64().unwrap_or(0) as usize;
    let character = params["position"]["character"].as_u64().unwrap_or(0) as usize;
    let preceding_bytes = text
        .split_inclusive('\n')
        .take(line)
        .map(str::len)
        .sum::<usize>();
    let Some(prefix) = text.get(..preceding_bytes + character) else {
        return (false, Value::Null);
    };
    let mut contexts = Vec::new();
    for (offset, ch) in prefix.char_indices() {
        match ch {
            '(' => {
                let name = prefix[..offset]
                    .trim_end()
                    .rsplit(|ch: char| !ch.is_ascii_alphabetic())
                    .next()
                    .unwrap_or_default();
                contexts.push((name, 0));
            }
            ')' => {
                contexts.pop();
            }
            ',' => {
                if let Some((_, index)) = contexts.last_mut() {
                    *index += 1;
                }
            }
            _ => {}
        }
    }
    let Some((function, index)) = contexts.pop() else {
        return (false, Value::Null);
    };
    if function == "inner" {
        return (
            true,
            json!({
                "signatures":[{"label":"inner(x: i32)","parameters":[{"label":"x: i32"}]}]
            }),
        );
    }
    if function != "outer" {
        return (false, Value::Null);
    }
    let signature = |label: &str, documentation: Value| {
        let first = label.find("arg:").unwrap();
        let second = label.find("arg?:").unwrap();
        let start = label[..second].encode_utf16().count();
        let end = label.trim_end_matches(')').encode_utf16().count();
        json!({
            "label":label,
            "activeParameter":index.min(1),
            "documentation":documentation,
            "parameters":[
                {"label":[first, label[..second - 2].encode_utf16().count()], "documentation":"Required argument"},
                {"label":[start,end], "documentation":"Optional argument"}
            ],
        })
    };
    let previous = &params["context"]["activeSignatureHelp"];
    let active = if previous["signatures"][0]["label"]
        .as_str()
        .is_some_and(|label| label.starts_with("outer("))
    {
        previous["activeSignature"].as_u64().unwrap_or(0)
    } else {
        0
    };
    (
        false,
        json!({
            "activeSignature":active,
            "activeParameter":0,
            "signatures":[
                signature("outer(arg: 😀, arg?: i32)",json!({"kind":"markdown","value":"**Outer docs**\n\n```rust\nexample();\n```"})),
                signature("outer(arg: str, arg?: bool)",json!("Second overload docs"))
            ]
        }),
    )
}

fn navigator_target(method: &str, params: &Value) -> Value {
    let Some(uri) = params["textDocument"]["uri"].as_str() else {
        return Value::Null;
    };
    let Some((parent, _)) = uri.rsplit_once('/') else {
        return Value::Null;
    };
    if params["position"]["character"] == 0 {
        return Value::Null;
    }
    // "// 😀 same ..." starts the name at byte eight, but UTF-16 column six.
    let position = |line, character| json!({"line":line,"character":character});
    let selection = |line| json!({"start":position(line,8),"end":position(line,12)});
    let link = |file, line, start, end| {
        json!({
            "targetUri":format!("{parent}/{file}"),
            "targetRange":{"start":position(start,0),"end":position(end,0)},
            "targetSelectionRange":selection(line)
        })
    };
    let location = |file, line| {
        json!({
            "uri":format!("{parent}/{file}"),"range":selection(line)
        })
    };
    match method {
        "textDocument/definition" => json!([link("definition.rs", 43, 42, 45)]),
        "textDocument/declaration" => location("declaration.rs", 2),
        "textDocument/implementation" => json!([
            link("first_impl.rs", 6, 0, 8),
            location("second_impl.rs", 3),
        ]),
        "textDocument/typeDefinition" => {
            let mut target = link("type.rs", 3, 1, 3);
            target["targetRange"]["end"]["character"] = json!(17);
            json!([target])
        }
        _ => Value::Null,
    }
}

fn reference_fixture_result(params: &Value) -> Value {
    let Some((parent, _)) = params["textDocument"]["uri"]
        .as_str()
        .and_then(|uri| uri.rsplit_once('/'))
    else {
        return Value::Null;
    };
    let location = |file: &str, line, start, end| {
        json!({
            "uri": format!("{parent}/{file}"),
            "range": {
                "start":{"line":line,"character":start},
                "end":{"line":line,"character":end}
            }
        })
    };
    match params["position"]["line"].as_u64() {
        Some(1) => json!((0..2305)
            .map(|line| location("many.rs", line, 8, 12))
            .collect::<Vec<_>>()),
        Some(2) => {
            let mut entries = (0..22)
                .rev()
                .map(|index| location(&format!("wide_{index:02}.rs"), 0, 8, 12))
                .collect::<Vec<_>>();
            entries.insert(10, location("missing.rs", 0, 8, 12));
            json!(entries)
        }
        Some(0 | 3) => {
            let side = location("alias.rs", 1, 4, 9);
            let mut locations = vec![location("source.rs", 0, 13, 18), side.clone(), side];
            if params["context"]["includeDeclaration"] == true {
                locations.push(location("origin.rs", 0, 7, 11));
            }
            json!(locations)
        }
        _ => Value::Null,
    }
}

fn symbol_range(line: u64, start: u64, end: u64) -> Value {
    json!({"start":{"line":line,"character":start},"end":{"line":line,"character":end}})
}

fn fixture_document_symbols(uri: &str, text: &str) -> Value {
    if uri.ends_with("/flat.rs") {
        return json!([{
            "name":"FlatOnly", "kind":12, "containerName":"FlatContainer",
            "location":{"uri":uri,"range":symbol_range(0,3,11)}
        }]);
    }
    let field = if text.contains("renamed") {
        "renamed"
    } else {
        "field"
    };
    json!([{
        "name":"Shared", "kind":23,
        "range":{"start":{"line":0,"character":0},"end":{"line":4,"character":1}},
        "selectionRange":symbol_range(0,20,26),
        "children":[
            {"name":field, "kind":8, "detail":"semantic member",
             "range":symbol_range(2,4, if field == "renamed" {21} else {19}),
             "selectionRange":symbol_range(2,8,8+field.len() as u64)},
            {"name":"alpha","kind":8, "range":symbol_range(3,4,19),
             "selectionRange":symbol_range(3,8,13)}
        ]
    }])
}

fn rename_edit_at(line: u64, before: &str, name: &Value) -> Value {
    let start = before.len() as u64;
    json!({"range":symbol_range(line,start,start+5),"newText":name})
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let trace_path = PathBuf::from(args.next().expect("trace path argument"));
    let delay_ms = args
        .next()
        .and_then(|value| value.to_string_lossy().parse::<u64>().ok())
        .unwrap_or(250);
    let option = args.next();
    let hierarchy_workspace_uri = args.next().map(|uri| uri.to_string_lossy().into_owned());
    let provide_references = option.as_deref() != Some(std::ffi::OsStr::new("no-references"));
    let provide_symbol_locations =
        option.as_deref() != Some(std::ffi::OsStr::new("no-symbol-locations"));
    let provide_hierarchy = option.as_deref() == Some(std::ffi::OsStr::new("hierarchy"));
    let provide_unopened_diagnostics =
        option.as_deref() == Some(std::ffi::OsStr::new("unopened-diagnostics"));
    let provide_paged_diagnostics =
        option.as_deref() == Some(std::ffi::OsStr::new("paged-diagnostics"));
    let semantic_legend = match option.as_deref().and_then(std::ffi::OsStr::to_str) {
        Some("semantic-legend-a" | "semantic-legend-invalid") => {
            Some((["function", "property"], ["readonly", "static"]))
        }
        Some("semantic-legend-b") => Some((["property", "function"], ["static", "readonly"])),
        Some("semantic-overlay") => Some((["alulaProbe", "function"], ["static", "readonly"])),
        _ => None,
    };
    let invalid_semantic_index =
        option.as_deref() == Some(std::ffi::OsStr::new("semantic-legend-invalid"));
    let scripted_semantics = option.as_deref() == Some(std::ffi::OsStr::new("semantic-overlay"));
    let mut semantic_sequence = 0;
    let wire_semantics = matches!(
        option.as_deref().and_then(std::ffi::OsStr::to_str),
        Some("semantic-delta" | "semantic-range")
    );
    let range_only = option.as_deref() == Some(std::ffi::OsStr::new("semantic-range"));
    let mut semantic_documents = HashMap::<String, String>::new();
    let mut semantic_bases = HashMap::<String, (String, usize)>::new();
    let mut semantic_wire_revision = 0;
    let hold_first_completion =
        option.as_deref() == Some(std::ffi::OsStr::new("completion-cancel"));
    let mut completion_sequence = 0;
    let symbol_navigation = option.as_deref() == Some(std::ffi::OsStr::new("symbol-navigation"));
    let mut symbol_root = String::new();
    let mut symbol_documents = HashMap::new();
    let inlay_hints = option.as_deref() == Some(std::ffi::OsStr::new("inlay-hints"));
    let mut inlay_documents = HashMap::<String, String>::new();
    let mut inlay_revision = 0;
    let highlight_list = option.as_deref() == Some(std::ffi::OsStr::new("document-highlights"));
    let document_colors = option.as_deref() == Some(std::ffi::OsStr::new("document-colors"));
    let mut color_documents = HashMap::<String, String>::new();
    let marker_owners = option.as_deref() == Some(std::ffi::OsStr::new("marker-owners"));
    let code_lens = option.as_deref() == Some(std::ffi::OsStr::new("code-lens"));
    let mut lens_documents = HashMap::<String, String>::new();
    let mut lens_revision = 0;
    let save_list = option.as_deref() == Some(std::ffi::OsStr::new("save-participants"));
    let mut save_documents = HashMap::<String, String>::new();
    let format_list = option.as_deref() == Some(std::ffi::OsStr::new("format-list"));
    let mut format_documents = HashMap::<String, String>::new();
    let action_list = option.as_deref() == Some(std::ffi::OsStr::new("code-actions"));
    let mut action_documents = HashMap::<String, String>::new();
    let rename_list = option.as_deref() == Some(std::ffi::OsStr::new("rename-list"));
    let reference_list = option.as_deref() == Some(std::ffi::OsStr::new("reference-list"));
    let navigation_list = option.as_deref() == Some(std::ffi::OsStr::new("navigation-list"));
    let signature_list = option.as_deref() == Some(std::ffi::OsStr::new("signature-list"));
    let mut signature_text = String::new();
    let hover_list = option.as_deref() == Some(std::ffi::OsStr::new("hover-list"));
    let resolve_list = option.as_deref() == Some(std::ffi::OsStr::new("resolve-list"));
    let apply_utf8 = option.as_deref() == Some(std::ffi::OsStr::new("apply-list-utf8"));
    let apply_list = apply_utf8 || option.as_deref() == Some(std::ffi::OsStr::new("apply-list"));
    let suggest_utf8 = option.as_deref() == Some(std::ffi::OsStr::new("suggest-list-utf8"));
    let suggest_list =
        suggest_utf8 || option.as_deref() == Some(std::ffi::OsStr::new("suggest-list"));
    let stdin = std::io::stdin();
    let mut reader = BufReader::new(stdin.lock());
    let pending_completions = Arc::new((Mutex::new(HashSet::<i64>::new()), Condvar::new()));
    while let Some(message) = read_message(&mut reader) {
        let method = message.get("method").and_then(Value::as_str).unwrap_or("");
        match method {
            "initialize" => {
                if marker_owners {
                    let capabilities =
                        &message["params"]["capabilities"]["textDocument"]["publishDiagnostics"];
                    trace(
                        &trace_path,
                        &format!("publishDiagnostics.capabilities {capabilities}"),
                    );
                }
                if document_colors
                    && message.pointer(
                        "/params/capabilities/textDocument/colorProvider/dynamicRegistration",
                    ) == Some(&json!(false))
                {
                    trace(&trace_path, "documentColor.static");
                }
                if inlay_hints
                    && message.pointer("/params/capabilities/workspace/inlayHint/refreshSupport")
                        == Some(&json!(true))
                {
                    trace(&trace_path, "inlayHint.refreshSupport");
                }
                if code_lens
                    && message.pointer("/params/capabilities/workspace/codeLens/refreshSupport")
                        == Some(&json!(true))
                {
                    trace(&trace_path, "codeLens.refreshSupport");
                    if message.pointer("/params/capabilities/experimental/commands/commands")
                        == Some(&json!(["rust-analyzer.showReferences"]))
                    {
                        trace(&trace_path, "codeLens.showReferencesOnly");
                    }
                }
                if symbol_navigation {
                    symbol_root = message["params"]["rootUri"]
                        .as_str()
                        .unwrap()
                        .trim_end_matches('/')
                        .to_owned();
                    if message.pointer(
                        "/params/capabilities/workspace/symbol/resolveSupport/properties/0",
                    ) == Some(&json!("location.range"))
                    {
                        trace(&trace_path, &format!("symbol.resolveSupport {symbol_root}"));
                    }
                }
                for kind in [
                    "definition",
                    "declaration",
                    "implementation",
                    "typeDefinition",
                ] {
                    let capability =
                        format!("/params/capabilities/textDocument/{kind}/linkSupport");
                    if message.pointer(&capability).and_then(Value::as_bool) == Some(true) {
                        trace(&trace_path, &format!("{kind}.linkSupport"));
                    }
                }
                for kind in ["callHierarchy", "typeHierarchy"] {
                    let name =
                        format!("/params/capabilities/textDocument/{kind}/dynamicRegistration");
                    if message.pointer(&name) == Some(&json!(false)) {
                        trace(&trace_path, &format!("{kind}.static"));
                    }
                }
                let implementation_provider = if provide_symbol_locations {
                    json!({"workDoneProgress": false})
                } else {
                    json!(false)
                };
                let semantic_provider = semantic_legend.map(|(types, modifiers)| {
                    json!({
                        "legend": {"tokenTypes": types, "tokenModifiers": modifiers},
                        "full": true,
                    })
                });
                let mut reply = json!({
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "result": {"capabilities": {
                        "textDocumentSync": if save_list {
                            json!({"openClose":true,"change":1,"save":{"includeText":true}})
                        } else { json!(1) },
                        "documentFormattingProvider": format_list || save_list,
                        "documentRangeFormattingProvider": format_list || save_list,
                        "documentOnTypeFormattingProvider": if save_list {
                            json!({"firstTriggerCharacter":";","moreTriggerCharacter":["}"]})
                        } else { Value::Null },
                        "codeActionProvider": if action_list {
                            json!({"resolveProvider":true,"codeActionKinds":["quickfix","refactor","source"]})
                        } else if save_list {
                            json!({"codeActionKinds":["source.organizeImports"]})
                        } else {
                            json!(false)
                        },
                        "renameProvider": if rename_list { json!({"prepareProvider":true}) } else { json!(false) },
                        "workspaceSymbolProvider": if symbol_navigation { json!({"resolveProvider":true}) } else { json!(true) },
                        "documentSymbolProvider": symbol_navigation,
                        "semanticTokensProvider": semantic_provider,
                        "definitionProvider": true,
                        "declarationProvider": provide_symbol_locations,
                        "implementationProvider": implementation_provider,
                        "typeDefinitionProvider": provide_symbol_locations,
                        "positionEncoding": if suggest_utf8 || apply_utf8 || resolve_list || hover_list || signature_list || navigation_list || reference_list || symbol_navigation || rename_list || action_list || format_list || save_list || code_lens || inlay_hints || document_colors || marker_owners {"utf-8"} else {"utf-16"},
                        "colorProvider": document_colors,
                        "signatureHelpProvider": if signature_list {
                            json!({"triggerCharacters":["("],"retriggerCharacters":[",",")"]})
                        } else {
                            Value::Null
                        },
                        "hoverProvider": hover_list,
                        "executeCommandProvider": if apply_list {
                            json!({"commands":["alula.fixture.acceptCompletion"]})
                        } else if action_list {
                            json!({"commands":["alula.fixture.afterCodeAction","alula.fixture.failingAction","alula.fixture.sourceAction"]})
                        } else if save_list {
                            json!({"commands":["alula.fixture.onSave"]})
                        } else if code_lens {
                            json!({"commands":["alula.fixture.runLens"]})
                        } else {
                            Value::Null
                        },
                        "completionProvider": if suggest_list || apply_list || resolve_list {
                            json!({"triggerCharacters":["."], "resolveProvider":true})
                        } else {
                            Value::Null
                        },
                        "referencesProvider": provide_references,
                        "callHierarchyProvider": provide_hierarchy,
                        "typeHierarchyProvider": if provide_hierarchy {
                            json!({"workDoneProgress": false})
                        } else {
                            json!(false)
                        }
                    }},
                });
                if code_lens {
                    reply["result"]["capabilities"]["codeLensProvider"] =
                        json!({"resolveProvider":true});
                }
                if highlight_list {
                    assert_eq!(
                        message.pointer("/params/capabilities/textDocument/documentHighlight/dynamicRegistration"),
                        Some(&json!(false))
                    );
                    reply["result"]["capabilities"]["positionEncoding"] = json!("utf-8");
                    reply["result"]["capabilities"]["documentHighlightProvider"] = json!({});
                }
                if wire_semantics {
                    reply["result"]["capabilities"]["positionEncoding"] = json!("utf-8");
                    reply["result"]["capabilities"]["semanticTokensProvider"] = json!({
                        "legend":{"tokenTypes":["function","property"],"tokenModifiers":["readonly","static"]},
                        "full": if range_only {json!(false)} else {json!({"delta":true})},
                        "range": true,
                    });
                }
                if inlay_hints {
                    reply["result"]["capabilities"]["inlayHintProvider"] =
                        json!({"resolveProvider":true});
                    reply["result"]["capabilities"]["executeCommandProvider"] =
                        json!({"commands":["alula.fixture.inlayCommand"]});
                }
                send(reply);
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didClose"
                if wire_semantics =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                if method == "textDocument/didClose" {
                    semantic_documents.remove(uri);
                    semantic_bases.remove(uri);
                } else {
                    let text = if method == "textDocument/didOpen" {
                        &params["textDocument"]["text"]
                    } else {
                        &params["contentChanges"][0]["text"]
                    }
                    .as_str()
                    .unwrap();
                    semantic_documents.insert(uri.to_owned(), text.to_owned());
                    if text.contains("// refresh semantic") {
                        send(
                            json!({"jsonrpc":"2.0","id":900003,"method":"workspace/semanticTokens/refresh"}),
                        );
                    }
                }
            }
            "" if wire_semantics && message["id"] == 900003 && message.get("result").is_some() => {
                trace(&trace_path, "semantic.refreshAck");
            }
            "textDocument/semanticTokens/full"
            | "textDocument/semanticTokens/full/delta"
            | "textDocument/semanticTokens/range"
                if wire_semantics =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = semantic_documents
                    .get(uri)
                    .map(String::as_str)
                    .unwrap_or("");
                let first = params
                    .pointer("/range/start/line")
                    .and_then(Value::as_u64)
                    .unwrap_or(0);
                let last = params
                    .pointer("/range/end/line")
                    .and_then(Value::as_u64)
                    .unwrap_or(u64::MAX);
                let mut data = Vec::new();
                let mut previous_line = 0;
                for (line, source) in text.lines().enumerate() {
                    let line = line as u64;
                    if line < first || line > last {
                        continue;
                    }
                    if let Some(column) = source.find("alpha") {
                        data.extend([
                            line - previous_line,
                            column as u64,
                            5,
                            u64::from(text.contains("// property")),
                            3,
                        ]);
                        previous_line = line;
                    } else if let Some(column) = source.find("beta") {
                        data.extend([line - previous_line, column as u64, 4, 1, 1]);
                        previous_line = line;
                    }
                }
                semantic_wire_revision += 1;
                let result_id = format!(
                    "{}:{semantic_wire_revision}",
                    uri.rsplit('/').next().unwrap()
                );
                if method == "textDocument/semanticTokens/range" {
                    send(json!({"jsonrpc":"2.0","id":message["id"],"result":{"data":data}}));
                    continue;
                }
                let result = if method == "textDocument/semanticTokens/full/delta" {
                    let previous = semantic_bases.get(uri);
                    let supplied = params["previousResultId"].as_str();
                    if previous.map(|(id, _)| id.as_str()) != supplied
                        || text.contains("// stale id")
                    {
                        send(
                            json!({"jsonrpc":"2.0","id":message["id"],"error":{"code":-32602,"message":"unknown semantic result id"}}),
                        );
                        continue;
                    }
                    if text.contains("// bad delta") {
                        send(json!({"jsonrpc":"2.0","id":message["id"],"result":{
                            "resultId":"invalid-delta","edits":[{"start":999999,"deleteCount":1}]
                        }}));
                        continue;
                    }
                    let (_, previous_words) = previous.unwrap();
                    json!({"resultId":result_id,"edits":[{"start":0,"deleteCount":previous_words,"data":data}]})
                } else {
                    json!({"resultId":result_id,"data":data})
                };
                semantic_bases.insert(uri.to_owned(), (result_id, data.len()));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didClose"
                if inlay_hints =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                if method == "textDocument/didClose" {
                    inlay_documents.remove(uri);
                } else {
                    let text = if method == "textDocument/didOpen" {
                        &params["textDocument"]["text"]
                    } else {
                        &params["contentChanges"][0]["text"]
                    }
                    .as_str()
                    .unwrap();
                    inlay_documents.insert(uri.to_owned(), text.to_owned());
                    if text.contains("// refresh hints") && inlay_revision == 0 {
                        inlay_revision += 1;
                        send(
                            json!({"jsonrpc":"2.0","id":900002,"method":"workspace/inlayHint/refresh"}),
                        );
                    }
                }
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didClose"
                if document_colors =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                if method == "textDocument/didClose" {
                    color_documents.remove(uri);
                } else {
                    let text = if method == "textDocument/didOpen" {
                        &params["textDocument"]["text"]
                    } else {
                        &params["contentChanges"][0]["text"]
                    };
                    color_documents.insert(uri.to_owned(), text.as_str().unwrap().to_owned());
                }
            }
            "initialized" if marker_owners => {
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    for index in 0.. {
                        let path = format!(".alula-markers-{index}.json");
                        let deadline = Instant::now() + Duration::from_secs(30);
                        loop {
                            if let Ok(value) = std::fs::read_to_string(&path) {
                                if let Ok(params) = serde_json::from_str::<Vec<Value>>(&value) {
                                    for params in params {
                                        send(
                                            json!({"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":params}),
                                        );
                                    }
                                    trace(&trace_path, &format!("fixture markers {index}"));
                                    break;
                                }
                            }
                            if Instant::now() >= deadline {
                                return;
                            }
                            thread::sleep(Duration::from_millis(10));
                        }
                    }
                });
            }
            "test/publishMarkers" if marker_owners => {
                send(
                    json!({"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":message["params"]}),
                );
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":true}));
            }
            "textDocument/documentColor" if document_colors => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = color_documents.get(uri).map(String::as_str).unwrap_or("");
                let buffer = editor_buffer::TextBuffer::open(text);
                let position = |item: &Value| {
                    let offset = item.as_u64().unwrap() as usize;
                    let (line, character) = buffer
                        .encoded_position(offset, editor_buffer::PositionEncoding::Utf8)
                        .unwrap();
                    json!({"line":line,"character":character})
                };
                let values = json!(editor_lsp::default_document_colors(text, true));
                let result: Vec<_> = values.as_array().unwrap().iter().map(|item| json!({
                    "range": {"start":position(&item["startUtf16"]),"end":position(&item["endUtf16"])},
                    "color": item["color"],
                })).collect();
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "textDocument/colorPresentation" if document_colors => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let range = &params["range"];
                let color = &params["color"];
                let value = |channel: &str| color[channel].as_f64().unwrap();
                let byte = |channel: &str| (value(channel) * 255.0).round() as u8;
                let (r, g, b, a) = (byte("red"), byte("green"), byte("blue"), byte("alpha"));
                let hex = format!("#{r:02x}{g:02x}{b:02x}{a:02x}");
                let rgba = format!("rgba({r}, {g}, {b}, {:.2})", value("alpha"));
                let text = color_documents.get(uri).map(String::as_str).unwrap_or("");
                let mut additional = Vec::new();
                for (line, text) in text.lines().enumerate() {
                    if let Some(start) = text.find("old-marker") {
                        additional.push(json!({
                            "range":symbol_range(line as u64,start as u64,(start+10) as u64),
                            "newText":"new-marker",
                        }));
                    }
                }
                let mut result = vec![
                    json!({"label":hex}),
                    json!({"label":rgba,"textEdit":{"range":range,"newText":rgba},"additionalTextEdits":additional}),
                ];
                if text.contains("adjacent") {
                    let start = text.lines().next().unwrap().rfind("#33669980").unwrap() as u64;
                    result.push(json!({
                        "label":"invalid adjacent target",
                        "textEdit":{"range":symbol_range(0,start,start+9),"newText":"#000000"},
                    }));
                }
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                let delayed = text.contains("hold presentation");
                thread::spawn(move || {
                    if delayed {
                        let deadline = Instant::now() + Duration::from_secs(8);
                        let release = trace_path.with_extension("color-release");
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late color presentation");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/inlayHint" if inlay_hints => {
                let params = &message["params"];
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                trace(&trace_path, &format!("{method} {params}"));
                let first = params["range"]["start"]["line"].as_u64().unwrap() as usize;
                let last = params["range"]["end"]["line"].as_u64().unwrap() as usize;
                let source = inlay_documents.get(uri).map(String::as_str).unwrap_or("");
                let target = source.lines().enumerate().find_map(|(line,text)| {
                    text.find("fn add").map(|column| json!({
                        "uri":uri,"range":symbol_range(line as u64,(column+3) as u64,(column+6) as u64)
                    }))
                });
                let mut hints = Vec::new();
                for (line, text) in source
                    .lines()
                    .enumerate()
                    .skip(first)
                    .take(last - first + 1)
                {
                    if let Some(column) = text.find("let value") {
                        let character = column + "let value".len();
                        hints.push(json!({
                            "position":{"line":line,"character":character},
                            "label": if inlay_revision == 0 {": i32"} else {": number"},
                            "kind":1, "paddingLeft":true,
                            "data":{"kind":"type","invalid":text.contains("invalid")}
                        }));
                    }
                    if let Some(column) = text.find("add(41") {
                        hints.push(json!({
                            "position":{"line":line,"character":column+4},
                            "label":[
                                {"value":"argument","tooltip":"参数说明","location":target},
                                {"value":":","command":{"title":"运行夹具命令",
                                    "command":"alula.fixture.inlayCommand","arguments":[41]}}
                            ],
                            "kind":2, "paddingRight":true,
                            "data":{"kind":"parameter"}
                        }));
                    }
                    if let Some(column) = text.find("hint_row") {
                        hints.push(json!({
                            "position":{"line":line,"character":column},
                            "label":format!("Row {line}"), "kind":1
                        }));
                    }
                }
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                let delayed = first == 0 && source.contains("// hold initial hints");
                thread::spawn(move || {
                    if delayed {
                        let release = trace_path.with_extension("inlay-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late inlay list");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":hints}));
                });
            }
            "inlayHint/resolve" if inlay_hints => {
                let mut hint = message["params"].clone();
                trace(&trace_path, &format!("{method} {hint}"));
                if hint["data"]["kind"] == "type" {
                    let position = hint["position"].clone();
                    let end = if hint["data"]["invalid"] == true {
                        json!({"line":999999,"character":0})
                    } else {
                        position.clone()
                    };
                    hint["textEdits"] = json!([{
                        "range":{"start":position,"end":end},
                        "newText":": i32"
                    }]);
                    hint["tooltip"] = json!({"kind":"plaintext","value":"推断为 i32"});
                }
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":hint}));
            }
            "workspace/executeCommand" if inlay_hints => {
                trace(&trace_path, &format!("{method} {}", message["params"]));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":null}));
            }
            "" if inlay_hints && message["id"] == 900002 && message.get("result").is_some() => {
                trace(&trace_path, "inlayHint.refreshAck");
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didClose"
                if code_lens =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                if method == "textDocument/didClose" {
                    lens_documents.remove(uri);
                } else {
                    let text = if method == "textDocument/didOpen" {
                        &params["textDocument"]["text"]
                    } else {
                        &params["contentChanges"][0]["text"]
                    };
                    lens_documents.insert(uri.to_owned(), text.as_str().unwrap().to_owned());
                }
            }
            "textDocument/codeLens" if code_lens => {
                let params = &message["params"];
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                trace(&trace_path, &format!("{method} {params}"));
                let mut lenses = Vec::new();
                for (line, text) in lens_documents
                    .get(uri)
                    .into_iter()
                    .flat_map(|doc| doc.lines())
                    .enumerate()
                {
                    let mut push = |start, name: &str| {
                        let label = if lens_revision == 0 {
                            name.to_owned()
                        } else {
                            format!("Fresh {name}")
                        };
                        lenses.push(json!({
                            "range":symbol_range(line as u64, start, start+1),
                            "data":{"label":label,"name":name,"uri":uri,"revision":lens_revision,
                                    "hold":text.contains("hold"),"fail":text.contains("fail")}
                        }));
                    };
                    if text.starts_with("pub trait Shape") {
                        push(10, "1 implementation");
                    } else if let (Some(first), Some(second)) =
                        (text.find("FIRST"), text.find("SECOND"))
                    {
                        // Reverse the provider order to exercise sorting by column.
                        push(second as u64, "Second lens");
                        push(first as u64, "First lens");
                        if let Some(emoji) = text.find('😀') {
                            push(emoji as u64 + 1, "Invalid UTF-8 lens");
                        }
                    } else if let Some(column) = text.find("lens_row") {
                        push(column as u64, &format!("Row {line}"));
                    } else if let Some(column) = text.find("lens_inside") {
                        push(column as u64, "Inside lens");
                    }
                }
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":lenses}));
            }
            "codeLens/resolve" if code_lens => {
                let mut item = message["params"].clone();
                trace(&trace_path, &format!("{method} {item}"));
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if item["data"]["hold"] == true {
                        let release = trace_path.with_extension("lens-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late lens resolve");
                    }
                    if item["data"]["fail"] == true {
                        send(
                            json!({"jsonrpc":"2.0","id":id,"error":{"code":-32603,"message":"resolve failed"}}),
                        );
                    } else if item["data"]["name"] == "1 implementation" {
                        let uri = item["data"]["uri"].clone();
                        item["command"] = json!({
                            "title":"1 implementation","command":"rust-analyzer.showReferences",
                            "arguments":[uri,{"line":1,"character":10},[{
                                "uri":uri,"range":symbol_range(3,0,66)
                            }]]
                        });
                        send(json!({"jsonrpc":"2.0","id":id,"result":item}));
                    } else {
                        item["command"] = json!({
                            "title":item["data"]["label"],
                            "command":"alula.fixture.runLens",
                            "arguments":[item["data"]["name"],item["data"]["uri"],item["data"]["revision"]]
                        });
                        send(json!({"jsonrpc":"2.0","id":id,"result":item}));
                    }
                });
            }
            "workspace/executeCommand" if code_lens => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":null}));
                if params["arguments"][0] == "First lens" && lens_revision == 0 {
                    lens_revision += 1;
                    send(
                        json!({"jsonrpc":"2.0","id":900001,"method":"workspace/codeLens/refresh"}),
                    );
                }
            }
            "" if code_lens && message["id"] == 900001 && message.get("result").is_some() => {
                trace(&trace_path, "codeLens.refreshAck");
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didSave"
                if save_list =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                if method != "textDocument/didSave" {
                    let text = if method == "textDocument/didOpen" {
                        &params["textDocument"]["text"]
                    } else {
                        &params["contentChanges"][0]["text"]
                    };
                    save_documents.insert(uri.to_owned(), text.as_str().unwrap().to_owned());
                }
            }
            "textDocument/codeAction" if save_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = save_documents.get(uri).map(String::as_str).unwrap_or("");
                let actions = text
                    .lines()
                    .enumerate()
                    .find_map(|(line, text)| {
                        let start = text.find("pending")? as u64;
                        let mut changes = json!({});
                        changes[uri] = json!([{
                            "range":symbol_range(line as u64,start,start+7),"newText":"ordered"
                        }]);
                        Some(json!([{
                            "title":"组织保存导入","kind":"source.organizeImports",
                            "edit":{"changes":changes},
                            "command":{"title":"记录保存代码操作","command":"alula.fixture.onSave",
                                "arguments":[uri]}
                        }]))
                    })
                    .unwrap_or_else(|| json!([]));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":actions}));
            }
            "workspace/executeCommand" if save_list => {
                let params = &message["params"];
                let uri = params["arguments"][0].as_str().unwrap();
                let text = save_documents.get(uri).map(String::as_str).unwrap_or("");
                trace(&trace_path, &format!("{method} {}", json!(text)));
                let id = &message["id"];
                if text.contains("// fail command") {
                    send(
                        json!({"jsonrpc":"2.0","id":id,"error":{"code":-32603,"message":"保存命令失败"}}),
                    );
                } else {
                    send(json!({"jsonrpc":"2.0","id":id,"result":null}));
                }
            }
            "textDocument/formatting"
            | "textDocument/rangeFormatting"
            | "textDocument/onTypeFormatting"
                if save_list =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = save_documents.get(uri).map(String::as_str).unwrap_or("");
                let id = message["id"].clone();
                if text.contains("// fail formatter") {
                    send(
                        json!({"jsonrpc":"2.0","id":id,"error":{"code":-32603,"message":"格式器拒绝"}}),
                    );
                    continue;
                }
                let delayed = method == "textDocument/formatting" && text.contains("// slow");
                let (start, end) = match method {
                    "textDocument/onTypeFormatting" => {
                        let line = params["position"]["line"].as_u64().unwrap();
                        (line, line)
                    }
                    "textDocument/rangeFormatting" => (
                        params["range"]["start"]["line"].as_u64().unwrap(),
                        params["range"]["end"]["line"].as_u64().unwrap(),
                    ),
                    _ => (0, u64::MAX),
                };
                let edits = text
                    .lines()
                    .enumerate()
                    .filter_map(|(line, text)| {
                        let line = line as u64;
                        if line < start || line > end {
                            return None;
                        }
                        let column = text.find("   ")? as u64;
                        Some(json!({"range":symbol_range(line,column,column+3),"newText":" "}))
                    })
                    .collect::<Vec<_>>();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if delayed {
                        let release = trace_path.with_extension("save-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late save formatting");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":edits}));
                });
            }
            "textDocument/didOpen" | "textDocument/didChange" if format_list => {
                trace(&trace_path, method);
                let params = &message["params"];
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = if method == "textDocument/didOpen" {
                    params["textDocument"]["text"].as_str()
                } else {
                    params["contentChanges"][0]["text"].as_str()
                };
                if let Some(text) = text {
                    format_documents.insert(uri.to_owned(), text.to_owned());
                }
            }
            "textDocument/formatting" | "textDocument/rangeFormatting" if format_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = format_documents.get(uri).map(String::as_str).unwrap_or("");
                let start = params["range"]["start"]["line"]
                    .as_u64()
                    .unwrap_or_default();
                let end = params["range"]["end"]["line"].as_u64().unwrap_or(u64::MAX);
                let mut invalid = false;
                let mut delayed = false;
                let edits = text
                    .lines()
                    .enumerate()
                    .filter_map(|(line, text)| {
                        let line = line as u64;
                        if line < start || line > end {
                            return None;
                        }
                        invalid |= start == end && text.contains("// invalid");
                        delayed |= start == end && text.contains("// delayed");
                        let column = text.find("   ")? as u64;
                        Some(json!({"range":symbol_range(line,column,column+3),"newText":" "}))
                    })
                    .collect::<Vec<_>>();
                let value = if invalid {
                    json!([{"range":symbol_range(400,0,2),"newText":"bad"}])
                } else {
                    json!(edits)
                };
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if delayed {
                        let release = trace_path.with_extension("format-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late formatting");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":value}));
                });
            }
            "textDocument/didOpen" | "textDocument/didChange" if action_list => {
                trace(&trace_path, method);
                let params = &message["params"];
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let text = if method == "textDocument/didOpen" {
                    params["textDocument"]["text"].as_str()
                } else {
                    params["contentChanges"][0]["text"].as_str()
                };
                if let Some(text) = text {
                    action_documents.insert(uri.to_owned(), text.to_owned());
                }
                let start = "fn test() { /* 😀 */ ".len() as u64;
                send(
                    json!({"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{
                        "uri":uri,
                        "version":params["textDocument"]["version"],
                        "diagnostics":[{
                            "range":symbol_range(0,start,start+3),
                            "severity":2,"message":"修复调用","source":"fixture","code":"FX01",
                            "data":{"opaque":"diagnostic-ticket"}
                        }]
                    }}),
                );
            }
            "textDocument/codeAction" if action_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let id = message["id"].clone();
                let paused = params["range"]["start"]["line"] == 1;
                let items = json!([
                    {"title":"无法安全修复","kind":"quickfix","disabled":{"reason":"需要先导入类型"}},
                    {"title":"解析失败的修复","kind":"quickfix"},
                    {"title":"首选修复","kind":"quickfix","isPreferred":true,"data":{"operation":"fix","uri":uri}},
                    {"title":"提取调用","kind":"refactor.extract","data":{"operation":"refactor","uri":uri}},
                    {"title":"整理本文件","kind":"source.organizeImports",
                        "command":{"title":"整理本文件","command":"alula.fixture.sourceAction","arguments":[uri]}}
                ]);
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if paused {
                        let release = trace_path.with_extension("action-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "late code actions");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":items}));
                });
            }
            "codeAction/resolve" if action_list => {
                let mut action = message["params"].clone();
                trace(&trace_path, &format!("{method} {action}"));
                let id = &message["id"];
                if action["title"] == "解析失败的修复" {
                    send(
                        json!({"jsonrpc":"2.0","id":id,"error":{"code":-32602,"message":"无法解析修复"}}),
                    );
                    continue;
                }
                let operation = action["data"]["operation"].as_str().unwrap().to_owned();
                let uri = action["data"]["uri"].as_str().unwrap().to_owned();
                let start = "fn test() { /* 😀 */ ".len() as u64;
                let (end, new_text, command) = if operation == "fix" {
                    (start + 3, "good", "alula.fixture.afterCodeAction")
                } else {
                    (start + 4, "best", "alula.fixture.failingAction")
                };
                let mut changes = json!({});
                changes[&uri] = json!([{
                    "range":symbol_range(0,start,end),"newText":new_text
                }]);
                action["edit"] = json!({"changes":changes});
                action["command"] = json!({"command":command,"title":new_text,"arguments":[uri]});
                send(json!({"jsonrpc":"2.0","id":id,"result":action}));
            }
            "workspace/executeCommand" if action_list => {
                let params = &message["params"];
                let command = params["command"].as_str().unwrap();
                let uri = params["arguments"][0].as_str().unwrap();
                let text = action_documents.get(uri).map(String::as_str).unwrap_or("");
                trace(&trace_path, &format!("{method} {command} {}", json!(text)));
                let id = &message["id"];
                if command == "alula.fixture.failingAction" {
                    send(
                        json!({"jsonrpc":"2.0","id":id,"error":{"code":-32603,"message":"服务拒绝后续命令"}}),
                    );
                } else {
                    send(json!({"jsonrpc":"2.0","id":id,"result":null}));
                }
            }
            "textDocument/didOpen" if signature_list => {
                trace(&trace_path, method);
                signature_text = message["params"]["textDocument"]["text"]
                    .as_str()
                    .unwrap()
                    .to_owned();
            }
            "textDocument/didChange" if signature_list => {
                trace(&trace_path, method);
                signature_text = message["params"]["contentChanges"][0]["text"]
                    .as_str()
                    .unwrap()
                    .to_owned();
            }
            "textDocument/didOpen" if hover_list => {
                trace(&trace_path, method);
                let document = &message["params"]["textDocument"];
                send(
                    json!({"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{
                        "uri":document["uri"],"version":document["version"],
                        "diagnostics":[{
                            "range":{"start":{"line":0,"character":4},"end":{"line":0,"character":9}},
                            "severity":2,"message":"Alpha diagnostic"
                        }]
                    }}),
                );
            }
            "textDocument/didOpen" if provide_unopened_diagnostics => {
                trace(&trace_path, method);
                publish_unopened_diagnostics(&message);
            }
            "textDocument/didOpen" if provide_paged_diagnostics => {
                trace(&trace_path, method);
                publish_paged_diagnostics(&message);
            }
            "textDocument/didOpen" | "textDocument/didChange" if symbol_navigation => {
                let params = &message["params"];
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let version = params["textDocument"]["version"].as_u64().unwrap();
                let text = if method == "textDocument/didOpen" {
                    params["textDocument"]["text"].as_str().unwrap()
                } else {
                    params["contentChanges"][0]["text"].as_str().unwrap()
                };
                symbol_documents.insert(uri.to_owned(), (version, text.to_owned()));
                trace(&trace_path, &format!("{method} {uri} {version}"));
            }
            "textDocument/documentSymbol" if symbol_navigation => {
                let uri = message["params"]["textDocument"]["uri"].as_str().unwrap();
                let (version, text) = &symbol_documents[uri];
                let result = fixture_document_symbols(uri, text);
                trace(&trace_path, &format!("{method} {uri} {version}"));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "textDocument/didOpen" | "textDocument/didChange" | "textDocument/didClose" => {
                trace(&trace_path, method)
            }
            "$/cancelRequest" => {
                trace(&trace_path, method);
                if let Some(request_id) = message.pointer("/params/id").and_then(Value::as_i64) {
                    if let Ok(mut pending) = pending_completions.0.lock() {
                        pending.remove(&request_id);
                    }
                    pending_completions.1.notify_all();
                }
            }
            "textDocument/semanticTokens/full" if scripted_semantics => {
                semantic_sequence += 1;
                trace(
                    &trace_path,
                    &format!("semantic:request:{semantic_sequence}"),
                );
                scripted_semantic_reply(
                    trace_path.clone(),
                    message["id"].clone(),
                    semantic_sequence,
                );
            }
            "textDocument/semanticTokens/full" if semantic_legend.is_some() => {
                let index = if invalid_semantic_index { 2 } else { 0 };
                send(json!({
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "result": {"data": [0, 3, 4, index, 3, 1, 3, 4, index, 1]},
                }));
            }
            "workspace/executeCommand" if apply_list => {
                trace(&trace_path, &format!("{method} {}", message["params"]));
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":null}));
            }
            "textDocument/signatureHelp" if signature_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let (slow, result) = signature_fixture_result(&signature_text, params);
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if slow {
                        let release = trace_path.with_extension("signature-release");
                        let deadline = Instant::now() + Duration::from_secs(5);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "signature inner sent");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/hover" if hover_list => {
                let params = &message["params"];
                let line = params["position"]["line"].as_u64().unwrap();
                let character = params["position"]["character"].as_u64().unwrap();
                trace(&trace_path, &format!("{method} {params}"));
                let id = message["id"].clone();
                let slow = line == 0 && (4..=9).contains(&character);
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    let result = if slow {
                        let release = trace_path.with_extension("hover-release");
                        let deadline = Instant::now() + Duration::from_secs(5);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "hover alpha sent");
                        json!({
                            "range":{"start":{"line":0,"character":4},"end":{"line":0,"character":9}},
                            "contents":[
                                {"kind":"markdown","value":"## Alpha documentation\n\n[Open target](./target.rs#L2) · [Unsafe command](command:workbench.action.files.save) · [External site](https://example.com/docs)"},
                                {"language":"rust","value":format!("let sample = {};", "long_token".repeat(25))}
                            ]
                        })
                    } else if line == 0 && (10..=14).contains(&character) {
                        json!({
                            "range":{"start":{"line":0,"character":10},"end":{"line":0,"character":14}},
                            "contents":{"kind":"plaintext","value":"Beta documentation"}
                        })
                    } else {
                        Value::Null
                    };
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/completion" if resolve_list => {
                let pos = &message["params"]["position"];
                let line = pos["line"].as_u64().unwrap();
                let character = pos["character"].as_u64().unwrap();
                let range = json!({
                    "start":{"line":line,"character":character.saturating_sub(2)},
                    "end":{"line":line,"character":character}
                });
                send(json!({
                    "jsonrpc":"2.0","id":message["id"],"result":[
                        {"label":"apple","sortText":"01","preselect":true,
                         "detail":"Original first signature", "data":{"key":"first"},
                         "textEdit":{"range":range,"newText":"appleOne"}},
                        {"label":"apple","sortText":"02","tags":[1],
                         "detail":"Original second signature","data":{"key":"second"},
                         "documentation":"Original second documentation",
                         "textEdit":{"range":range,"newText":"appleTwo"}},
                        {"label":"apFailure","sortText":"03",
                         "detail":"Original fallback signature","data":{"key":"failure"},
                         "documentation":"Original fallback stays usable",
                         "insertText":"apApplied"}
                    ]
                }));
            }
            "completionItem/resolve" if resolve_list => {
                let mut item = message["params"].clone();
                let request_id = message["id"].clone();
                trace(&trace_path, &format!("{method} {item}"));
                let key = item["data"]["key"].as_str().unwrap_or("").to_owned();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if key == "failure" {
                        send(json!({
                            "jsonrpc":"2.0","id":request_id,
                            "error":{"code":-32603,"message":"fixture resolve failed"}
                        }));
                        return;
                    }
                    if key == "first" {
                        let release = trace_path.with_extension("resolve-release");
                        let deadline = Instant::now() + Duration::from_secs(4);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        item["detail"] = json!("Resolved first signature");
                        item["documentation"] = json!("Deferred first documentation");
                    } else {
                        item["detail"] = json!("Resolved second signature");
                        item["documentation"] = json!({
                            "kind":"markdown",
                            "value":"## Second documentation\n\n**Bold** and `inline`.\n\n```rust\nlet x = apple();\n```"
                        });
                        item["textEdit"]["newText"] = json!("must not replace the original edit");
                    }
                    trace(&trace_path, &format!("completionItem/resolve sent {key}"));
                    send(json!({"jsonrpc":"2.0","id":request_id,"result":item}));
                });
            }
            "textDocument/completion" if apply_list => {
                let params = &message["params"];
                let line = params["position"]["line"].as_u64().unwrap();
                let character = params["position"]["character"].as_u64().unwrap();
                let start = json!({"line":line,"character":character.saturating_sub(4)});
                let insert_end = json!({"line":line,"character":character});
                let replace_end = json!({"line":line,"character":character+5});
                let import_at = json!({"line":line.saturating_sub(1),"character":0});
                let import_edit = json!({
                    "range":{"start":import_at,"end":import_at},"newText":"use sample::call;\n"
                });
                let command = json!({
                    "title":"Accepted",
                    "command":"alula.fixture.acceptCompletion",
                    "arguments":["receipt", 7]
                });
                let result = json!({
                    "isIncomplete":false,
                    "itemDefaults":{
                        "commitCharacters":[";"],
                        "editRange":{
                            "insert":{"start":start,"end":insert_end},
                            "replace":{"start":start,"end":replace_end}
                        }
                    },
                    "items":[
                        {"label":"callable","filterText":"call","sortText":"01","preselect":true,
                         "textEditText":"callable(${1:${2:arg}}, ${3:other})$0","insertTextFormat":2,
                         "additionalTextEdits":[import_edit], "command":command},
                        {"label":"callPlain","filterText":"call","sortText":"02",
                         "textEditText":"callPlain;"},
                        {"label":"callConflict","filterText":"call","sortText":"03",
                         "textEdit":{"range":{"start":start,"end":insert_end},"newText":"wrong"},
                         "additionalTextEdits":[import_edit,{"range":{"start":start,"end":insert_end},"newText":"conflict"}],
                         "command":command}
                    ]
                });
                trace(&trace_path, &format!("{method} {params}"));
                if delay_ms > 0 {
                    thread::sleep(Duration::from_millis(delay_ms));
                }
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "textDocument/completion" if suggest_list => {
                let params = message["params"].clone();
                let line = params["position"]["line"].as_u64().unwrap();
                let character = params["position"]["character"].as_u64().unwrap();
                let range = json!({
                    "start":{"line":line,"character":character.saturating_sub(1)},
                    "end":{"line":line,"character":character}
                });
                trace(&trace_path, &format!("{method} {params}"));
                let id = message["id"].clone();
                let result = match params["context"]["triggerKind"].as_u64() {
                    Some(2) => json!({
                        "isIncomplete": false,
                        "items": [{"label":"fieldWork", "kind":5, "sortText":"01"}],
                    }),
                    Some(3) => json!({
                        "isIncomplete": false,
                        "items": [
                            {"label":"apply", "kind":3, "sortText":"02"},
                            {"label":"applet", "kind":3, "sortText":"01"},
                        ],
                    }),
                    _ => json!({
                        "isIncomplete": true,
                        "items": [
                            {"label":"apple", "kind":3, "sortText":"02", "detail":"server fruit",
                             "preselect":true, "insertText":"apple()", "data":{"origin":"test"},
                             "textEdit":{"range":range,"newText":"apple()"},
                             "additionalTextEdits":[{"range":range,"newText":"same range"}]},
                            {"label":"apricot", "kind":3, "sortText":"01", "filterText":"apricot"},
                            {"label":"apHidden", "kind":2, "sortText":"00"},
                        ],
                    }),
                };
                thread::spawn(move || {
                    if delay_ms > 0 {
                        thread::sleep(Duration::from_millis(delay_ms));
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/completion" if hold_first_completion => {
                completion_sequence += 1;
                let older = completion_sequence == 1;
                let request_id = message["id"].clone();
                let trace_path = trace_path.clone();
                trace(
                    &trace_path,
                    if older {
                        "older completion requested"
                    } else {
                        "newer completion requested"
                    },
                );
                thread::spawn(move || {
                    if older {
                        let release = trace_path.with_extension("release");
                        let deadline = std::time::Instant::now() + Duration::from_secs(5);
                        while !release.exists() && std::time::Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                    }
                    let label = if older {
                        "olderCompletion"
                    } else {
                        "newerCompletion"
                    };
                    // This branch ignores cancellation and always sends its answer.
                    send(json!({"jsonrpc":"2.0","id":request_id,"result":[{"label":label}]}));
                    trace(
                        &trace_path,
                        if older {
                            "older completion returned"
                        } else {
                            "newer completion returned"
                        },
                    );
                });
            }
            "textDocument/completion" => {
                let request_id = message["id"].clone();
                let Some(pending_id) = request_id.as_i64() else {
                    continue;
                };
                if let Ok(mut pending) = pending_completions.0.lock() {
                    pending.insert(pending_id);
                }
                let pending_completions = Arc::clone(&pending_completions);
                thread::spawn(move || {
                    let (pending, cancelled) = &*pending_completions;
                    let Ok(pending) = pending.lock() else {
                        return;
                    };
                    let Ok((mut pending, _)) = cancelled.wait_timeout_while(
                        pending,
                        Duration::from_millis(delay_ms),
                        |active| active.contains(&pending_id),
                    ) else {
                        return;
                    };
                    let should_respond = pending.remove(&pending_id);
                    drop(pending);
                    if should_respond {
                        send(json!({
                            "jsonrpc": "2.0",
                            "id": request_id,
                            "result": [{"label": "async_completion"}],
                        }));
                    }
                });
            }
            "workspace/symbol" if symbol_navigation => {
                let query = message["params"]["query"].as_str().unwrap();
                let name = if query.eq_ignore_ascii_case("pending") {
                    "Pending"
                } else {
                    "Shared"
                };
                let root_label = if symbol_root.ends_with("/right") {
                    "RightContainer"
                } else {
                    "LeftContainer"
                };
                let path = if name == "Pending" {
                    "pending.rs"
                } else {
                    "lib.rs"
                };
                let uri = format!("{symbol_root}/{path}");
                trace(&trace_path, &format!("{method} {root_label} {query}"));
                let result = json!([{
                    "name":name, "kind":23, "containerName":root_label, "location":{"uri":uri},
                    "data":{"provider":symbol_root,"payload":["opaque",42]}
                }]);
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "workspaceSymbol/resolve" if symbol_navigation => {
                let mut item = message["params"].clone();
                let id = message["id"].clone();
                let source_matches =
                    item["data"] == json!({"provider":symbol_root,"payload":["opaque",42]});
                trace(
                    &trace_path,
                    &format!(
                        "{method} {} {} {source_matches}",
                        item["containerName"], item["name"]
                    ),
                );
                let slow = item["name"] == "Pending";
                item["location"]["range"] = symbol_range(0, 20, 26);
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if slow {
                        let release = trace_path.with_extension("symbol-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "pending symbol resolved");
                    }
                    let result = if source_matches { item } else { Value::Null };
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "workspace/symbol" => {
                trace(&trace_path, method);
                let id = message["id"].clone();
                let delayed =
                    message.pointer("/params/query").and_then(Value::as_str) == Some("slow");
                thread::spawn(move || {
                    if delayed {
                        thread::sleep(Duration::from_millis(delay_ms));
                    }
                    send(json!({"jsonrpc": "2.0", "id": id, "result": [{
                        "name": "😀workspace_target", "kind": 12, "containerName": "fixture",
                        "location": {"uri": "file:///workspace/target.rs", "range": {
                            "start": {"line": 1, "character": 3},
                            "end": {"line": 1, "character": 9}
                        }}
                    }]}));
                });
            }
            "textDocument/definition"
            | "textDocument/declaration"
            | "textDocument/implementation"
            | "textDocument/typeDefinition"
                if navigation_list =>
            {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let slow = params["position"]["line"] == 1 && method == "textDocument/definition";
                let result = navigator_target(method, params);
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if slow {
                        let release = trace_path.with_extension("navigation-release");
                        let deadline = Instant::now() + Duration::from_secs(5);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "navigation delayed reply");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/definition" => {
                trace(&trace_path, method);
                send(json!({
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "result": [{
                        "targetUri": "file:///workspace/target.rs",
                        "targetRange": {
                            "start": {"line": 1, "character": 0},
                            "end": {"line": 1, "character": 10}
                        },
                        "targetSelectionRange": {
                            "start": {"line": 1, "character": 3},
                            "end": {"line": 1, "character": 9}
                        }
                    }, {
                        "targetUri": "file:///workspace/other.rs",
                        "targetRange": {
                            "start": {"line": 2, "character": 0},
                            "end": {"line": 4, "character": 1}
                        },
                        "targetSelectionRange": {
                            "start": {"line": 3, "character": 5},
                            "end": {"line": 3, "character": 11}
                        }
                    }]
                }));
            }
            "textDocument/declaration"
            | "textDocument/implementation"
            | "textDocument/typeDefinition" => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let location = |uri, line, start, end| {
                    json!({"uri": uri, "range": {
                        "start": {"line": line, "character": start},
                        "end": {"line": line, "character": end}
                    }})
                };
                let link = |uri, line, start, end| {
                    json!({"targetUri": uri, "targetRange": {
                        "start": {"line": line, "character": 0},
                        "end": {"line": line, "character": end + 4}
                    }, "targetSelectionRange": {
                        "start": {"line": line, "character": start},
                        "end": {"line": line, "character": end}
                    }})
                };
                let result = if params["position"]["character"] == 0 {
                    Value::Null
                } else {
                    match method {
                        "textDocument/declaration" => {
                            location("file:///workspace/kind.rs", 1, 7, 10)
                        }
                        "textDocument/implementation" => json!([
                            link("file:///workspace/imp.rs", 2, 13, 19),
                            link("file:///workspace/other_imp.rs", 6, 13, 18)
                        ]),
                        _ => json!([location("file:///workspace/imp.rs", 1, 11, 17)]),
                    }
                };
                let id = message["id"].clone();
                thread::spawn(move || {
                    thread::sleep(Duration::from_millis(delay_ms));
                    send(json!({"jsonrpc": "2.0", "id": id, "result": result}));
                });
            }
            "textDocument/prepareRename" if rename_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let line = params["position"]["line"].as_u64().unwrap_or_default();
                let id = &message["id"];
                let prefix = "fn caller() { /* 😀 */ ".len() as u64;
                let local = "fn shadow() { let alias = || {}; ".len() as u64;
                let result = match line {
                    0 => {
                        send(
                            json!({"jsonrpc":"2.0","id":id,"error":{"code":-32602,"message":"注释不能改名"}}),
                        );
                        continue;
                    }
                    1 => json!({"defaultBehavior":true}),
                    2 => json!({"range":symbol_range(2,prefix,prefix+5),"placeholder":"alias"}),
                    3 => symbol_range(3, local, local + 5),
                    _ => Value::Null,
                };
                send(json!({"jsonrpc":"2.0","id":id,"result":result}));
            }
            "textDocument/rename" if rename_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let uri = params["textDocument"]["uri"].as_str().unwrap();
                let line = params["position"]["line"].as_u64().unwrap_or_default();
                let name = &params["newName"];
                let requested = name.as_str().unwrap();
                let id = message["id"].clone();
                if requested == "拒绝" {
                    send(
                        json!({"jsonrpc":"2.0","id":id,"error":{"code":-32602,"message":"目标名称冲突"}}),
                    );
                    continue;
                }
                let delayed = requested == "等待";
                let mut changes = json!({});
                if line == 3 {
                    changes[uri] = json!([
                        rename_edit_at(3, "fn shadow() { let ", name),
                        rename_edit_at(3, "fn shadow() { let alias = || {}; ", name)
                    ]);
                } else {
                    let (root, _) = uri.rsplit_once('/').unwrap();
                    changes[uri] = json!([
                        rename_edit_at(1, "use crate::base as ", name),
                        rename_edit_at(2, "fn caller() { /* 😀 */ ", name),
                    ]);
                    changes[format!("{root}/usage.rs")] =
                        json!([rename_edit_at(0, "fn second() { /* 😀 */ ", name)]);
                }
                let result = if requested == "空结果" {
                    Value::Null
                } else if requested == "坐标不明" {
                    json!({"documentChanges":[
                        {"kind":"create","uri":uri,"options":{"ignoreIfExists":true}},
                        {"textDocument":{"uri":uri,"version":null},"edits":changes[uri]}
                    ]})
                } else {
                    json!({"changes":changes})
                };
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if delayed {
                        let release = trace_path.with_extension("rename-release");
                        let deadline = Instant::now() + Duration::from_secs(8);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "rename delayed reply");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/documentHighlight" if highlight_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let result = if params["position"] == json!({"line":1,"character":5}) {
                    json!([
                        {"range":symbol_range(1, 4, 8), "kind":3},
                        {"range":symbol_range(1, 9, 13), "kind":2},
                        {"range":symbol_range(1, 1, 8)},
                        {"range":symbol_range(1, 4, 99)}
                    ])
                } else {
                    Value::Null
                };
                send(json!({"jsonrpc":"2.0","id":message["id"],"result":result}));
            }
            "textDocument/references" if reference_list => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let delayed = params["position"]["line"] == 3;
                let result = reference_fixture_result(params);
                let id = message["id"].clone();
                let trace_path = trace_path.clone();
                thread::spawn(move || {
                    if delayed {
                        let release = trace_path.with_extension("reference-release");
                        let deadline = Instant::now() + Duration::from_secs(5);
                        while !release.exists() && Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                        trace(&trace_path, "references delayed reply");
                    }
                    send(json!({"jsonrpc":"2.0","id":id,"result":result}));
                });
            }
            "textDocument/references" => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let position = &params["position"];
                let error = match position["character"].as_u64() {
                    Some(4) => Some((-32603, "fixture references provider failure")),
                    Some(5) => Some((-32801, "fixture invalidated analysis")),
                    Some(6) => Some((-32800, "fixture request cancelled")),
                    Some(7) => Some((-32802, "fixture server cancelled")),
                    _ => None,
                };
                if let Some((code, detail)) = error {
                    send(json!({
                        "jsonrpc": "2.0",
                        "id": message["id"],
                        "error": {"code": code, "message": detail}
                    }));
                    continue;
                }
                let usage = |uri, line, character| {
                    json!({"uri": uri, "range": {
                        "start": {"line": line, "character": character},
                        "end": {"line": line, "character": character + 6}
                    }})
                };
                let result = match position["character"].as_u64() {
                    Some(0) => Value::Null,
                    Some(3) => json!(vec![
                        usage("file:///workspace/target.rs", 1, 2);
                        editor_lsp::MAX_REFERENCE_RESULTS + 1
                    ]),
                    _ => {
                        let mut locations = vec![
                            usage("file:///workspace/target.rs", 1, 2),
                            usage("file:///workspace/other.rs", 3, 5),
                        ];
                        if params["context"]["includeDeclaration"] == true {
                            locations.push(usage("file:///workspace/definition.rs", 0, 3));
                        }
                        json!(locations)
                    }
                };
                let id = message["id"].clone();
                thread::spawn(move || {
                    thread::sleep(Duration::from_millis(delay_ms));
                    send(json!({"jsonrpc": "2.0", "id": id, "result": result}));
                });
            }
            "textDocument/prepareCallHierarchy"
            | "textDocument/prepareTypeHierarchy"
            | "callHierarchy/incomingCalls"
            | "callHierarchy/outgoingCalls"
            | "typeHierarchy/supertypes"
            | "typeHierarchy/subtypes" => {
                let params = &message["params"];
                trace(&trace_path, &format!("{method} {params}"));
                let character = params
                    .pointer("/position/character")
                    .and_then(Value::as_u64);
                if let Some(code) = match character {
                    Some(4) => Some(-32603),
                    Some(5) => Some(-32801),
                    Some(6) => Some(-32800),
                    _ => None,
                } {
                    send(json!({
                        "jsonrpc": "2.0",
                        "id": message["id"],
                        "error": {"code": code, "message": "fixture hierarchy status"}
                    }));
                    continue;
                }

                let span = |line, start, end| {
                    json!({
                        "start": {"line": line, "character": start},
                        "end": {"line": line, "character": end},
                    })
                };
                let item = |name, kind, file, line, start, end| {
                    json!({
                        "name": name,
                        "kind": kind,
                        "detail": "fixture module",
                        "uri": format!("{}{file}", hierarchy_workspace_uri
                            .as_deref().unwrap_or("file:///E:/workspace/")),
                        "range": span(line, 0, 40),
                        "selectionRange": span(line, start, end),
                        "data": {"id": [name, "🦊", 7], "context": {"project": 1}},
                        "providerTag": [true, null, name],
                    })
                };
                let roots = |name, other, kind| {
                    let mut roots = vec![item(name, kind, "main.rs", 1, 2, 8)];
                    if hierarchy_workspace_uri.is_some() {
                        roots.push(item(other, kind, "main.rs", 2, 2, 7));
                    }
                    json!(roots)
                };
                let result = if character == Some(0) {
                    Value::Null
                } else {
                    match method {
                        "textDocument/prepareCallHierarchy" => roots("root", "other", 12),
                        "textDocument/prepareTypeHierarchy" => roots("Root", "Other", 23),
                        "callHierarchy/incomingCalls" => json!([{
                            "from": item("caller", 12, "caller.rs", 0, 7, 13),
                            "fromRanges": [span(0, 15, 21), span(0, 30, 36)]
                        }]),
                        "callHierarchy/outgoingCalls" => json!([{
                            "to": item("leaf", 12, "leaf.rs", 2, 8, 12),
                            "fromRanges": [span(1, 12, 16)]
                        }]),
                        "typeHierarchy/supertypes" => {
                            json!([item("Base", 11, "base.rs", 0, 6, 10)])
                        }
                        _ => json!([item("Derived", 23, "derived.rs", 3, 7, 14)]),
                    }
                };
                let id = message["id"].clone();
                let hold = hierarchy_workspace_uri.is_some()
                    && matches!(
                        method,
                        "callHierarchy/incomingCalls" | "typeHierarchy/subtypes"
                    );
                let release = trace_path.with_extension("release");
                let held_trace = hold.then(|| (trace_path.clone(), method.to_owned()));
                thread::spawn(move || {
                    // The workbench fixture controls when the first direction responds.
                    if hold {
                        let deadline = std::time::Instant::now() + Duration::from_secs(5);
                        while !release.exists() && std::time::Instant::now() < deadline {
                            thread::sleep(Duration::from_millis(10));
                        }
                    }
                    thread::sleep(Duration::from_millis(delay_ms));
                    send(json!({"jsonrpc": "2.0", "id": id, "result": result}));
                    if let Some((trace_path, method)) = held_trace {
                        trace(&trace_path, &format!("hierarchy response {method}"));
                    }
                });
            }
            "shutdown" => {
                trace(&trace_path, method);
                send(json!({
                    "jsonrpc": "2.0",
                    "id": message["id"],
                    "result": null,
                }));
            }
            "exit" => {
                trace(&trace_path, method);
                break;
            }
            _ => {}
        }
    }
}
