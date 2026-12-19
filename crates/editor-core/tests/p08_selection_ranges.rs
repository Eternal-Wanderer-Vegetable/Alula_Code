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
        let reply = take(ffi::alula_selection_ranges_poll(id));
        if reply["status"] != "pending" {
            return reply;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_selection_ranges_keep_cursor_order_and_strictly_grow() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    for (language, server, source, first, second) in [
        (
            "html",
            "server.mjs",
            "🌟<main>\r\n<section id=\"title\">text</section>\r\n</main>",
            "title",
            "main",
        ),
        (
            "css",
            "stylesheet_server.mjs",
            "/*🌟*/.item {\r\n color: blue;\r\n}",
            "blue",
            "item",
        ),
        (
            "json",
            "json_server.mjs",
            "{\"🌟\":\"text\",\r\n \"data\": [42,1]}",
            "42",
            "🌟",
        ),
        (
            "markdown",
            "markdown_server.mjs",
            "# 🌟 Title\r\n\r\n[See this](./notes.md)\r\n\r\n## Sub\r\n\r\nhello",
            "notes",
            "Title",
        ),
    ] {
        let fixture = tempfile::tempdir().unwrap();
        let path = fixture.path().join(format!("draft.{language}"));
        let bytes = format!("\u{feff}{source}");
        fs::write(&path, &bytes).unwrap();
        let root = CString::new(fixture.path().to_str().unwrap()).unwrap();
        let uri = CString::new(path_to_uri(path.to_str().unwrap()).unwrap()).unwrap();
        let text = CString::new(source).unwrap();
        let mode = CString::new(language).unwrap();
        let command = CString::new(
            json!([
                runtime,
                repo.join("scripts/html-language-server").join(server)
            ])
            .to_string(),
        )
        .unwrap();
        let doc = 57_300;
        assert_eq!(
            take(unsafe { ffi::alula_doc_open(doc, text.as_ptr()) })["version"],
            1
        );
        assert_eq!(
            take(unsafe { ffi::alula_doc_set_uri(doc, uri.as_ptr()) })["known"],
            true
        );
        let query = |items: &[usize]| {
            let input = CString::new(json!(items).to_string()).unwrap();
            take(unsafe { ffi::alula_selection_ranges_start(doc, input.as_ptr(), 8000) })
        };
        assert_eq!(query(&[0])["supported"], false);
        assert_eq!(query(&[])["error"]["code"], "InvalidArgument");
        assert_eq!(query(&[0; 257])["error"]["code"], "InvalidArgument");
        assert_eq!(
            take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
            true
        );
        assert_eq!(
            take(unsafe { ffi::alula_lsp_did_open(doc, mode.as_ptr()) })["ok"],
            true
        );
        let offset = |s: &str| source[..source.find(s).unwrap()].encode_utf16().count();
        assert_eq!(query(&[offset("🌟") + 1])["ok"], false);
        let points = [offset(first) + 1, offset(second)];
        let start = || query(&points)["requestId"].as_u64().unwrap();
        let result = finish(start());
        assert_eq!(result["status"], "completed", "{language}: {result}");
        let chains = result["chains"]
            .as_array()
            .unwrap_or_else(|| panic!("{language}: {result}"));
        assert_eq!(chains.len(), points.len());
        for (chain, point) in chains.iter().zip(points) {
            let mut inner = (point, point);
            let spans = chain.as_array().unwrap();
            assert!(!spans.is_empty());
            for span in spans {
                let start = span["start"].as_u64().unwrap() as usize;
                let end = span["end"].as_u64().unwrap() as usize;
                assert!(start <= inner.0 && end >= inner.1 && (start, end) != inner);
                inner = (start, end);
            }
        }
        if language == "json" {
            assert_eq!(chains[1][0], json!({"start":2,"end":4}));
        }
        let cancelled = start();
        assert_eq!(
            take(ffi::alula_selection_ranges_cancel(cancelled))["ok"],
            true
        );
        assert_eq!(finish(cancelled)["status"], "cancelled");
        let stale = start();
        let edit = CString::new(json!([{"type":"insert","offset_utf16":0,"text":" "}]).to_string())
            .unwrap();
        assert_eq!(
            take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
            2
        );
        assert_eq!(finish(stale)["status"], "stale");
        let closing = start();
        assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
        assert_eq!(finish(closing)["status"], "cancelled");
        assert_eq!(
            take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
            true
        );
        assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
    }
}
