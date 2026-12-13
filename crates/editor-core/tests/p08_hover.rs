use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs, thread,
    time::{Duration, Instant},
};

fn take(pointer: *mut c_char) -> Value {
    let value = unsafe { serde_json::from_slice(CStr::from_ptr(pointer).to_bytes()) };
    unsafe { ffi::alula_string_free(pointer) };
    value.expect("FFI JSON")
}

fn finish(id: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let result = take(ffi::alula_hover_poll(id));
        if result["status"] != "pending" {
            return result;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn hover_round_trips_utf8_ranges_and_cancels_closed_documents() {
    let fixture = tempfile::tempdir().unwrap();
    let path = fixture.path().join("fixture.rs");
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let uri = CString::new(path_to_uri(&path.to_string_lossy()).unwrap()).unwrap();
    let trace = fixture.path().join("hover.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "hover-list",
        ])
        .to_string(),
    )
    .unwrap();
    let text = CString::new("😀alpha beta\r\n\u{feff}second line").unwrap();
    let language = CString::new("rust").unwrap();
    let document = 82_904;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(document, text.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(document, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(document, root.as_ptr(), command.as_ptr()) })
            ["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(document, language.as_ptr()) })["ok"],
        true
    );

    let start = |offset| {
        let result = take(ffi::alula_hover_start(document, offset, 1500));
        result["requestId"]
            .as_u64()
            .unwrap_or_else(|| panic!("{result}"))
    };
    let beta = finish(start(9));
    assert_eq!(beta["version"], 1);
    assert_eq!(beta["hover"]["contents"][0]["format"], "plaintext");
    assert_eq!(beta["hover"]["contents"][0]["text"], "Beta documentation");
    assert_eq!(
        beta["hover"]["range"],
        json!({"startUtf16":8,"endUtf16":12})
    );
    assert!(finish(start(16))["hover"].is_null());

    let first_alpha = start(4);
    let deadline = Instant::now() + Duration::from_secs(3);
    while !fs::read_to_string(&trace)
        .unwrap_or_default()
        .lines()
        .any(|line| line.starts_with("textDocument/hover ") && line.contains(r#""character":6"#))
    {
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
    take(ffi::alula_hover_cancel(first_alpha));
    assert_eq!(finish(first_alpha)["status"], "cancelled");
    fs::write(trace.with_extension("hover-release"), "").unwrap();
    let alpha = finish(start(4));
    assert_eq!(
        alpha["hover"]["range"],
        json!({"startUtf16":2,"endUtf16":7})
    );
    assert_eq!(alpha["hover"]["contents"][0]["format"], "markdown");
    assert_eq!(alpha["hover"]["contents"][1]["language"], "rust");

    fs::remove_file(trace.with_extension("hover-release")).unwrap();
    let closing = start(4);
    assert_eq!(take(ffi::alula_doc_close(document))["removed"], true);
    assert_eq!(finish(closing)["status"], "cancelled");
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
