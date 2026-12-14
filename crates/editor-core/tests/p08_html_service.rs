use std::fs;
use std::path::Path;

use editor_buffer::{PositionEncoding, TextBuffer};
use editor_lsp::{normalize_uri, path_to_uri, LspServer};
use serde_json::{json, Value};

fn label<'a>(items: &'a Value, name: &str) -> Option<&'a Value> {
    items["items"]
        .as_array()?
        .iter()
        .find(|item| item["label"].as_str() == Some(name))
}

fn apply_formatting_edit(source: &str, edits: &Value) -> String {
    assert_eq!(edits.as_array().unwrap().len(), 1);
    let edit = &edits[0];
    let buffer = TextBuffer::open(source);
    let offset = |position: &Value| {
        buffer
            .offset_at_encoded_position(
                position["line"].as_u64().unwrap(),
                position["character"].as_u64().unwrap(),
                PositionEncoding::Utf16,
            )
            .unwrap()
    };
    let start = offset(&edit["range"]["start"]);
    let end = offset(&edit["range"]["end"]);
    let mut utf16: Vec<_> = source.encode_utf16().collect();
    utf16.splice(start..end, edit["newText"].as_str().unwrap().encode_utf16());
    String::from_utf16(&utf16).unwrap()
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_html_completion_hover_links_and_custom_data_refresh() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/server.mjs");
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path();
    fs::write(root.join("child.html"), "child").unwrap();
    let data = root.join("html-data.json");
    fs::write(&data, r#"{"version":1.1,"tags":[{"name":"alula-panel","description":"Project panel documentation","attributes":[{"name":"mode","values":[{"name":"ready"}]}]}]}"#).unwrap();
    let uri = normalize_uri(&path_to_uri(root.join("index.html").to_str().unwrap()).unwrap());
    let server = LspServer::spawn(
        root.to_str().unwrap(),
        &[
            runtime.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();

    let text = "\u{feff}<alu>\r\n<input dis>\r\n<alula-panel mo>\r\n<alula-panel mode=\"re\">\r\n<a href=\"./chi\">partial</a>\r\n😀<a href=\"./child.html\">link</a>\r\n<butt>\r\n";
    server.did_open(&uri, "html", 1, text).unwrap();
    server
        .configure_html_document(
            &uri,
            json!({
                "customData": ["html-data.json"],
                "attributeDefaultValue": "singlequotes",
            }),
        )
        .unwrap();
    let request = |method, line, character| {
        server.request(
        method,
        json!({"textDocument":{"uri":uri}, "position":{"line":line, "character":character}}),
        3000,
    ).unwrap()
    };
    let tags = request("textDocument/completion", 0, 5);
    assert!(label(&tags, "alula-panel").is_some(), "{tags}");
    let boolean = request("textDocument/completion", 1, 10);
    assert_eq!(
        label(&boolean, "disabled").unwrap()["textEdit"]["newText"],
        "disabled"
    );
    let attrs = request("textDocument/completion", 2, 14);
    let attr = label(&attrs, "mode").unwrap();
    assert_eq!(attr["insertTextFormat"], 2);
    assert_eq!(attr["textEdit"]["newText"], "mode='$1'");
    let values = request("textDocument/completion", 3, 21);
    assert!(label(&values, "ready").is_some(), "{values}");
    let paths = request("textDocument/completion", 4, 14);
    assert!(label(&paths, "child.html").is_some(), "{paths}");
    let hover = request("textDocument/hover", 2, 6);
    assert!(hover["contents"]["value"]
        .as_str()
        .unwrap()
        .contains("Project panel documentation"));
    let links = serde_json::to_value(server.document_link_offsets(&uri, 3000).unwrap()).unwrap();
    let links = links.as_array().unwrap();
    let start = text
        .split("./child.html")
        .next()
        .unwrap()
        .encode_utf16()
        .count();
    let link = links
        .iter()
        .find(|item| item["startUtf16"].as_u64() == Some(start as u64))
        .unwrap();
    assert_eq!(link["endUtf16"], start + "./child.html".len());
    assert!(link["uri"].as_str().unwrap().ends_with("/child.html"));
    assert!(label(&request("textDocument/completion", 6, 5), "button").is_some());

    fs::write(
        &data,
        r#"{"version":1.1,"tags":[{"name":"alula-updated"}]}"#,
    )
    .unwrap();
    let tags = request("textDocument/completion", 0, 5);
    assert!(label(&tags, "alula-updated").is_some());
    assert!(label(&tags, "alula-panel").is_none());
    server
        .configure_html_document(
            &uri,
            json!({
                "customData": ["html-data.json"],
                "suggest": {"html5": false}
            }),
        )
        .unwrap();
    assert!(label(&request("textDocument/completion", 6, 5), "button").is_none());
    assert!(label(&request("textDocument/completion", 0, 5), "alula-updated").is_some());
    fs::write(&data, "{invalid").unwrap();
    let tags = request("textDocument/completion", 0, 5);
    assert!(label(&tags, "alula-updated").is_none());
    assert!(server
        .diagnostics(&uri)
        .iter()
        .any(|item| item.message.contains("HTML custom data html-data.json")));
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_html_linked_ranges_auto_close_and_range_formatting() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/server.mjs");
    let root = tempfile::tempdir().unwrap();
    let uri =
        normalize_uri(&path_to_uri(root.path().join("index.html").to_str().unwrap()).unwrap());
    let server = LspServer::spawn(
        root.path().to_str().unwrap(),
        &[
            runtime.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();
    let text = "\u{feff}<div>\r\n😀<div class=\"q\">x</div>\r\n</div>\r\n<!-- <div>comment</div> -->\r\n<br>\r\n<section>";
    let buffer = editor_buffer::TextBuffer::open(text);
    server.did_open(&uri, "html", 1, text).unwrap();
    let offset = |needle: &str| text.split_once(needle).unwrap().0.encode_utf16().count();
    let inner_start = offset("div class");
    let inner_end = offset("div>\r\n</div>");
    assert_eq!(
        server
            .html_linked_editing(&uri, &buffer, inner_start + 1)
            .unwrap(),
        json!({"ranges":[[inner_start, inner_start + 3],[inner_end, inner_end + 3]]})
    );
    assert_eq!(
        server
            .html_linked_editing(&uri, &buffer, offset("div>comment") + 1)
            .unwrap(),
        Value::Null
    );
    assert_eq!(
        server
            .html_linked_editing(&uri, &buffer, offset("br>") + 1)
            .unwrap(),
        Value::Null
    );
    assert_eq!(
        server
            .html_closing_tag(&uri, &buffer, offset("br>") + 3)
            .unwrap(),
        Value::Null
    );
    assert_eq!(
        server
            .html_closing_tag(&uri, &buffer, text.encode_utf16().count())
            .unwrap(),
        "$0</section>"
    );
    let slash = "<section>\n</";
    server.did_change_full(&uri, 2, slash).unwrap();
    assert_eq!(
        server
            .html_closing_tag(&uri, &editor_buffer::TextBuffer::open(slash), slash.len())
            .unwrap(),
        "section>"
    );
    server
        .configure_html_document(&uri, json!({"autoClosingTags": false}))
        .unwrap();
    assert_eq!(
        server
            .html_closing_tag(&uri, &editor_buffer::TextBuffer::open(slash), slash.len())
            .unwrap(),
        Value::Null
    );

    let source = "<aside>before</aside>\n<section id=\"x\"\n title=\"y\"><!--keep--><p>value</p></section>\n<footer>after</footer>\n";
    let formatted =
        "<section id=\"x\"\n         title=\"y\"><!--keep-->\n  <p>value</p>\n</section>";
    server.did_change_full(&uri, 3, source).unwrap();
    server
        .configure_html_document(
            &uri,
            json!({
                "format": {"enable": true, "wrapAttributes": "force-aligned", "extraLiners": ""}
            }),
        )
        .unwrap();
    let options = json!({"tabSize":2,"insertSpaces":true,"insertFinalNewline":false});
    let document = server
        .request(
            "textDocument/formatting",
            json!({"textDocument":{"uri":uri},"options":options}),
            3000,
        )
        .unwrap();
    assert_eq!(
        apply_formatting_edit(source, &document),
        format!("<aside>before</aside>\n{formatted}\n<footer>after</footer>")
    );
    let selection = server
        .request(
            "textDocument/rangeFormatting",
            json!({
                "textDocument":{"uri":uri},
                "options":options,
                "range":{"start":{"line":1,"character":0},"end":{"line":3,"character":0}}
            }),
            3000,
        )
        .unwrap();
    assert_eq!(selection[0]["range"]["start"]["line"], 2);
    assert_eq!(
        apply_formatting_edit(source, &selection),
        format!("<aside>before</aside>\n{formatted}\n<footer>after</footer>\n")
    );
    server
        .configure_html_document(&uri, json!({"format":{"enable":false}}))
        .unwrap();
    assert_eq!(
        server
            .request(
                "textDocument/formatting",
                json!({"textDocument":{"uri":uri},"options":options}),
                3000
            )
            .unwrap(),
        json!([])
    );
    server.shutdown().unwrap();
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_html_embedded_modes_preserve_host_ranges_and_diagnostic_versions() {
    use std::thread;
    use std::time::{Duration, Instant};

    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let node =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let script = repo.join("scripts/html-language-server/server.mjs");
    let folder = tempfile::tempdir().unwrap();
    let root = folder.path();
    fs::write(root.join("child.png"), "").unwrap();
    fs::write(root.join("bad-data.json"), "{invalid").unwrap();
    let uri = normalize_uri(&path_to_uri(root.join("index.html").to_str().unwrap()).unwrap());
    let server = LspServer::spawn(
        root.to_str().unwrap(),
        &[
            node.to_string_lossy().into_owned(),
            script.to_string_lossy().into_owned(),
        ],
    )
    .unwrap();
    assert!(server.supports_document_colors());

    let text = concat!(
        "\u{feff}😀<main title=\"#bbaacc\">colr: red; const x = ;</main>\r\n",
        "😀<style> .card { colr: red; color: #48a0cc; background: url(\"./ch\"); } </style>\r\n",
        "<div style=\"color:re; border-color:#00ff00\" onclick=\"document.bo\"></div>\r\n",
        "<script>const x = ; document.bo</script>\r\n",
        "<a href=\"./child.png\">child</a>\r\n",
        "<script type=\"application/ld+json\">{a:</script>\r\n",
        "<style> .tail { color: blue; }",
    );
    server.did_open(&uri, "html", 1, text).unwrap();
    let set_validation = |styles, scripts| {
        server
            .configure_html_document(
                &uri,
                json!({
                    "customData": ["bad-data.json"],
                    "validate": {"styles": styles, "scripts": scripts}
                }),
            )
            .unwrap();
    };
    set_validation(true, true);
    let parse = |phrase: &str, cursor: usize, last: bool| {
        let index = if last {
            text.rfind(phrase)
        } else {
            text.find(phrase)
        }
        .unwrap();
        let buffer = TextBuffer::open(text);
        let offset = text[..index + cursor].encode_utf16().count();
        let (line, column) = buffer
            .encoded_position(offset, PositionEncoding::Utf16)
            .unwrap();
        json!({"line": line, "character": column})
    };
    let complete = |position| {
        server
            .request(
                "textDocument/completion",
                json!({"textDocument":{"uri":uri},"position":position}),
                4000,
            )
            .unwrap()
    };
    for (phrase, from, until, last, name) in [
        ("./ch", 2, 4, false, "child.png"),
        ("color:re", 6, 8, false, "red"),
        ("document.bo", 9, 11, false, "body"),
        ("document.bo", 9, 11, true, "body"),
    ] {
        let candidates = complete(parse(phrase, until, last));
        let item = label(&candidates, name).unwrap();
        assert_eq!(
            item["textEdit"]["range"],
            json!({"start":parse(phrase,from,last),"end":parse(phrase,until,last)})
        );
        if name == "body" {
            let resolved = server
                .request("completionItem/resolve", item.clone(), 3000)
                .unwrap();
            assert!(resolved["detail"].as_str().unwrap().contains("HTMLElement"));
        }
    }
    assert!(complete(parse("{a:", 3, false))["items"]
        .as_array()
        .unwrap()
        .is_empty());

    let colors = |server: &LspServer| {
        server
            .request(
                "textDocument/documentColor",
                json!({"textDocument":{"uri":uri}}),
                3000,
            )
            .unwrap()
    };
    let result = colors(&server);
    let items = result.as_array().unwrap();
    assert_eq!(items.len(), 4, "{result}");
    for (index, literal) in [(1, "#48a0cc"), (2, "#00ff00"), (3, "blue")] {
        assert_eq!(
            items[index]["range"],
            json!({"start":parse(literal,0,false),"end":parse(literal,literal.len(),false)})
        );
    }
    let presentation = server
        .request(
            "textDocument/colorPresentation",
            json!({"textDocument":{"uri":uri},"range":items[1]["range"],"color":items[1]["color"]}),
            3000,
        )
        .unwrap();
    assert!(presentation.as_array().unwrap().iter().any(|item| {
        item["label"] == "#48a0cc" && item["textEdit"]["range"] == items[1]["range"]
    }));
    let links = serde_json::to_value(server.document_link_offsets(&uri, 3000).unwrap()).unwrap();
    assert_eq!(links.as_array().unwrap().len(), 1);
    let link_start = text
        .split_once("./child.png")
        .unwrap()
        .0
        .encode_utf16()
        .count();
    assert_eq!(links[0]["startUtf16"], link_start);
    assert_eq!(links[0]["endUtf16"], link_start + "./child.png".len());

    let await_sources = |names: &[&str], version| {
        let deadline = Instant::now() + Duration::from_secs(8);
        loop {
            let problems = server.diagnostics(&uri);
            let actual: Vec<_> = problems
                .iter()
                .filter_map(|entry| entry.source.as_deref())
                .collect();
            if actual == names && problems.iter().all(|d| d.document_version == Some(version)) {
                return problems;
            }
            assert!(
                Instant::now() < deadline,
                "Expected {names:?}, got {problems:?}"
            );
            thread::sleep(Duration::from_millis(20));
        }
    };
    let problems = await_sources(&["HTML", "css", "javascript"], 1);
    assert_eq!(problems[1].message, "Unknown property: 'colr'");
    let colr = parse("colr", 0, true);
    assert_eq!(problems[1].line, colr["line"].as_u64().unwrap());
    assert_eq!(problems[1].character, colr["character"].as_u64().unwrap());
    assert_eq!(problems[2].message, "Expression expected.");
    assert_eq!(problems[2].line, 3);

    set_validation(true, false);
    await_sources(&["HTML", "css"], 1);
    set_validation(false, true);
    await_sources(&["HTML", "javascript"], 1);
    set_validation(true, true);
    await_sources(&["HTML", "css", "javascript"], 1);

    server
        .did_change_full(&uri, 2, "<script>let x = ;")
        .unwrap();
    server
        .did_change_full(&uri, 3, "😀<main>colr: red; const x = ;</main>")
        .unwrap();
    await_sources(&["HTML"], 3);
    assert_eq!(colors(&server), json!([]));
    thread::sleep(Duration::from_millis(350));
    await_sources(&["HTML"], 3);
    server.did_close(&uri).unwrap();
    await_sources(&[], 3);
    server.shutdown().unwrap();
    assert!(!server.is_alive());
}
