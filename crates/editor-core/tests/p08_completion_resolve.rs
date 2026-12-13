use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    ptr, thread,
    time::{Duration, Instant},
};

fn take(pointer: *mut c_char) -> Value {
    let value = unsafe { serde_json::from_slice(CStr::from_ptr(pointer).to_bytes()) };
    unsafe { ffi::alula_string_free(pointer) };
    value.expect("FFI JSON")
}

fn request_id(start: Value) -> u64 {
    start["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{start}"))
}

fn finish(id: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let result = take(ffi::alula_completion_poll(id));
        if result["status"] != "pending" {
            return result;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn resolve_reencodes_wire_ranges_and_returns_only_optional_details() {
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let trace = fixture.path().join("resolve.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "resolve-list",
        ])
        .to_string(),
    )
    .unwrap();
    let uri =
        CString::new(path_to_uri(&fixture.path().join("fixture.rs").to_string_lossy()).unwrap())
            .unwrap();
    let text = CString::new("\u{feff}\r\n😀ap").unwrap();
    let language = CString::new("rust").unwrap();
    let id = 82_903;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(id, text.as_ptr()) })["version"],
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
    let completion = finish(request_id(take(unsafe {
        ffi::alula_completion_start_context(id, 7, 1500, 1, ptr::null())
    })));
    assert_eq!(completion["canResolve"], true);
    let generation = completion["languageGeneration"].as_u64().unwrap();
    let item = |index: usize| {
        CString::new(completion["candidates"][index]["metadata"].to_string()).unwrap()
    };
    let resolve = |index, version, generation| {
        take(unsafe {
            ffi::alula_completion_resolve_start(id, version, generation, item(index).as_ptr())
        })
    };
    assert_eq!(resolve(1, 2, generation)["status"], "stale");
    assert_eq!(resolve(1, 1, generation + 1)["status"], "stale");
    let resolved = finish(request_id(resolve(1, 1, generation)));
    assert_eq!(resolved["status"], "completed");
    assert_eq!(resolved["detail"], "Resolved second signature");
    assert_eq!(resolved["markdown"], true);
    assert!(resolved["documentation"]
        .as_str()
        .unwrap()
        .contains("let x = apple();"));
    assert!(resolved.get("textEdit").is_none());
    assert!(resolved.get("command").is_none());
    assert_eq!(finish(request_id(resolve(2, 1, generation)))["ok"], false);

    let cancelled = request_id(resolve(0, 1, generation));
    let deadline = Instant::now() + Duration::from_secs(3);
    while !std::fs::read_to_string(&trace)
        .unwrap_or_default()
        .lines()
        .any(|line| {
            line.starts_with("completionItem/resolve {") && line.contains(r#""key":"first""#)
        })
    {
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
    take(ffi::alula_completion_cancel(cancelled));
    std::fs::write(trace.with_extension("resolve-release"), "").unwrap();
    assert_eq!(
        take(ffi::alula_completion_poll(cancelled))["status"],
        "cancelled"
    );

    let raw = std::fs::read_to_string(&trace).unwrap();
    let wire: Vec<Value> = raw
        .lines()
        .filter_map(|line| line.strip_prefix("completionItem/resolve {").map(|_| line))
        .map(|line| serde_json::from_str(&line["completionItem/resolve ".len()..]).unwrap())
        .collect();
    assert_eq!(wire.len(), 3);
    assert_eq!(wire[0]["data"]["key"], "second");
    assert_eq!(
        wire[0]["textEdit"]["range"],
        json!({"start":{"line":1,"character":4},"end":{"line":1,"character":6}})
    );
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
