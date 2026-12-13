use alula_core::ffi;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs, thread,
    time::{Duration, Instant},
};

fn take(pointer: *mut c_char) -> Value {
    let json = unsafe { serde_json::from_slice(CStr::from_ptr(pointer).to_bytes()) };
    unsafe { ffi::alula_string_free(pointer) };
    json.expect("FFI JSON")
}

fn complete(start: Value) -> Value {
    let id = start["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{start}"));
    let end = Instant::now() + Duration::from_secs(5);
    loop {
        let reply = take(ffi::alula_workspace_symbols_poll(id));
        if reply["status"] != "pending" {
            assert_eq!(reply["status"], "completed", "{reply}");
            return reply;
        }
        assert!(Instant::now() < end);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn workspace_symbol_resolve_uses_original_provider_and_rejects_old_generation() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("right");
    fs::create_dir(&root).unwrap();
    fs::write(root.join("lib.rs"), "/*😀*/ pub struct Shared {}\n").unwrap();
    let trace = root.join("trace.log");
    let scope = CString::new(root.to_string_lossy().as_bytes()).unwrap();
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "symbol-navigation"
        ])
        .to_string(),
    )
    .unwrap();
    let doc = 83_147;
    let text = CString::new("").unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, text.as_ptr()) })["ok"],
        true
    );
    let start_server =
        || take(unsafe { ffi::alula_lsp_start(doc, scope.as_ptr(), command.as_ptr()) });
    assert_eq!(start_server()["attached"], true);
    let query = CString::new("Shared").unwrap();
    let reply = complete(take(unsafe {
        ffi::alula_workspace_symbols_start(doc, query.as_ptr(), 5000)
    }));
    let candidate = &reply["symbols"][0];
    assert_eq!(candidate["containerName"], "RightContainer");
    assert!(candidate.get("line").is_none());
    let item = CString::new(candidate["resolveItem"].as_str().unwrap()).unwrap();
    let generation = candidate["providerGeneration"].as_u64().unwrap();
    let resolve = |generation| {
        take(unsafe {
            ffi::alula_workspace_symbol_resolve_start(doc, generation, item.as_ptr(), 5000)
        })
    };
    let log = || fs::read_to_string(&trace).unwrap_or_default();
    assert!(log().contains("symbol.resolveSupport"));
    assert!(!log().contains("workspaceSymbol/resolve"));
    let reply = complete(resolve(generation));
    assert_eq!(reply["symbols"][0]["character"], 18);
    assert_eq!(reply["symbols"][0]["endCharacter"], 24);
    assert!(log().contains("workspaceSymbol/resolve \"RightContainer\" \"Shared\" true"));

    let pending = CString::new("Pending").unwrap();
    let reply = complete(take(unsafe {
        ffi::alula_workspace_symbols_start(doc, pending.as_ptr(), 5000)
    }));
    let pending_item = CString::new(reply["symbols"][0]["resolveItem"].as_str().unwrap()).unwrap();
    let pending = take(unsafe {
        ffi::alula_workspace_symbol_resolve_start(doc, generation, pending_item.as_ptr(), 5000)
    });
    let request = pending["requestId"].as_u64().unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while !log().contains("workspaceSymbol/resolve \"RightContainer\" \"Pending\" true") {
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
    assert_eq!(
        take(ffi::alula_workspace_symbols_cancel(request))["ok"],
        true
    );
    fs::write(trace.with_extension("symbol-release"), "").unwrap();
    assert_eq!(
        take(ffi::alula_workspace_symbols_poll(request))["status"],
        "cancelled"
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(scope.as_ptr()) })["ok"],
        true
    );
    assert_eq!(start_server()["attached"], true);
    assert_eq!(resolve(generation)["status"], "stale");
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(scope.as_ptr()) })["ok"],
        true
    );
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
}
