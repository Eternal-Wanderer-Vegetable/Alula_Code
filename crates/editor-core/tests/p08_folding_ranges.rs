//! The Markdown provider can exceed the requested limit. Exercise host limiting,
//! lifecycle and UTF-16 offsets through the real server and versioned ABI.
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
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        let result = take(ffi::alula_folding_ranges_poll(id));
        if result["status"] != "pending" {
            return result;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_markdown_folds_obey_limits_and_discard_stale_versions() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_str().unwrap()).unwrap();
    let path = fixture.path().join("draft.md");
    let uri = CString::new(path_to_uri(path.to_str().unwrap()).unwrap()).unwrap();
    let text = "# 🌟\r\n\r\nhello\r\n\r\n## Inner\r\n\r\n~~~js\r\nalert(1)\r\n~~~\r\n\r\n# Tail\r\n\r\nend";
    let bytes = format!("\u{feff}{text}");
    fs::write(&path, &bytes).unwrap();
    let source = CString::new(text).unwrap();
    let language = CString::new("markdown").unwrap();
    let command = CString::new(
        json!([
            runtime,
            repo.join("scripts/html-language-server/markdown_server.mjs")
        ])
        .to_string(),
    )
    .unwrap();
    let doc = 57_200;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, source.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(doc, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(ffi::alula_folding_ranges_start(doc, 10, 5000))["supported"],
        false
    );
    for limit in [0, 65_001] {
        assert_eq!(
            take(ffi::alula_folding_ranges_start(doc, limit, 5000))["error"]["code"],
            "InvalidArgument"
        );
    }
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) })["ok"],
        true
    );
    let start = |limit| {
        let reply = take(ffi::alula_folding_ranges_start(doc, limit, 5000));
        reply["requestId"]
            .as_u64()
            .unwrap_or_else(|| panic!("{reply}"))
    };
    let all = finish(start(65_000));
    assert_eq!(all["status"], "completed", "{all}");
    let rows = all["ranges"].as_array().unwrap();
    assert_eq!(rows.len(), 4, "{all}");
    let tail = text[..text.find("# Tail").unwrap()].encode_utf16().count();
    assert_eq!(rows[3]["startUtf16"], tail);
    assert_eq!(rows[3]["startLine"], 10);
    assert_eq!(finish(start(2))["ranges"], json!([rows[0], rows[3]]));
    let old = start(2);
    let next = start(2);
    assert_eq!(finish(old)["status"], "cancelled");
    assert_eq!(take(ffi::alula_folding_ranges_cancel(next))["ok"], true);
    assert_eq!(finish(next)["status"], "cancelled");
    let stale = start(2);
    let edit =
        CString::new(json!([{"type":"insert","offset_utf16":2,"text":"🌟"}]).to_string()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
        2
    );
    assert_eq!(finish(stale)["status"], "stale");
    let changed = finish(start(2));
    assert_eq!(changed["version"], 2);
    assert_eq!(changed["ranges"][1]["startUtf16"], tail + 2);
    let closing = start(2);
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
    assert_eq!(finish(closing)["status"], "cancelled");
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
    assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
}
