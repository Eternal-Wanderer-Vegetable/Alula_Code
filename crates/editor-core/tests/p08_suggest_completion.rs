use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    ptr, thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let result = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    result.expect("FFI JSON")
}

fn finish(start: Value) -> Value {
    let request = start["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{start}"));
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let result = take(ffi::alula_completion_poll(request));
        if result["status"] != "pending" {
            assert_eq!(result["status"], "completed", "{result}");
            return result;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn completion_context_preserves_candidate_metadata_and_utf16_wire_position() {
    let directory = tempfile::tempdir().unwrap();
    let root = CString::new(directory.path().to_string_lossy().as_bytes()).unwrap();
    let trace = directory.path().join("completion.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "suggest-list-utf8",
        ])
        .to_string(),
    )
    .unwrap();
    let id = 82_601;
    let source = "\u{feff}🦊\r\n😀.";
    let content = CString::new(source).unwrap();
    let uri =
        CString::new(path_to_uri(&directory.path().join("fixture.rs").to_string_lossy()).unwrap())
            .unwrap();
    let language = CString::new("rust").unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(id, content.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(id, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(id, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(id, language.as_ptr()) })["ok"],
        true
    );
    assert_eq!(
        take(ffi::alula_completion_triggers(id)),
        json!({"ok": true, "supported": true, "characters": ["."]})
    );
    assert_eq!(
        take(ffi::alula_completion_triggers(id + 1)),
        json!({"ok": true, "supported": false, "characters": []})
    );

    let offset = source.encode_utf16().count() as u64;
    let dot = CString::new(".").unwrap();
    let request = |kind, character| {
        finish(take(unsafe {
            ffi::alula_completion_start_context(id, offset, 1500, kind, character)
        }))
    };
    let manual = request(1, ptr::null());
    assert_eq!(manual["isIncomplete"], true);
    assert_eq!(manual["items"][0], "apple()");
    assert_eq!(manual["candidates"][0]["label"], "apple");
    assert_eq!(manual["candidates"][0]["metadata"]["preselect"], true);
    assert_eq!(
        manual["candidates"][0]["metadata"]["data"]["origin"],
        "test"
    );
    assert_eq!(manual["candidates"][1]["metadata"]["sortText"], "01");
    let utf16 = json!({
        "start":{"line":1,"character":2},
        "end":{"line":1,"character":3}
    });
    assert_eq!(
        manual["candidates"][0]["metadata"]["textEdit"]["range"],
        utf16
    );
    assert_eq!(
        manual["candidates"][0]["metadata"]["additionalTextEdits"][0]["range"],
        utf16
    );

    let triggered = request(2, dot.as_ptr());
    assert_eq!(triggered["isIncomplete"], false);
    assert_eq!(triggered["candidates"][0]["label"], "fieldWork");
    let incomplete = request(3, ptr::null());
    assert_eq!(incomplete["candidates"][1]["label"], "applet");

    let trace = std::fs::read_to_string(trace).unwrap();
    let messages: Vec<Value> = trace
        .lines()
        .filter_map(|line| line.strip_prefix("textDocument/completion "))
        .map(|params| serde_json::from_str(params).unwrap())
        .collect();
    assert_eq!(messages.len(), 3);
    for message in &messages {
        assert_eq!(message["position"], json!({"line":1,"character":5}));
    }
    assert_eq!(messages[0]["context"], json!({"triggerKind":1}));
    assert_eq!(
        messages[1]["context"],
        json!({"triggerKind":2,"triggerCharacter":"."})
    );
    assert_eq!(messages[2]["context"], json!({"triggerKind":3}));
    assert_eq!(take(ffi::alula_doc_resync(id))["content"], source);
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
