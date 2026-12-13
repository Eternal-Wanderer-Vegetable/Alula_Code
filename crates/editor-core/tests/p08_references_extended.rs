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

fn query(document: u64, offset: u64, include: bool) -> Value {
    let reply = take(ffi::alula_references_start(
        document,
        offset,
        u8::from(include),
        8000,
    ));
    let id = reply["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{reply}"));
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        let value = take(ffi::alula_references_poll(id));
        if value["status"] != "pending" {
            assert_eq!(value["status"], "completed", "{value}");
            return value;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn references_keep_large_results_and_report_unavailable_files() {
    let fixture = tempfile::tempdir().unwrap();
    let path = fixture.path().join("source.rs");
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let uri = CString::new(path_to_uri(&path.to_string_lossy()).unwrap()).unwrap();
    let trace = fixture.path().join("references.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "reference-list"
        ])
        .to_string(),
    )
    .unwrap();
    let text = CString::new("// header\r\n😀huge();\r\n😀wide();").unwrap();
    let language = CString::new("rust").unwrap();
    let doc = 82_906;
    fs::write(
        fixture.path().join("many.rs"),
        "// 😀 test();\r\n".repeat(2305),
    )
    .unwrap();
    for index in 0..22 {
        fs::write(
            fixture.path().join(format!("wide_{index:02}.rs")),
            "\u{feff}// 😀 test();\r\n",
        )
        .unwrap();
    }
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, text.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(doc, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) })["ok"],
        true
    );
    let offset = "// header\r\n😀".encode_utf16().count() as u64;
    let large = query(doc, offset, true);
    assert_eq!(large["unavailableCount"], 0);
    let entries = large["references"].as_array().unwrap();
    assert_eq!(entries.len(), 2305);
    assert_eq!(entries.last().unwrap()["line"], 2304);
    assert_eq!(entries.last().unwrap()["character"], 6);

    let offset = "// header\r\n😀huge();\r\n😀".encode_utf16().count() as u64;
    let wide = query(doc, offset, false);
    let entries = wide["references"].as_array().unwrap();
    assert_eq!(entries.len(), 22);
    assert_eq!(wide["unavailableCount"], 1);
    assert!(entries[0]["uri"].as_str().unwrap().ends_with("wide_21.rs"));
    assert!(entries[21]["uri"].as_str().unwrap().ends_with("wide_00.rs"));
    assert!(entries
        .iter()
        .all(|entry| entry["character"] == 6 && entry["endCharacter"] == 10));
    let trace = fs::read_to_string(trace).unwrap();
    assert!(trace.contains(r#""includeDeclaration":true"#));
    assert!(trace.contains(r#""includeDeclaration":false"#));
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
