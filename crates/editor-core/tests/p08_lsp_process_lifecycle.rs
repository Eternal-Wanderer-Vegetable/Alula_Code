use alula_core::{ffi, lsp_start_for_workspace};
use editor_process::{ProcessKind, ProcessSupervisor};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    path::Path,
    thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let result = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    result.expect("FFI JSON result")
}

fn until(mut ready: impl FnMut() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while !ready() {
        assert!(
            Instant::now() < deadline,
            "managed process did not reach expected state"
        );
        thread::sleep(Duration::from_millis(10));
    }
}

fn root_arg(root: &Path) -> CString {
    CString::new(root.to_string_lossy().as_bytes()).unwrap()
}

fn command(root: &Path, mode: &str) -> Vec<String> {
    vec![
        env!("CARGO_BIN_EXE_workspace_lifecycle_fake_lsp").to_string(),
        root.to_string_lossy().into_owned(),
        format!("process:{mode}"),
    ]
}

fn open(id: u64) {
    let text = CString::new("fn main() {}").unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(id, text.as_ptr()) })["ok"],
        true
    );
}

fn start(id: u64, root: &Path, command: &[String]) -> Value {
    let root = root_arg(root);
    let command = CString::new(json!(command).to_string()).unwrap();
    take(unsafe { ffi::alula_lsp_start(id, root.as_ptr(), command.as_ptr()) })
}

fn status(root: &Path) -> Value {
    let root = root_arg(root);
    take(unsafe { ffi::alula_lsp_workspace_status(root.as_ptr()) })["service"].clone()
}

fn close(root: &Path) -> Value {
    let root = root_arg(root);
    take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })
}

fn pids(root: &Path) -> Vec<u32> {
    let mut pids: Vec<_> = ProcessSupervisor::global()
        .snapshot()
        .unwrap()
        .iter()
        .filter(|process| {
            process.kind == ProcessKind::LanguageServer
                && process.workspace.as_deref() == root.to_str()
        })
        .map(|process| process.pid)
        .collect();
    pids.sort_unstable();
    pids
}

#[test]
fn isolates_workspace_processes_and_cancels_a_starting_root() {
    let held = tempfile::tempdir().unwrap();
    let ready = tempfile::tempdir().unwrap();
    let document = 82_501;
    let second_view = 82_502;
    let held_document = 82_503;
    open(document);
    open(second_view);
    open(held_document);

    assert_eq!(status(ready.path())["state"], "idle");
    let root = root_arg(ready.path());
    assert_eq!(
        take(unsafe { ffi::alula_lsp_attach_running(document, root.as_ptr()) })["attached"],
        false
    );
    assert!(pids(ready.path()).is_empty());

    let held_root = held.path().to_path_buf();
    let launching = thread::spawn(move || {
        start(
            held_document,
            &held_root,
            &command(&held_root, "hang-start"),
        )
    });
    until(|| held.path().join("pids").exists());
    assert_eq!(status(held.path())["state"], "starting");
    until(|| pids(held.path()).len() == 2);

    let started = Instant::now();
    let ready_command = command(ready.path(), "normal");
    assert_eq!(
        start(document, ready.path(), &ready_command)["attached"],
        true
    );
    assert!(started.elapsed() < Duration::from_secs(4));
    assert_eq!(status(ready.path())["state"], "ready");
    until(|| pids(ready.path()).len() == 2);
    let ready_pids = pids(ready.path());
    let held_pids = pids(held.path());
    assert!(ready_pids.iter().all(|pid| !held_pids.contains(pid)));
    assert_eq!(
        take(unsafe { ffi::alula_lsp_attach_running(second_view, root.as_ptr()) })["attached"],
        true
    );
    assert_eq!(pids(ready.path()), ready_pids);

    assert_eq!(close(held.path())["stopped"], true);
    assert_eq!(launching.join().unwrap()["error"]["code"], "SpawnFailed");
    assert_eq!(status(held.path())["state"], "idle");
    assert!(pids(held.path()).is_empty());
    assert_eq!(status(ready.path())["state"], "ready");

    for id in [document, second_view, held_document] {
        assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
    }
    assert_eq!(close(ready.path())["stopped"], true);
    assert!(pids(ready.path()).is_empty());
}

#[test]
fn reports_failures_drains_output_and_reaps_refusing_or_crashed_services() {
    let directory = tempfile::tempdir().unwrap();
    let root = directory.path();
    let failure_root = tempfile::tempdir().unwrap();
    let oversized_root = tempfile::tempdir().unwrap();
    let refused_root = tempfile::tempdir().unwrap();
    let document = 82_504;
    open(document);

    let nonexistent = failure_root
        .path()
        .join("missing-language-tool")
        .to_string_lossy()
        .into_owned();
    let failed = start(document, failure_root.path(), &[nonexistent]);
    assert_eq!(failed["error"]["code"], "SpawnFailed");
    assert!(failed["error"]["detail"]["retryAfterMs"].as_u64().unwrap() > 0);
    assert_eq!(status(failure_root.path())["state"], "backoff");
    assert!(pids(failure_root.path()).is_empty());
    assert_eq!(close(failure_root.path())["stopped"], true);

    let oversized = start(
        document,
        oversized_root.path(),
        &command(oversized_root.path(), "oversized"),
    );
    assert_eq!(oversized["error"]["code"], "SpawnFailed");
    assert!(pids(oversized_root.path()).is_empty());
    assert_eq!(close(oversized_root.path())["stopped"], true);

    let regular = command(root, "normal");
    assert_eq!(start(document, root, &regular)["attached"], true);
    let first_pids = pids(root);
    assert_eq!(first_pids.len(), 2);
    let server = lsp_start_for_workspace(&root.to_string_lossy(), &regular).unwrap();
    let burst = server.request("test/flood", Value::Null, 4000).unwrap();
    assert_eq!(burst, 768);
    let crash = server.request_async("test/crash", Value::Null).unwrap();
    until(|| status(root)["state"] == "disconnected");
    drop(crash);
    assert_eq!(start(document, root, &regular)["attached"], true);
    assert!(pids(root).iter().all(|pid| !first_pids.contains(pid)));
    let replacement = lsp_start_for_workspace(&root.to_string_lossy(), &regular).unwrap();
    let crash = replacement
        .request_async("test/crash", Value::Null)
        .unwrap();
    until(|| status(root)["state"] == "disconnected");
    drop(crash);
    let repeated = start(document, root, &regular);
    assert_eq!(repeated["error"]["code"], "SpawnFailed");
    assert!(
        repeated["error"]["detail"]["retryAfterMs"]
            .as_u64()
            .unwrap()
            >= 500
    );
    assert_eq!(status(root)["state"], "backoff");
    until(|| status(root)["state"] == "idle");
    assert_eq!(start(document, root, &regular)["attached"], true);
    assert_eq!(close(root)["stopped"], true);

    let refuse = command(refused_root.path(), "refuse-exit");
    assert_eq!(
        start(document, refused_root.path(), &refuse)["attached"],
        true
    );
    let started = Instant::now();
    assert_eq!(
        close(refused_root.path())["error"]["code"],
        "ShutdownFailed"
    );
    assert!(started.elapsed() < Duration::from_secs(4));
    assert_eq!(status(refused_root.path())["state"], "idle");
    assert!(pids(refused_root.path()).is_empty());
    assert_eq!(take(ffi::alula_doc_close(document))["removed"], true);
    println!("768 stdout frames drained; crash backoff and forced refusal cleanup verified");
}
