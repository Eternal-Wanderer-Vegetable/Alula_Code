use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let result = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    result.expect("valid FFI JSON")
}

fn finish(id: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        let response = take(ffi::alula_document_highlights_poll(id));
        if response["status"] != "pending" {
            return response;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn document_highlights_are_versioned_cancellable_and_local_to_the_attachment() {
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let uri = CString::new(path_to_uri(&fixture.path().join("a.css").to_string_lossy()).unwrap())
        .unwrap();
    let language = CString::new("css").unwrap();
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            fixture.path().join("trace.log"),
            "0",
            "document-highlights"
        ])
        .to_string(),
    )
    .unwrap();
    let doc = 56_900;
    let source = CString::new("\u{feff}\r\n😀item item").unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, source.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(ffi::alula_document_highlights_start(doc, 6, 5000))["supported"],
        false
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(doc, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    let open = || {
        assert_eq!(
            take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) })["ok"],
            true
        )
    };
    open();
    let start = |offset, timeout| {
        let result = take(ffi::alula_document_highlights_start(doc, offset, timeout));
        assert_eq!(result["supported"], true, "{result}");
        result["requestId"].as_u64().unwrap()
    };
    // Absolute UTF-16 offset 6 is line 1, UTF-8 column 5 at the server.
    let first = finish(start(6, 5000));
    assert_eq!(first["status"], "completed");
    assert_eq!(first["version"], 1);
    assert_eq!(
        first["highlights"],
        json!([
            {"start":5,"end":9,"kind":3},
            {"start":10,"end":14,"kind":2}
        ])
    );
    assert_eq!(finish(start(0, 5000))["highlights"], json!([]));
    assert_eq!(
        take(ffi::alula_document_highlights_start(doc, 4, 5000))["error"]["code"],
        "InvalidUtf16Offset"
    );
    let old = start(6, 5000);
    let current = start(6, 5000);
    assert_eq!(finish(old)["status"], "cancelled");
    assert_eq!(
        take(ffi::alula_document_highlights_cancel(current))["ok"],
        true
    );
    assert_eq!(finish(current)["status"], "cancelled");
    assert_eq!(finish(start(6, 0))["status"], "timeout");
    let stale = start(6, 5000);
    let edit =
        CString::new(json!([{"type":"insert","offset_utf16":0,"text":"x"}]).to_string()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
        2
    );
    assert_eq!(finish(stale)["status"], "stale");
    let closing = start(7, 5000);
    assert_eq!(take(ffi::alula_lsp_did_close(doc))["closed"], true);
    assert_eq!(finish(closing)["status"], "cancelled");
    open();
    let refreshed = finish(start(7, 5000));
    assert_eq!(refreshed["version"], 2);
    assert_eq!(refreshed["highlights"][0]["start"], 6);
    let shutting_down = start(7, 5000);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
    assert_eq!(finish(shutting_down)["status"], "cancelled");
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
}
