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

#[test]
#[ignore = "requires the pinned stylesheet language service in scripts/html-language-server"]
fn native_stylesheet_navigation_mirrors_provider_scopes_and_rejects_conflicts() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let node =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/stylesheet_server.mjs");
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path();
    fs::write(root.join("child.css"), ":root { --across: red; }").unwrap();
    fs::write(root.join("_palette.scss"), "$across: red;").unwrap();
    fs::write(root.join("vars.less"), "@across: red;").unwrap();
    let server = LspServer::spawn(
        root.to_str().unwrap(),
        &[
            node.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();
    assert_eq!(server.rename_provider(), Some(true));

    let examples = [
        (
            "css",
            concat!(
                ":root { --ink: red; --occupied: blue; }\r\n",
                "/*😀*/.card { color: var(--ink); }\r\n",
                ".card:hover { color: var(--missing); }\r\n",
                "@import \"./child.css\";\r\n",
                ".external { color: var(--across); }",
            ),
            ("var(--ink)", 6),
            "--tone",
            "--occupied",
            &[0, 1][..],
            "child.css",
            "./child.css",
        ),
        (
            "scss",
            concat!(
                "$tone: red;\r\n@mixin tone($color) {color: $color;}\r\n",
                "/*😀*/.outer { $tone: blue; $taken: green; color: $tone; ",
                ".inner { @include tone($tone); } }\r\n",
                ".second { color: $tone; }\r\n@use \"./palette\";",
            ),
            ("color: $tone", 9),
            "$local",
            "$taken",
            &[2, 2, 2][..],
            "_palette.scss",
            "./palette",
        ),
        (
            "less",
            concat!(
                "@ink: red;\r\n",
                "/*😀*/.outer { @ink: blue; @taken: blue; color: @ink; }\r\n",
                ".second { color: @ink; }\r\n@import \"./vars.less\";",
            ),
            ("color: @ink", 9),
            "@local",
            "@taken",
            &[1, 1][..],
            "vars.less",
            "./vars.less",
        ),
    ];
    for (language, text, (anchor, offset), name, conflict, expected_lines, link_file, link_text) in
        examples
    {
        let uri = normalize_uri(
            &path_to_uri(root.join(format!("demo.{language}")).to_str().unwrap()).unwrap(),
        );
        server.did_open(&uri, language, 1, text).unwrap();
        let request = |method, params| server.request(method, params, 3000).unwrap();
        let at = position(text, anchor, offset);
        let location = json!({"textDocument":{"uri":uri},"position":at});
        let definition = request("textDocument/definition", location.clone());
        assert_eq!(definition["uri"], uri);
        assert_eq!(definition["range"]["start"]["line"], expected_lines[0]);

        let references = |include_declaration| {
            request(
                "textDocument/references",
                json!({
                    "textDocument":{"uri":uri},
                    "position":at,
                    "context":{"includeDeclaration":include_declaration}
                }),
            )
        };
        let all_refs = references(true);
        let collect_lines = |locations: &Value| {
            locations
                .as_array()
                .unwrap()
                .iter()
                .map(|item| {
                    assert_eq!(item["uri"], uri);
                    item["range"]["start"]["line"].as_u64().unwrap()
                })
                .collect::<Vec<_>>()
        };
        assert_eq!(collect_lines(&all_refs), expected_lines);
        assert_eq!(collect_lines(&references(false)), expected_lines[1..]);
        let selected = request("textDocument/prepareRename", location.clone());
        assert_eq!(
            selected, all_refs[1]["range"],
            "{language}: the prepared range must identify the chosen use",
        );

        let rename = |new_name| {
            request(
                "textDocument/rename",
                json!({"textDocument":{"uri":uri},"position":at,"newName":new_name}),
            )
        };
        let refactor = rename(name);
        let document = &refactor["documentChanges"][0];
        assert_eq!(document["textDocument"], json!({"uri":uri,"version":1}));
        let edits = document["edits"].as_array().unwrap();
        assert_eq!(edits.len(), expected_lines.len());
        for (edit, reference) in edits.iter().zip(all_refs.as_array().unwrap()) {
            assert_eq!(edit["range"], reference["range"]);
            assert_eq!(edit["newText"], name);
        }
        assert_eq!(rename(conflict), Value::Null, "{language}: name collision");

        let links =
            serde_json::to_value(server.document_link_offsets(&uri, 3000).unwrap()).unwrap();
        assert_eq!(links.as_array().unwrap().len(), 1);
        assert!(links[0]["uri"]
            .as_str()
            .unwrap()
            .ends_with(&format!("/{link_file}")));
        let offset = text.split_once(link_text).unwrap().0.encode_utf16().count() - 1;
        assert_eq!(links[0]["startUtf16"], offset);
        assert_eq!(links[0]["endUtf16"], offset + link_text.len() + 2);

        if language == "css" {
            for missing in ["var(--missing)", "var(--across)"] {
                let params = json!({
                    "textDocument":{"uri":uri},
                    "position":position(text,missing,6),
                    "context":{"includeDeclaration":true}
                });
                assert_eq!(
                    request("textDocument/definition", params.clone()),
                    Value::Null
                );
                assert_eq!(
                    request("textDocument/references", params.clone()),
                    json!([])
                );
                assert_eq!(request("textDocument/prepareRename", params), Value::Null);
            }
            let selector = position(text, ".card {", 2);
            let result = request(
                "textDocument/rename",
                json!({"textDocument":{"uri":uri},"position":selector,"newName":".tile"}),
            );
            assert_eq!(
                result["documentChanges"][0]["edits"]
                    .as_array()
                    .unwrap()
                    .len(),
                2
            );
        } else if language == "scss" {
            let mixin = position(text, "@include tone", 11);
            let result = request(
                "textDocument/rename",
                json!({"textDocument":{"uri":uri},"position":mixin,"newName":"shade"}),
            );
            let edits = result["documentChanges"][0]["edits"].as_array().unwrap();
            assert_eq!(edits.len(), 2);
            assert!(edits.iter().all(|edit| edit["newText"] == "shade"));
        }
    }
    server.shutdown().unwrap();
}

#[test]
#[ignore = "requires the pinned stylesheet language service in scripts/html-language-server"]
fn native_stylesheet_formatting_and_colors_follow_dialect_and_resource() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let node =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/stylesheet_server.mjs");
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path();
    let server = LspServer::spawn(
        root.to_str().unwrap(),
        &[
            node.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();
    assert!(server.formatting_provider(false));
    assert!(server.formatting_provider(true));
    assert!(server.supports_document_colors());

    let cases = [
        (
            "css",
            ".card,.tile{color:rgba(34,51,68,.5);}",
            "rgba(34,51,68,.5)",
            "#22334480",
        ),
        ("scss", ".card{.nested{color:#1234;}}", "#1234", "#11223344"),
        (
            "less",
            ".card{.nested{color:rgba(34,51,68,.5);}}",
            "rgba(34,51,68,.5)",
            "#22334480",
        ),
    ];
    for (dialect, block, color, hex) in cases {
        let text = format!(".before{{margin:0;}}\r\n/*😀*/{block}\r\n.after{{padding:0;}}\r\n");
        let uri = normalize_uri(
            &path_to_uri(root.join(format!("fixture.{dialect}")).to_str().unwrap()).unwrap(),
        );
        server.did_open(&uri, dialect, 1, &text).unwrap();
        let configure = |enabled, brace| {
            server
                .configure_document_language(
                    &uri,
                    "stylesheet",
                    json!({"format":{"enable":enabled,"braceStyle":brace}}),
                )
                .unwrap();
        };
        let request = |method, params| server.request(method, params, 3000).unwrap();
        let document = json!({"uri":uri});
        let options = json!({"tabSize":2,"insertSpaces":true});
        configure(true, "expand");
        let full = request(
            "textDocument/formatting",
            json!({"textDocument":document,"options":options}),
        );
        let formatted_text = apply_stylesheet_format_edit(&text, &full);
        assert!(
            formatted_text.contains(".before\n{\n  margin: 0;\n}"),
            "{dialect}"
        );
        assert!(formatted_text.contains("/*😀*/"));
        let partial_params = json!({
            "textDocument":document,
            "options":options,
            "range":{"start":{"line":1,"character":0},"end":position(&text,"\r\n.after",0)}
        });
        let partial = request("textDocument/rangeFormatting", partial_params.clone());
        let partial_text = apply_stylesheet_format_edit(&text, &partial);
        assert!(partial_text.starts_with(".before{margin:0;}\r\n/*😀*/\n"));
        assert!(partial_text.ends_with("\r\n.after{padding:0;}\r\n"));
        if dialect != "css" {
            assert!(partial_text.contains("  .nested\n  {\n    color: "));
        }

        let colors = request(
            "textDocument/documentColor",
            json!({"textDocument":document}),
        );
        assert_eq!(colors.as_array().unwrap().len(), 1);
        assert!(colors[0]["color"]["alpha"].as_f64().unwrap() < 1.0);
        assert_eq!(
            colors[0]["range"],
            json!({"start":position(&text,color,0),"end":position(&text,color,color.len())})
        );
        let presentations = request(
            "textDocument/colorPresentation",
            json!({"textDocument":document,"color":colors[0]["color"],"range":colors[0]["range"]}),
        );
        let entries = presentations.as_array().unwrap();
        assert_eq!(entries.len(), 8, "{dialect}");
        assert_eq!(entries[1]["label"], hex);
        assert_eq!(entries[1]["textEdit"]["newText"], hex);
        assert_eq!(entries[1]["textEdit"]["range"], colors[0]["range"]);

        configure(false, "collapse");
        assert_eq!(
            request("textDocument/rangeFormatting", partial_params.clone()),
            json!([])
        );
        assert_eq!(
            request(
                "textDocument/documentColor",
                json!({"textDocument":document})
            ),
            colors
        );
        configure(true, "collapse");
        let collapsed = request("textDocument/rangeFormatting", partial_params);
        assert!(apply_stylesheet_format_edit(&text, &collapsed).contains(" {\n"));
        server.did_close(&uri).unwrap();
    }
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}

fn apply_stylesheet_format_edit(source: &str, edits: &Value) -> String {
    assert_eq!(edits.as_array().unwrap().len(), 1);
    let edit = &edits[0];
    let buffer = TextBuffer::open(source);
    let offset = |value: &Value| {
        buffer
            .offset_at_encoded_position(
                value["line"].as_u64().unwrap(),
                value["character"].as_u64().unwrap(),
                PositionEncoding::Utf16,
            )
            .unwrap()
    };
    let start = offset(&edit["range"]["start"]);
    let end = offset(&edit["range"]["end"]);
    let mut units: Vec<_> = source.encode_utf16().collect();
    units.splice(start..end, edit["newText"].as_str().unwrap().encode_utf16());
    String::from_utf16(&units).unwrap()
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_stylesheet_quick_fixes_require_a_current_intersecting_diagnostic() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let node =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let fixture = tempfile::tempdir().unwrap();
    let server = LspServer::spawn(
        fixture.path().to_str().unwrap(),
        &[
            node.to_string_lossy().into_owned(),
            repo.join("scripts/html-language-server/stylesheet_server.mjs")
                .to_string_lossy()
                .into_owned(),
        ],
    )
    .unwrap();
    assert_eq!(server.code_action_provider(), Some(false));

    let text = ".item {\r\n  /*🌟*/ colr: red;\r\n}\r\n";
    let caret = text[..text.find("colr").unwrap()].encode_utf16().count() + 1;
    let range = json!({"start": position(text, "colr", 0), "end": position(text, "colr", 4)});
    for dialect in ["css", "scss", "less"] {
        let path = fixture.path().join(format!("test.{dialect}"));
        let uri = normalize_uri(&path_to_uri(path.to_str().unwrap()).unwrap());
        let bytes = format!("\u{feff}{text}");
        fs::write(&path, &bytes).unwrap();
        server.did_open(&uri, dialect, 1, text).unwrap();
        let configure = |severity| {
            server
                .configure_document_language(
                    &uri,
                    "stylesheet",
                    json!({"validate":true, "lint":{"unknownProperties":severity}}),
                )
                .unwrap();
        };
        configure("warning");
        let problems = diagnostic_snapshot(&server, &uri, |items| {
            items.iter().any(|item| {
                item.message == "Unknown property: 'colr'" && item.document_version == Some(1)
            })
        });
        assert_eq!(problems.len(), 1);
        let fixes = |offset| {
            let response = server
                .code_actions_async(&uri, offset, offset, 1, Some("quickfix"), false)
                .unwrap()
                .unwrap()
                .wait(5000)
                .unwrap();
            server.code_action_list(response).unwrap()
        };
        assert_eq!(fixes(0), json!([]));
        let list = fixes(caret);
        let actions = list.as_array().unwrap();
        assert_eq!(actions.len(), 3, "{dialect}: {list}");
        for (entry, expected) in actions.iter().zip(["color", "clear", "clip"]) {
            assert_eq!(entry["kind"], "quickfix");
            let action: Value = serde_json::from_str(entry["action"].as_str().unwrap()).unwrap();
            let marker = &action["diagnostics"][0];
            assert_eq!(marker["code"], "unknownProperties");
            assert_eq!(marker["source"], dialect);
            assert_eq!(marker["range"], range);
            assert_eq!(marker["severity"], 2);
            let result = server.code_action_result(action).unwrap();
            assert!(result["command"].is_null());
            let change = &result["edit"]["documentChanges"][0];
            assert_eq!(change["textDocument"], json!({"uri":uri,"version":1}));
            assert_eq!(change["edits"], json!([{"range":range,"newText":expected}]));
        }
        configure("ignore");
        diagnostic_snapshot(&server, &uri, |items| items.is_empty());
        assert_eq!(fixes(caret), json!([]));
        server
            .did_change_full(&uri, 2, &text.replace("colr", "color"))
            .unwrap();
        assert!(server
            .code_actions_async(&uri, caret, caret, 1, Some("quickfix"), false)
            .unwrap()
            .is_none());
        assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
        server.did_close(&uri).unwrap();
    }
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}
