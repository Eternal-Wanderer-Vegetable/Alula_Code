use alula_core::{ffi, lsp_start_for_workspace};
use editor_lsp::{path_to_uri, LspServer, MAX_PENDING_REQUESTS, REQUEST_BACKPRESSURE};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    path::Path,
    sync::Arc,
    thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let result = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    result.expect("FFI JSON")
}

fn until(mut condition: impl FnMut() -> bool) {
    let end = Instant::now() + Duration::from_secs(5);
    while !condition() {
        assert!(
            Instant::now() < end,
            "fixture did not reach its expected state"
        );
        thread::sleep(Duration::from_millis(10));
    }
}

fn attach(id: u64, path: &Path) -> (CString, Arc<LspServer>) {
    let root = path.to_string_lossy();
    let command = [
        env!("CARGO_BIN_EXE_workspace_lifecycle_fake_lsp").to_string(),
        root.to_string(),
        "requests".to_string(),
    ];
    let root_arg = CString::new(root.as_bytes()).unwrap();
    let command_arg = CString::new(json!(command).to_string()).unwrap();
    let reply = take(unsafe { ffi::alula_lsp_start(id, root_arg.as_ptr(), command_arg.as_ptr()) });
    assert_eq!(reply["attached"], true, "{reply}");
    let language = CString::new("rust").unwrap();
    let reply = take(unsafe { ffi::alula_lsp_did_open(id, language.as_ptr()) });
    assert_eq!(reply["ok"], true, "{reply}");
    (root_arg, lsp_start_for_workspace(&root, &command).unwrap())
}

fn state(server: &LspServer) -> Value {
    server.request("test/state", Value::Null, 2000).unwrap()
}

fn definition(id: u64, offset: u64) -> u64 {
    let reply = take(ffi::alula_definition_start(id, offset, 5000));
    reply["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{reply}"))
}

fn definition_result(request: u64) -> Value {
    let mut reply = Value::Null;
    until(|| {
        reply = take(ffi::alula_definition_poll(request));
        reply["status"] != "pending"
    });
    reply
}

fn open(id: u64, path: &Path) {
    let content = CString::new("rust").unwrap();
    let uri = CString::new(path_to_uri(&path.to_string_lossy()).unwrap()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(id, content.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(id, uri.as_ptr()) })["known"],
        true
    );
}

fn shutdown(root: &CString) {
    let reply = take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) });
    assert_eq!(reply["stopped"], true, "{reply}");
}

#[test]
fn late_results_are_isolated_after_supersession_generation_change_and_final_close() {
    let first = tempfile::tempdir().unwrap();
    let second = tempfile::tempdir().unwrap();
    let id = 82_401;
    let file = first.path().join("document.rs");
    open(id, &file);
    let (first_root, first_server) = attach(id, first.path());

    let older = definition(id, 0);
    assert_eq!(state(&first_server)["late"], 1);
    let newer = definition_result(definition(id, 1));
    assert_eq!(newer["status"], "completed");
    assert_eq!(newer["definition"]["character"], 1);
    assert_eq!(
        first_server
            .request("test/release", Value::Null, 2000)
            .unwrap(),
        1
    );
    assert_eq!(definition_result(older)["status"], "cancelled");

    let old_workspace = definition(id, 0);
    assert_eq!(state(&first_server)["late"], 1);
    let (second_root, second_server) = attach(id, second.path());
    let newer = definition_result(definition(id, 1));
    assert_eq!(newer["definition"]["character"], 1);
    assert_eq!(
        first_server
            .request("test/release", Value::Null, 2000)
            .unwrap(),
        1
    );
    // The newer start cancels other definition requests on this same document.
    assert_eq!(definition_result(old_workspace)["status"], "cancelled");

    let old_generation = definition(id, 0);
    assert_eq!(state(&second_server)["late"], 1);
    attach(id, first.path());
    assert_eq!(
        second_server
            .request("test/release", Value::Null, 2000)
            .unwrap(),
        1
    );
    let stale = definition_result(old_generation);
    assert_eq!(stale["status"], "stale");
    assert!(stale.get("definition").is_none());

    let old_document = definition(id, 0);
    assert_eq!(state(&first_server)["late"], 1);
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    open(id, &file);
    attach(id, second.path());
    assert_eq!(
        first_server
            .request("test/release", Value::Null, 2000)
            .unwrap(),
        1
    );
    let cancelled = definition_result(old_document);
    assert_eq!(cancelled["status"], "cancelled");
    assert!(cancelled.get("definition").is_none());
    assert_eq!(take(ffi::alula_doc_resync(id))["content"], "rust");
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    shutdown(&second_root);
    shutdown(&first_root);
}

#[test]
fn ignores_cancel_responses_and_releases_capacity_while_pipe_cannot_block_edits_or_save() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("document.rs");
    let disk = CString::new(path.to_string_lossy().as_bytes()).unwrap();
    let id = 82_402;
    open(id, &path);
    let (root, server) = attach(id, directory.path());

    let mut burst: Vec<_> = (0..MAX_PENDING_REQUESTS)
        .map(|_| server.request_async("test/stall", Value::Null).unwrap())
        .collect();
    for request in burst.iter().take(4) {
        request.set_deadline(Instant::now() + Duration::from_millis(750));
    }
    let peak = server.pending_request_count();
    assert_eq!(peak, MAX_PENDING_REQUESTS);
    assert_eq!(
        server
            .request_async("test/stall", Value::Null)
            .err()
            .as_deref(),
        Some(REQUEST_BACKPRESSURE),
    );
    // Do not poll the timed out handles or issue extra requests to reap them.
    until(|| server.pending_request_count() == MAX_PENDING_REQUESTS - 4);
    let before_replacement = state(&server);
    assert_eq!(before_replacement["stalled"], MAX_PENDING_REQUESTS);
    assert_eq!(before_replacement["cancellations"], 4);
    for request in burst.iter_mut().skip(4) {
        request.cancel().unwrap();
    }
    assert_eq!(server.pending_request_count(), 0);
    let drained = state(&server);
    assert_eq!(drained["cancellations"], MAX_PENDING_REQUESTS);

    // Stop reading, then send a full-sync payload larger than the OS pipe.
    server.request("test/pause", Value::Null, 2000).unwrap();
    let insertion = "x".repeat(512 * 1024);
    let ops =
        CString::new(json!([{"type":"insert","offset_utf16":0,"text":insertion}]).to_string())
            .unwrap();
    let started = Instant::now();
    let edit = take(unsafe { ffi::alula_doc_apply(id, 1, ops.as_ptr()) });
    assert_eq!(edit["version"], 2, "{edit}");
    let save = take(unsafe { ffi::alula_doc_save_file(id, disk.as_ptr(), 2) });
    assert_eq!(save["ok"], true, "{save}");
    let save_notification = take(ffi::alula_lsp_did_save(id));
    assert_eq!(save_notification["ok"], true, "{save_notification}");
    let local_elapsed = started.elapsed();
    assert!(
        local_elapsed < Duration::from_secs(2),
        "local edit/save took {local_elapsed:?}"
    );
    assert_eq!(
        std::fs::read_to_string(&path).unwrap(),
        format!("{insertion}rust")
    );

    let queued = server.request_async("test/stall", Value::Null).unwrap();
    queued.set_deadline(Instant::now() + Duration::from_millis(80));
    until(|| server.pending_request_count() == 0);
    std::fs::write(directory.path().join("resume"), []).unwrap();
    let resumed = state(&server);
    assert_eq!(resumed["textBytes"], insertion.len() + 4);
    assert_eq!(resumed["saves"], 1);
    assert_eq!(resumed["stalled"], MAX_PENDING_REQUESTS);
    assert_eq!(resumed["cancellations"], MAX_PENDING_REQUESTS);
    println!(
        "wire pending peak={peak}; after deadline={}; after cancellation=0; paused-pipe edit+save={local_elapsed:?}",
        MAX_PENDING_REQUESTS - 4,
    );
    assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    shutdown(&root);
}
