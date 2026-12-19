//! Manual and save-participant code actions through the native ABI.
use alula_core::ffi;
use editor_buffer::{PositionEncoding, TextBuffer};
use editor_lsp::{normalize_uri, path_to_uri};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

unsafe extern "C" {
    fn alula_code_action_start(id: u64, request: *const c_char) -> *mut c_char;
    fn alula_code_action_poll(request_id: u64, operation: u8) -> *mut c_char;
    fn alula_code_action_cancel(request_id: u64, operation: u8) -> *mut c_char;
}

fn take(ptr: *mut c_char) -> Value {
    let reply = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    let reply: Value = reply.expect("valid FFI JSON");
    assert_eq!(reply["ok"], true, "{reply}");
    reply
}

fn finish(start: Value, operation: u8) -> Value {
    let id = start["requestId"]
        .as_u64()
        .unwrap_or_else(|| panic!("{start}"));
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        let reply = take(unsafe { alula_code_action_poll(id, operation) });
        if reply["status"] != "pending" {
            return reply;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_markdown_organize_links_resolves_for_save_and_manual_invocations() {
    const KIND: &str = "source.organizeLinkDefinitions";
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let command = CString::new(
        json!([
            runtime,
            repo.join("scripts/html-language-server/markdown_server.mjs")
        ])
        .to_string(),
    )
    .unwrap();
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_str().unwrap()).unwrap();
    let doc = 57_700;
    let path = fixture.path().join("test.md");
    let uri = normalize_uri(&path_to_uri(path.to_str().unwrap()).unwrap());
    let address = CString::new(uri.as_str()).unwrap();
    let text = concat!(
        "# Scope Alpha\r\n\r\n![logo](./logo.png)\r\n\r\n[bad](#missing)\r\n\r\n",
        "## Nested\r\n\r\n[text][b]\r\n\r\n[b]: ./notes.md\r\n[a]: ./notes.md\r\n\r\n",
        "🌟 [go](./notes.md)"
    );
    let source = CString::new(text).unwrap();
    let bytes = format!("\u{feff}{text}");
    fs::write(&path, &bytes).unwrap();
    fs::write(fixture.path().join("notes.md"), "# Notes").unwrap();
    let language = CString::new("markdown").unwrap();
    take(unsafe { ffi::alula_doc_open(doc, source.as_ptr()) });
    take(unsafe { ffi::alula_doc_set_uri(doc, address.as_ptr()) });
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    let open = || take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) });
    open();
    let start = |params: Value| {
        let payload = CString::new(params.to_string()).unwrap();
        take(unsafe { alula_code_action_start(doc, payload.as_ptr()) })
    };
    let list = |kind: &str, automatic: bool| {
        finish(
            start(json!({
                "operation":"list", "start":0, "end":if automatic {text.encode_utf16().count()} else {0},
                "only":kind, "automatic":automatic
            })),
            0,
        )
    };
    let resolve = |listed: &Value| {
        let actions = listed["actions"].as_array().unwrap();
        assert_eq!(actions.len(), 1, "{listed}");
        assert_eq!(actions[0]["kind"], KIND);
        start(json!({"operation":"prepare","version":listed["version"],
            "generation":listed["languageGeneration"],"action":actions[0]["action"]}))
    };
    assert!(list("quickfix", false)["actions"]
        .as_array()
        .unwrap()
        .iter()
        .all(|item| item["kind"] != KIND));
    let manual = list("source", false);
    let resolved = finish(resolve(&manual), 1);
    assert_eq!(resolved["status"], "completed", "{resolved}");
    let save = list(KIND, true);
    let saved = finish(resolve(&save), 1);
    assert_eq!(saved["action"], resolved["action"]);
    let edit = &resolved["action"]["edit"];
    assert!(resolved["action"]["command"].is_null());
    let edits = edit["changes"][&uri]
        .as_array()
        .unwrap_or_else(|| panic!("{edit}"));
    assert_eq!(edits.len(), 2, "{edit}");
    let buffer = TextBuffer::open(text);
    let offset = |position: &Value| {
        buffer
            .offset_at_encoded_position(
                position["line"].as_u64().unwrap(),
                position["character"].as_u64().unwrap(),
                PositionEncoding::Utf16,
            )
            .unwrap()
    };
    let mut operations = vec![];
    for edit in edits.iter().rev() {
        let start = offset(&edit["range"]["start"]);
        let end = offset(&edit["range"]["end"]);
        operations.push(json!({"type":"delete","offset_utf16":start,"len_utf16":end-start}));
        operations.push(json!({"type":"insert","offset_utf16":start,"text":edit["newText"]}));
    }
    let cancelled = resolve(&manual);
    take(unsafe { alula_code_action_cancel(cancelled["requestId"].as_u64().unwrap(), 1) });
    assert_eq!(finish(cancelled, 1)["status"], "cancelled");
    let closing = resolve(&manual);
    take(ffi::alula_lsp_did_close(doc));
    open();
    assert_eq!(finish(closing, 1)["status"], "cancelled");
    assert_eq!(resolve(&manual)["status"], "stale");
    let fresh = list(KIND, true);
    let pending = resolve(&fresh);
    let ops = CString::new(json!(operations).to_string()).unwrap();
    take(unsafe { ffi::alula_doc_apply(doc, 1, ops.as_ptr()) });
    assert_eq!(finish(pending, 1)["status"], "stale");
    assert_eq!(resolve(&fresh)["status"], "stale");
    let result = take(ffi::alula_doc_read_range(doc, 0, 4096));
    let organized = result["text"].as_str().unwrap();
    assert_eq!(
        organized,
        text.replace("[b]: ./notes.md\r\n[a]: ./notes.md", "") + "\r\n\r\n[b]: ./notes.md"
    );
    let again = finish(resolve(&list(KIND, false)), 1);
    assert_eq!(again["action"]["edit"]["changes"][&uri], json!([]));
    assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
    let output = CString::new(path.to_str().unwrap()).unwrap();
    take(unsafe {
        ffi::alula_doc_save_file_with_options(
            doc,
            output.as_ptr(),
            result["version"].as_u64().unwrap(),
            c"utf-8".as_ptr(),
            1,
            c"crlf".as_ptr(),
        )
    });
    assert_eq!(
        fs::read_to_string(&path).unwrap(),
        format!("\u{feff}{organized}")
    );
    take(ffi::alula_doc_close(doc));
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}
