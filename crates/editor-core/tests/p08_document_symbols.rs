//! Exercise the real document symbol providers through the negotiated LSP and FFI.
use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let reply = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    reply.expect("valid FFI JSON")
}

fn finish(id: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let reply = take(ffi::alula_document_symbols_poll(id));
        if reply["status"] != "pending" {
            return reply;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_outlines_follow_the_draft_and_discard_old_versions() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let html = "<section>\n  <script>\n    function add(a, b) { return a + b; }\n    const sum = add(1, 2);\n    const broken = ;\n  </script>\n  <style>.a { colr: red; }</style>\n</section>";
    let css = ".item {\n  colr: red;\n}\n.item { color: blue; }";
    let object = r##"{
  "accent": "#aabbcc",
  "$defs": {"n":{"type":"string"}},
  "item": {"$ref":"#/$defs/n"},
  "bad": true,
}"##;

    for (language, server, input, expected, anchor, symbol) in [
        ("html", "server.mjs", html, 7, "function add", "add"),
        ("css", "stylesheet_server.mjs", css, 2, ".item", ".item"),
        ("json", "json_server.mjs", object, 7, "\"type\"", "type"),
    ] {
        let fixture = tempfile::tempdir().unwrap();
        let root = CString::new(fixture.path().to_str().unwrap()).unwrap();
        let file = fixture.path().join(format!("sample.{language}"));
        let uri = CString::new(path_to_uri(file.to_str().unwrap()).unwrap()).unwrap();
        let source = input.replace('\n', "\r\n");
        let bytes = format!("\u{feff}{source}");
        fs::write(&file, &bytes).unwrap();
        let command = CString::new(
            json!([
                runtime,
                repo.join("scripts/html-language-server").join(server)
            ])
            .to_string(),
        )
        .unwrap();
        let doc = 57_100;
        let text = CString::new(source.as_str()).unwrap();
        let mode = CString::new(language).unwrap();
        assert_eq!(
            take(unsafe { ffi::alula_doc_open(doc, text.as_ptr()) })["version"],
            1
        );
        assert_eq!(
            take(unsafe { ffi::alula_doc_set_uri(doc, uri.as_ptr()) })["known"],
            true
        );
        assert_eq!(
            take(ffi::alula_document_symbols_start(doc, 5000))["supported"],
            false
        );
        assert_eq!(
            take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
            true
        );
        assert_eq!(
            take(unsafe { ffi::alula_lsp_did_open(doc, mode.as_ptr()) })["ok"],
            true
        );
        let start = || {
            let reply = take(ffi::alula_document_symbols_start(doc, 8000));
            reply["requestId"]
                .as_u64()
                .unwrap_or_else(|| panic!("{reply}"))
        };
        let original = finish(start());
        assert_eq!(original["status"], "completed", "{original}");
        let rows = original["symbols"].as_array().unwrap();
        assert_eq!(rows.len(), expected, "{original}");
        let index = rows.iter().position(|item| item["name"] == symbol).unwrap();
        let offset = source[..source.find(anchor).unwrap()]
            .encode_utf16()
            .count();
        assert_eq!(rows[index]["start_utf16"], offset, "{original}");
        match language {
            "html" => {
                assert!(rows.iter().all(|item| item["parent_index"].is_null()));
                assert!(rows.iter().any(|item| item["name"] == ".a"));
            }
            "json" => {
                let parent = rows[index]["parent_index"].as_u64().unwrap() as usize;
                assert_eq!(rows[parent]["name"], "n");
                assert_eq!(
                    rows[rows[parent]["parent_index"].as_u64().unwrap() as usize]["name"],
                    "$defs"
                );
            }
            _ => assert!(rows.iter().all(|item| item["name"] == ".item")),
        }

        let cancelled = start();
        assert_eq!(
            take(ffi::alula_document_symbols_cancel(cancelled))["ok"],
            true
        );
        assert_eq!(finish(cancelled)["status"], "cancelled");
        let stale = start();
        let prefix = "/*🌟*/";
        let edit = CString::new(
            json!([{"type":"insert","offset_utf16":offset,"text":prefix}]).to_string(),
        )
        .unwrap();
        assert_eq!(
            take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
            2
        );
        assert_eq!(finish(stale)["status"], "stale");
        let changed = finish(start());
        assert_eq!(changed["version"], 2, "{changed}");
        assert_eq!(
            changed["symbols"][index]["start_utf16"],
            offset + prefix.encode_utf16().count(),
            "{changed}"
        );
        let closing = start();
        assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
        assert_eq!(finish(closing)["status"], "cancelled");
        assert_eq!(
            take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
            true
        );
        assert_eq!(fs::read(&file).unwrap(), bytes.as_bytes());
    }
}
