use std::{
    fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

use editor_buffer::{PositionEncoding, TextBuffer};
use editor_lsp::{normalize_uri, path_to_uri, Diagnostic, LspServer};
use serde_json::{json, Value};

fn boot(root: &Path) -> LspServer {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/json_server.mjs");
    LspServer::spawn(
        root.to_str().unwrap(),
        &[
            runtime.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap()
}

fn file_uri(path: &Path) -> String {
    normalize_uri(&path_to_uri(path.to_str().unwrap()).unwrap())
}

fn position(text: &str, phrase: &str, shift: usize) -> Value {
    let offset = text[..text.find(phrase).unwrap() + shift]
        .encode_utf16()
        .count();
    let buffer = TextBuffer::open(text);
    let (line, column) = buffer
        .encoded_position(offset, PositionEncoding::Utf16)
        .unwrap();
    json!({"line":line,"character":column})
}

fn wait_for(
    server: &LspServer,
    uri: &str,
    predicate: impl Fn(&[Diagnostic]) -> bool,
) -> Vec<Diagnostic> {
    let deadline = Instant::now() + Duration::from_secs(7);
    loop {
        let markers = server.diagnostics(uri);
        if predicate(&markers) {
            return markers;
        }
        assert!(Instant::now() < deadline, "{uri}: {markers:?}");
        thread::sleep(Duration::from_millis(20));
    }
}

fn labels(server: &LspServer, uri: &str, at: Value) -> Vec<String> {
    server
        .request(
            "textDocument/completion",
            json!({"textDocument":{"uri":uri},"position":at}),
            3000,
        )
        .unwrap()["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|item| item["label"].as_str().unwrap().to_owned())
        .collect()
}

fn modes(path: &Path, values: &[&str]) {
    fs::write(
        path,
        json!({"type":"string","enum":values,"description":"Local service mode"}).to_string(),
    )
    .unwrap();
}

#[test]
#[ignore = "requires the pinned Node runtime and JSON language service"]
fn native_json_dialects_local_associations_and_dependency_refresh() {
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path();
    let schemas = root.join("schemas");
    fs::create_dir(&schemas).unwrap();
    let main = schemas.join("main.json");
    let leaf = schemas.join("modes.json");
    fs::write(
        &main,
        json!({
            "type":"object",
            "properties":{
                "mode":{"$ref":"./modes.json"},
                "name":{"type":"string"},
            },
            "required":["name"],
        })
        .to_string(),
    )
    .unwrap();
    modes(&leaf, &["fast", "safe"]);
    let server = boot(root);
    assert!(server.formatting_provider(false));
    assert!(server.formatting_provider(true));

    let association = json!({
        "schemas":[
            {"url":file_uri(&main),"fileMatch":["assoc-*.json","!assoc-excluded.json"]},
            {"fileMatch":["assoc-*.json","!assoc-excluded.json"],"schema":{"required":["extra"]}},
        ]
    });
    let text = "{\r\n  // 😀 document\r\n  \"$schema\":\"./schemas/main.json\",\r\n  \"mode\":\"\",\r\n}\r\n";
    let mode = position(text, "\"mode\":\"\"", 8);
    let mut docs = Vec::new();
    for dialect in ["json", "jsonc"] {
        let uri = file_uri(&root.join(format!("document.{dialect}")));
        server.did_open(&uri, dialect, 1, text).unwrap();
        server
            .configure_document_language(&uri, "json", association.clone())
            .unwrap();
        let diagnostics = wait_for(&server, &uri, |items| items.len() >= 3);
        let trailing = diagnostics
            .iter()
            .find(|item| item.message == "Trailing comma")
            .unwrap();
        assert_eq!((trailing.line, trailing.character), (3, 11));
        assert_eq!(trailing.severity, if dialect == "json" { 1 } else { 2 });
        let comments = diagnostics
            .iter()
            .find(|item| item.message.contains("Comments are not permitted"));
        if dialect == "json" {
            let comments = comments.unwrap();
            assert_eq!(
                (comments.line, comments.character, comments.end_character),
                (1, 2, Some(16))
            );
        } else {
            assert!(comments.is_none());
        }
        assert!(diagnostics
            .iter()
            .any(|item| item.message == "Missing property \"name\"."));
        assert!(diagnostics
            .iter()
            .all(|item| item.document_version == Some(1)));
        assert_eq!(
            labels(&server, &uri, mode.clone()),
            ["\"fast\"", "\"safe\""]
        );
        let hover = server
            .request(
                "textDocument/hover",
                json!({"textDocument":{"uri":uri},"position":mode}),
                3000,
            )
            .unwrap();
        assert_eq!(hover["contents"], json!(["Local service mode"]));
        assert_eq!(hover["range"]["start"], json!({"line":3,"character":9}));

        let options = json!({"tabSize":2,"insertSpaces":true});
        let full = server
            .request(
                "textDocument/formatting",
                json!({"textDocument":{"uri":uri},"options":options}),
                3000,
            )
            .unwrap();
        assert_eq!(full.as_array().unwrap().len(), 3);
        assert_eq!(full[0]["range"]["start"], json!({"line":2,"character":12}));
        let partial = server
            .request(
                "textDocument/rangeFormatting",
                json!({"textDocument":{"uri":uri},"options":options,"range":{
                    "start":{"line":3,"character":0},"end":{"line":3,"character":12}
                }}),
                3000,
            )
            .unwrap();
        assert_eq!(partial.as_array().unwrap().len(), 1);
        assert_eq!(
            partial[0]["range"]["start"],
            json!({"line":3,"character":9})
        );
        docs.push(uri);
    }

    let associated = file_uri(&root.join("assoc-service.json"));
    server
        .did_open(&associated, "json", 1, "{\"mode\":\"\"}")
        .unwrap();
    server
        .configure_document_language(&associated, "json", association.clone())
        .unwrap();
    wait_for(&server, &associated, |items| {
        items
            .iter()
            .any(|item| item.message == "Missing property \"extra\".")
            && items
                .iter()
                .any(|item| item.message == "Missing property \"name\".")
    });
    let excluded = file_uri(&root.join("assoc-excluded.json"));
    server
        .did_open(&excluded, "json", 1, "{\"mode\":\"\"}")
        .unwrap();
    server
        .configure_document_language(&excluded, "json", association.clone())
        .unwrap();
    assert!(labels(&server, &excluded, json!({"line":0,"character":9})).is_empty());

    modes(&leaf, &["quick", "slow"]);
    wait_for(&server, &docs[1], |markers| {
        markers
            .iter()
            .any(|item| item.message.contains("\"quick\""))
    });
    assert_eq!(labels(&server, &docs[1], mode), ["\"quick\"", "\"slow\""]);

    fs::write(
        schemas.join("cyclic.json"),
        r#"{"type":"object","properties":{"nested":{"$ref":"./cyclic.json"}}}"#,
    )
    .unwrap();
    let cycle = file_uri(&root.join("example-cycle.json"));
    let cycle_text = r#"{"$schema":"./schemas/cyclic.json","nested":{}}"#;
    server.did_open(&cycle, "json", 1, cycle_text).unwrap();
    assert!(labels(&server, &cycle, position(cycle_text, "{}", 1))
        .iter()
        .any(|item| item == "nested"));

    let missing = file_uri(&root.join("example-missing.json"));
    server
        .did_open(
            &missing,
            "json",
            1,
            r#"{"$schema":"./schemas/missing.json"}"#,
        )
        .unwrap();
    let missing_markers = wait_for(&server, &missing, |items| {
        items
            .iter()
            .any(|item| item.message.contains("Schema not found"))
    });
    assert_eq!(
        (missing_markers[0].line, missing_markers[0].character),
        (0, 11)
    );
    fs::write(
        schemas.join("missing.json"),
        r#"{"type":"object","required":["nowExists"]}"#,
    )
    .unwrap();
    wait_for(&server, &missing, |items| {
        items.iter().any(|item| item.message.contains("nowExists"))
    });
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}

#[test]
#[ignore = "requires the pinned Node runtime and JSON language service"]
fn native_json_workspaces_resolve_equal_schema_paths_independently() {
    let fixture = tempfile::tempdir().unwrap();
    let mut services = Vec::new();
    for (name, allowed) in [("left", "alula-left"), ("right", "alula-right")] {
        let root = fixture.path().join(name);
        fs::create_dir(&root).unwrap();
        fs::write(
            root.join("schema.json"),
            json!({"type":"object","properties":{"mode":{"enum":[allowed]}}}).to_string(),
        )
        .unwrap();
        let server = boot(&root);
        let doc = file_uri(&root.join("document.json"));
        let source = r#"{"$schema":"./schema.json","mode":""}"#;
        server.did_open(&doc, "json", 1, source).unwrap();
        let at = position(source, "\"mode\":\"\"", 8);
        assert_eq!(
            labels(&server, &doc, at.clone()),
            [format!("\"{allowed}\"")]
        );
        services.push((server, doc, at, allowed));
    }
    let (left, _, _, _) = services.remove(0);
    left.shutdown().unwrap();
    assert!(!left.is_alive());
    let (right, doc, at, expected) = services.remove(0);
    assert!(right.is_alive());
    assert_eq!(labels(&right, &doc, at), [format!("\"{expected}\"")]);
    right.shutdown().unwrap();
}

#[test]
#[ignore = "requires the pinned Node runtime and JSON language service"]
fn native_snippet_profiles_and_json_reattach() {
    use editor_buffer::TextOp;
    use editor_doc::{atomic_save_with_options, LineEnding, TextFileOptions};
    use editor_lsp::{DiagnosticCode, FormattingOptions, FormattingTarget};

    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path();
    let server = boot(root);
    let text = "{\r\n // 🌟 comment\r\n \"greet\": { \"body\": \"Hello 🌟\" }\r\n}";
    let invalid = text.replace("\"Hello 🌟\"", "17");
    let comment = |diagnostic: &Diagnostic| diagnostic.code == Some(DiagnosticCode::Integer(521));
    for (relative, kind) in [
        ("sample.code-snippets", "global-snippets"),
        ("User/snippets/rust.json", "snippets"),
        ("User/profiles/work/snippets/rust.json", "snippets"),
    ] {
        let path = root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, format!("\u{feff}{text}")).unwrap();
        let uri = file_uri(&path);
        server.did_open(&uri, "snippets", 1, text).unwrap();
        wait_for(&server, &uri, |items| items.iter().any(comment));
        let configure = |format| {
            server.configure_document_language(&uri, "json", json!({
            "format":format,
            "configurationSchema":{"key":kind,"kind":kind,"uri":format!("vscode://schemas/{kind}")}
        })).unwrap()
        };
        configure(false);
        server.did_change_full(&uri, 2, &invalid).unwrap();
        let markers = wait_for(&server, &uri, |items| {
            items
                .iter()
                .any(|d| d.document_version == Some(2) && d.line == 2)
        });
        assert!(markers.iter().all(|d| !comment(d)), "{markers:?}");
        server.did_change_full(&uri, 3, text).unwrap();
        wait_for(&server, &uri, |items| items.is_empty());

        let format = |target| {
            let response = server
                .format_async(
                    &uri,
                    target,
                    FormattingOptions {
                        tab_size: 2,
                        insert_spaces: true,
                        trim_trailing_whitespace: false,
                        insert_final_newline: false,
                        trim_final_newlines: false,
                    },
                )
                .unwrap()
                .unwrap()
                .wait(5000)
                .unwrap();
            server
                .formatting_edits_utf16(uri.clone(), response)
                .unwrap()
        };
        assert_eq!(format(FormattingTarget::Document), json!([]));
        configure(true);
        let symbols = server
            .document_symbols_async(&uri)
            .unwrap()
            .unwrap()
            .wait(5000)
            .unwrap();
        assert_eq!(symbols[0]["name"], "greet");
        assert_eq!(symbols[0]["children"][0]["name"], "body");
        let edits = format(FormattingTarget::Document);
        let mut buffer = TextBuffer::open(text);
        assert_eq!(edits.as_array().unwrap().len(), 4, "{edits}");
        assert_eq!(
            format(FormattingTarget::Range(0, buffer.len_utf16())),
            edits
        );
        for edit in edits.as_array().unwrap().iter().rev() {
            let offset = |point: &Value| {
                buffer
                    .offset_at_encoded_position(
                        point["line"].as_u64().unwrap(),
                        point["character"].as_u64().unwrap(),
                        PositionEncoding::Utf16,
                    )
                    .unwrap()
            };
            let start = offset(&edit["range"]["start"]);
            let end = offset(&edit["range"]["end"]);
            buffer
                .apply_ops(&[
                    TextOp::Delete {
                        offset_utf16: start,
                        len_utf16: end - start,
                    },
                    TextOp::Insert {
                        offset_utf16: start,
                        text: edit["newText"].as_str().unwrap().to_owned(),
                    },
                ])
                .unwrap();
        }
        let formatted = buffer.text();
        assert_eq!(
            formatted,
            "{\r\n  // 🌟 comment\r\n  \"greet\": {\r\n    \"body\": \"Hello 🌟\"\r\n  }\r\n}"
        );
        server.did_change_full(&uri, 4, &formatted).unwrap();
        atomic_save_with_options(
            path.to_str().unwrap(),
            &formatted,
            TextFileOptions {
                bom: true,
                line_ending: LineEnding::CrLf,
                ..Default::default()
            },
        )
        .unwrap();
        server.did_save(&uri).unwrap();
        server.did_close(&uri).unwrap();
        server.did_open(&uri, "json", 5, &formatted).unwrap();
        wait_for(&server, &uri, |items| {
            items
                .iter()
                .any(|d| d.document_version == Some(5) && comment(d))
        });
        server.did_close(&uri).unwrap();
        server.did_open(&uri, "snippets", 6, &invalid).unwrap();
        configure(true);
        wait_for(&server, &uri, |items| {
            items
                .iter()
                .any(|d| d.document_version == Some(6) && d.line == 2)
        });
        server.did_close(&uri).unwrap();
        assert_eq!(
            fs::read_to_string(&path).unwrap(),
            format!("\u{feff}{formatted}")
        );
    }
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}
