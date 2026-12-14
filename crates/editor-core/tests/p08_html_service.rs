use std::fs;
use std::path::Path;

use editor_lsp::{normalize_uri, path_to_uri, LspServer};
use serde_json::{json, Value};

fn label<'a>(items: &'a Value, name: &str) -> Option<&'a Value> {
    items["items"]
        .as_array()?
        .iter()
        .find(|item| item["label"].as_str() == Some(name))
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
