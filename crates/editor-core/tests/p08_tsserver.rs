use alula_core::ffi::{self, tsserver::*};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    path::Path,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

fn reply(raw: *mut c_char) -> Value {
    assert!(!raw.is_null());
    let parsed = unsafe { serde_json::from_slice(CStr::from_ptr(raw).to_bytes()) };
    unsafe { ffi::alula_string_free(raw) };
    let result: Value = parsed.unwrap();
    assert_eq!(result["ok"], true, "{result}");
    result
}

fn encoded(value: Value) -> CString {
    CString::new(value.to_string()).unwrap()
}

struct Document(u64);

impl Drop for Document {
    fn drop(&mut self) {
        reply(ffi::alula_doc_close(self.0));
    }
}

fn attach(doc: &Document, owner: u64, root: &Path, file: &Path, language: &str) -> Value {
    let runtime = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/native/tsserver");
    let input = encoded(json!({
        "owner":owner, "root":root, "file":file, "language":language, "runtime":runtime,
    }));
    reply(unsafe { alula_tsserver_attach(doc.0, input.as_ptr()) })["status"].clone()
}

fn request(doc: &Document, version: u64, command: &str, args: Value) -> (u64, u64) {
    let input = encoded(json!({"version":version,"command":command,"arguments":args}));
    let result = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    (
        result["generation"].as_u64().unwrap(),
        result["seq"].as_u64().unwrap(),
    )
}

fn wait<T>(mut check: impl FnMut() -> Option<T>) -> T {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if let Some(value) = check() {
            return value;
        }
        assert!(Instant::now() < deadline, "tsserver operation timed out");
        thread::sleep(Duration::from_millis(20));
    }
}

fn quickinfo(doc: &Document, version: u64) -> Value {
    let (generation, seq) = request(doc, version, "quickinfo", json!({"line":2,"offset":1}));
    wait(|| {
        let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
        if result["result"]["status"] == "pending" {
            return None;
        }
        assert_eq!(result["result"]["status"], "completed", "{result}");
        let response = &result["result"]["response"];
        assert_eq!(response["request_seq"], seq, "{response}");
        assert_eq!(response["success"], true, "{response}");
        Some(response.clone())
    })
}

static EXITED: AtomicBool = AtomicBool::new(false);

extern "C" fn exited() {
    EXITED.store(true, Ordering::Release);
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn bundled_native_protocol_replays_unicode_documents_after_exit() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("工程🚀");
    std::fs::create_dir(&root).unwrap();
    let text = "\u{feff}/* 😀 */ const value = 1;\r\nvalue;\r\nexport {};\r\n";
    let owner = alula_tsserver_new_owner();
    let mut documents = Vec::new();
    for (index, (extension, language)) in [
        ("js", "javascript"),
        ("jsx", "javascriptreact"),
        ("ts", "typescript"),
        ("tsx", "typescriptreact"),
    ]
    .into_iter()
    .enumerate()
    {
        let doc = Document(426_000 + index as u64);
        let file = root.join(format!("脚本{index}😀.{extension}"));
        std::fs::write(&file, text).unwrap();
        let input = CString::new(text).unwrap();
        let opened = reply(unsafe { ffi::alula_doc_open(doc.0, input.as_ptr()) });
        let version = opened["version"].as_u64().unwrap();
        let status = attach(&doc, owner, &root, &file, language);
        assert_eq!(status["version"], "6.0.3", "{status}");
        assert_eq!(status["alive"], true, "{status}");
        let hover = quickinfo(&doc, version);
        assert!(
            hover["body"]["displayString"].to_string().contains('1'),
            "{hover}"
        );
        documents.push((doc, file, language, version, status));
    }
    let generation = documents[0].4["generation"].as_u64().unwrap();
    let pid = documents[0].4["pid"].as_u64().unwrap().to_string();
    assert!(documents
        .iter()
        .all(|entry| entry.4["generation"] == generation));

    let (doc, file, _, version, _) = &mut documents[2];
    let offset = text.split_once('1').unwrap().0.encode_utf16().count();
    let ops = encoded(json!([
        {"type":"delete","offset_utf16":offset,"len_utf16":1},
        {"type":"insert","offset_utf16":offset,"text":"\"changed😀\""},
    ]));
    *version = reply(unsafe { ffi::alula_doc_apply(doc.0, *version, ops.as_ptr()) })["version"]
        .as_u64()
        .unwrap();
    let hover = quickinfo(doc, *version);
    assert!(
        hover["body"]["displayString"]
            .to_string()
            .contains("changed😀"),
        "{hover}"
    );

    let (_, seq) = request(doc, *version, "geterr", json!({"files":[file],"delay":500}));
    assert_eq!(
        reply(alula_tsserver_cancel(doc.0, generation, *version, seq))["cancelled"],
        true,
    );
    let result = reply(alula_tsserver_poll(doc.0, generation, *version, seq));
    assert!(
        matches!(
            result["result"]["status"].as_str(),
            Some("cancelled" | "stale")
        ),
        "{result}"
    );
    let completion = wait(|| {
        let events = reply(alula_tsserver_take_events(doc.0));
        events["events"]
            .as_array()
            .unwrap()
            .iter()
            .find(|event| {
                event["event"] == "requestCompleted" && event["body"]["request_seq"] == seq
            })
            .cloned()
    });
    let trace = reply(alula_tsserver_trace(doc.0));
    assert!(trace["trace"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| { entry["type"] == "cancel" && entry["seq"] == seq }));

    let subscription = unsafe { alula_tsserver_subscribe(doc.0, Some(exited)) };
    assert!(!subscription.is_null());
    let killed = if cfg!(windows) {
        Command::new("taskkill").args(["/PID", &pid, "/F"]).output()
    } else {
        Command::new("kill").args(["-KILL", &pid]).output()
    }
    .unwrap();
    assert!(killed.status.success(), "{killed:?}");
    wait(|| EXITED.load(Ordering::Acquire).then_some(()));
    unsafe { alula_tsserver_unsubscribe(subscription) };
    assert_eq!(
        reply(alula_tsserver_status(doc.0))["status"]["alive"],
        false
    );

    for (doc, file, language, _, status) in &mut documents {
        *status = attach(doc, owner, &root, file, language);
        assert_ne!(status["generation"], generation);
        assert_eq!(status["alive"], true);
    }
    let (doc, _, _, version, next) = &documents[2];
    let hover = quickinfo(doc, *version);
    assert!(
        hover["body"]["displayString"]
            .to_string()
            .contains("changed😀"),
        "{hover}"
    );
    println!("TypeScript 6.0.3 pid {pid} -> {}; generations {generation} -> {}; cancellation seq {seq}; event {completion}", next["pid"], next["generation"]);
    let (closed, ..) = documents.pop().unwrap();
    drop(closed);
    let trace = reply(alula_tsserver_trace(documents[0].0 .0));
    assert!(trace["trace"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| entry["command"] == "close"));
}
