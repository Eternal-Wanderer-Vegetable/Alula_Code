use std::{
    fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

use editor_buffer::{PositionEncoding, TextBuffer};
use editor_lsp::{normalize_uri, path_to_uri, Diagnostic, LspServer};
use serde_json::{json, Value};

fn diagnostic_snapshot(
    server: &LspServer,
    uri: &str,
    ready: impl Fn(&[Diagnostic]) -> bool,
) -> Vec<Diagnostic> {
    let deadline = Instant::now() + Duration::from_secs(6);
    loop {
        let diagnostics = server.diagnostics(uri);
        if ready(&diagnostics) {
            return diagnostics;
        }
        assert!(Instant::now() < deadline, "{uri}: {diagnostics:?}");
        thread::sleep(Duration::from_millis(20));
    }
}

fn position(text: &str, phrase: &str, suffix: usize) -> Value {
    let offset = text[..text.find(phrase).unwrap() + suffix]
        .encode_utf16()
        .count();
    let (line, character) = TextBuffer::open(text)
        .encoded_position(offset, PositionEncoding::Utf16)
        .unwrap();
    json!({"line":line,"character":character})
}

fn candidate(items: &Value, name: &str) -> Option<Value> {
    items["items"]
        .as_array()?
        .iter()
        .find(|item| item["label"] == name)
        .cloned()
}

fn write_data(path: &Path, name: &str, value: &str) {
    fs::write(
        path,
        json!({
            "version":1.1,
            "properties":[{
                "name":name,"description":format!("Description for {name}"),
                "values":[{"name":value}]
            }]
        })
        .to_string(),
    )
    .unwrap();
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_stylesheets_keep_dialects_lint_and_custom_data_separate() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let node =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/stylesheet_server.mjs");
    let fixture = tempfile::tempdir().unwrap();
    let left = fixture.path().join("left");
    let right = fixture.path().join("right");
    fs::create_dir(&left).unwrap();
    fs::create_dir(&right).unwrap();
    write_data(&left.join("data.json"), "alula-left", "luminous");
    write_data(&right.join("data.json"), "alula-right", "winter");
    let server = LspServer::spawn(
        left.to_str().unwrap(),
        &[
            node.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();
    let configure = |uri: &str, severity: &str, validate: bool, css_file: &str| {
        server
            .configure_document_language(
                uri,
                "stylesheet",
                json!({
                    "validate":validate,
                    "lint":{"unknownProperties":severity},
                    "completion":{
                        "triggerPropertyValueCompletion":true,
                        "completePropertyWithSemicolon":true
                    },
                    "customData":[{"base":left,"name":"data.json"},{"base":right,"name":css_file}]
                }),
            )
            .unwrap();
    };
    let complete = |uri: &str, at: Value| {
        server
            .request(
                "textDocument/completion",
                json!({"textDocument":{"uri":uri},"position":at}),
                3000,
            )
            .unwrap()
    };
    let cases = [
        (
            "css",
            ":root { --accent: red; }",
            "--accent",
            "warning",
            Some(2),
        ),
        ("scss", "$accent: red;", "$accent", "error", Some(1)),
        ("less", "@accent: red;", "@accent", "ignore", None),
    ];
    let mut opened = Vec::new();
    for (dialect, definition, variable, level, expected) in cases {
        let root = if dialect == "less" { &right } else { &left };
        let uri = normalize_uri(
            &path_to_uri(root.join(format!("fixture.{dialect}")).to_str().unwrap()).unwrap(),
        );
        let text = format!(
            "{definition}\r\n/*😀*/.card {{ color: rebe; colr: red; --custom: 1; alula-left: lumi; alula-right: wint; }}\r\n.bad {{ color: ; }}\r\n"
        );
        server.did_open(&uri, dialect, 1, &text).unwrap();
        configure(&uri, level, true, "data.json");

        let at_color = position(&text, "rebe;", 4);
        let results = complete(&uri, at_color.clone());
        let value = candidate(&results, "rebeccapurple").unwrap();
        assert_eq!(
            value["textEdit"]["range"],
            json!({"start":position(&text,"rebe;",0),"end":at_color}),
        );
        assert!(
            candidate(&results, variable).is_some(),
            "{dialect} {variable}"
        );
        assert!(candidate(&complete(&uri, position(&text, "lumi;", 4)), "luminous").is_some());
        assert!(candidate(&complete(&uri, position(&text, "wint;", 4)), "winter").is_some());
        let hover = server
            .request(
                "textDocument/hover",
                json!({
                    "textDocument":{"uri":uri},
                    "position":position(&text, "color: rebe", 2)
                }),
                3000,
            )
            .unwrap();
        assert!(hover["contents"].to_string().contains("color"));
        assert_eq!(hover["range"]["start"], position(&text, "color: rebe", 0));

        let problems = diagnostic_snapshot(&server, &uri, |items| {
            items
                .iter()
                .any(|item| item.message.contains("property value expected"))
                && items
                    .iter()
                    .find(|item| item.message == "Unknown property: 'colr'")
                    .map(|item| item.severity)
                    == expected
        });
        assert!(problems
            .iter()
            .all(|item| item.source.as_deref() == Some(dialect)));
        assert!(problems.iter().all(|item| item.document_version == Some(1)));
        assert!(problems
            .iter()
            .all(|item| !item.message.contains("--custom")));
        if let Some(item) = problems
            .iter()
            .find(|item| item.message == "Unknown property: 'colr'")
        {
            assert_eq!(
                item.character,
                position(&text, "colr", 0)["character"].as_u64().unwrap()
            );
        }
        opened.push((dialect, uri, text));
    }

    let css = &opened[0];
    let scss = &opened[1];
    let less = &opened[2];
    configure(&scss.1, "ignore", false, "data.json");
    configure(&less.1, "error", true, "data.json");
    diagnostic_snapshot(&server, &scss.1, |items| items.is_empty());
    diagnostic_snapshot(&server, &less.1, |items| {
        items
            .iter()
            .any(|item| item.severity == 1 && item.message == "Unknown property: 'colr'")
    });
    assert!(server
        .diagnostics(&css.1)
        .iter()
        .any(|item| item.severity == 2 && item.message == "Unknown property: 'colr'"));

    fs::write(right.join("data.json"), "{invalid css data").unwrap();
    let results = complete(&css.1, position(&css.2, "wint;", 4));
    assert!(candidate(&results, "winter").is_none());
    assert!(candidate(&complete(&css.1, position(&css.2, "lumi;", 4)), "luminous").is_some());
    diagnostic_snapshot(&server, &css.1, |items| {
        items
            .iter()
            .any(|item| item.message.starts_with("CSS custom data data.json:"))
    });

    write_data(&right.join("data.json"), "alula-right", "winter-refresh");
    let results = complete(&css.1, position(&css.2, "wint;", 4));
    assert!(candidate(&results, "winter-refresh").is_some());
    assert!(candidate(&results, "winter").is_none());
    diagnostic_snapshot(&server, &css.1, |items| {
        !items.is_empty()
            && items
                .iter()
                .all(|item| !item.message.starts_with("CSS custom data"))
    });
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}
