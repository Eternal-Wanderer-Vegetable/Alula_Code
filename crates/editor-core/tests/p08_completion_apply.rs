use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    ptr, thread,
    time::{Duration, Instant},
};

fn take(pointer: *mut c_char) -> Value {
    let json = unsafe { serde_json::from_slice(CStr::from_ptr(pointer).to_bytes()) };
    unsafe { ffi::alula_string_free(pointer) };
    json.expect("FFI output")
}

fn finish(start: Value) -> Value {
    let request = start["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("request did not start: {start}"));
    let deadline = Instant::now() + Duration::from_secs(4);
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
fn completion_defaults_and_post_accept_command_use_the_original_language_session() {
    let directory = tempfile::tempdir().unwrap();
    let root = CString::new(directory.path().to_string_lossy().as_bytes()).unwrap();
    let trace = directory.path().join("native.log");
    let launch = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "apply-list-utf8",
        ])
        .to_string(),
    )
    .unwrap();
    let source = "\u{feff}🦊\r\n// imports\r\n😀call_tail\r\n";
    let caret = source.split("_tail").next().unwrap().encode_utf16().count() as u64;
    let content = CString::new(source).unwrap();
    let uri =
        CString::new(path_to_uri(&directory.path().join("test.rs").to_string_lossy()).unwrap())
            .unwrap();
    let language = CString::new("rust").unwrap();
    let id = 82_802;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(id, content.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(id, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(id, root.as_ptr(), launch.as_ptr()) })["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(id, language.as_ptr()) })["ok"],
        true
    );
    let completion = finish(take(unsafe {
        ffi::alula_completion_start_context(id, caret, 1500, 1, ptr::null())
    }));
    let candidate = &completion["candidates"][0];
    assert_eq!(candidate["label"], "callable");
    assert_eq!(candidate["metadata"]["commitCharacters"], json!([";"]));
    assert_eq!(
        candidate["metadata"]["textEdit"]["insert"],
        json!({"start":{"line":2,"character":2},"end":{"line":2,"character":6}})
    );
    assert_eq!(
        candidate["metadata"]["textEdit"]["replace"]["end"],
        json!({"line":2,"character":11})
    );
    assert_eq!(
        candidate["metadata"]["additionalTextEdits"][0]["range"]["start"],
        json!({"line":1,"character":0})
    );

    let generation = completion["languageGeneration"].as_u64().unwrap();
    let command = CString::new(candidate["metadata"]["command"].to_string()).unwrap();
    let unadvertised = CString::new(r#"{"command":"unknown.command"}"#).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_completion_command_start(id, 2, generation, command.as_ptr()) })
            ["status"],
        "stale"
    );
    assert_eq!(
        take(unsafe {
            ffi::alula_completion_command_start(id, 1, generation + 1, command.as_ptr())
        })["status"],
        "stale"
    );
    assert_eq!(
        take(unsafe {
            ffi::alula_completion_command_start(id, 1, generation, unadvertised.as_ptr())
        })["error"]["code"],
        "CompletionCommandFailed"
    );
    finish(take(unsafe {
        ffi::alula_completion_command_start(id, 1, generation, command.as_ptr())
    }));
    let events = std::fs::read_to_string(trace).unwrap();
    let commands: Vec<_> = events
        .lines()
        .filter_map(|event| event.strip_prefix("workspace/executeCommand "))
        .map(|payload| serde_json::from_str::<Value>(payload).unwrap())
        .collect();
    assert_eq!(
        commands,
        vec![json!({"command":"alula.fixture.acceptCompletion","arguments":["receipt",7]})]
    );
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
