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

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_markdown_workspace_symbols_across_roots() {
    use editor_lsp::{normalize_uri, path_to_uri};
    use std::path::Path;

    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let fixture = tempfile::tempdir().unwrap();
    let left = fixture.path().join("primary");
    let right = fixture.path().join("other root");
    fs::create_dir_all(&left).unwrap();
    fs::create_dir_all(&right).unwrap();
    let root = CString::new(left.to_str().unwrap()).unwrap();
    let path = left.join("test.md");
    let other = right.join("notes.md");
    fs::write(&path, "# Scope Disk\r\n").unwrap();
    fs::write(&other, "\u{feff}🌟\r\n\r\n# Scope Notes\r\n").unwrap();
    fs::write(fixture.path().join("outside.md"), "# Scope Outside").unwrap();
    let uri = |path: &Path| normalize_uri(&path_to_uri(path.to_str().unwrap()).unwrap());
    let doc = 57_900;
    let source = CString::new("# Scope Alpha").unwrap();
    let address = CString::new(uri(&path)).unwrap();
    let lang = CString::new("markdown").unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, source.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(doc, address.as_ptr()) })["known"],
        true
    );
    let attach = |folders: Value| {
        let command = CString::new(
            json!([
                runtime,
                repo.join("scripts/html-language-server/markdown_server.mjs"),
                folders.to_string()
            ])
            .to_string(),
        )
        .unwrap();
        assert_eq!(
            take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
            true
        );
        assert_eq!(
            take(unsafe { ffi::alula_lsp_did_open(doc, lang.as_ptr()) })["ok"],
            true
        );
    };
    let search = |query: &str| {
        let query = CString::new(query).unwrap();
        take(unsafe { ffi::alula_workspace_symbols_start(doc, query.as_ptr(), 5000) })
    };
    let stop = || {
        assert_eq!(
            take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
            true
        )
    };
    attach(json!([right]));
    let reply = complete(search("Scope"));
    let hits = reply["symbols"].as_array().unwrap();
    assert_eq!(hits.len(), 2, "{reply}");
    assert!(
        hits.iter()
            .any(|item| item["name"] == "# Scope Alpha" && item["uri"] == uri(&path)),
        "{reply} {}",
        uri(&path)
    );
    assert!(
        hits.iter().any(|item| item["name"] == "# Scope Notes"
            && item["uri"] == uri(&other)
            && item["line"] == 2),
        "{reply}"
    );
    let stale = search("Scope")["requestId"].as_u64().unwrap();
    let edit =
        CString::new(json!([{"type":"insert","offset_utf16":8,"text":"🌟 "}]).to_string()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
        2
    );
    assert_eq!(
        take(ffi::alula_workspace_symbols_poll(stale))["status"],
        "stale"
    );
    let updated = complete(search("Alpha"));
    assert_eq!(
        updated["symbols"][0]["name"], "# Scope 🌟 Alpha",
        "{updated}"
    );
    assert_eq!(updated["symbols"][0]["endCharacter"], 16);
    fs::write(right.join("many.md"), "# Limit\r\n".repeat(2001)).unwrap();
    assert_eq!(
        complete(search("Limit"))["symbols"]
            .as_array()
            .unwrap()
            .len(),
        2000
    );
    let pending = search("Scope")["requestId"].as_u64().unwrap();
    stop();
    assert_eq!(
        take(ffi::alula_workspace_symbols_poll(pending))["status"],
        "cancelled"
    );
    attach(json!([]));
    let reduced = complete(search("Scope"));
    assert_eq!(reduced["symbols"].as_array().unwrap().len(), 1);
    assert_eq!(reduced["symbols"][0]["name"], "# Scope 🌟 Alpha");
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
    stop();
    assert_eq!(fs::read_to_string(path).unwrap(), "# Scope Disk\r\n");
}
