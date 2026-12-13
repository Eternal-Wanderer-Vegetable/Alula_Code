//! Protocol mirror and the UTF-16 FFI contract across negotiated wire encodings.

use alula_core::{ffi, lsp_start_for_workspace};
use editor_lsp::{normalize_uri, path_to_uri, LspServer};
use serde_json::{json, Value};
use std::{
    ffi::{CStr, CString},
    thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut std::ffi::c_char) -> Value {
    let result = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    result.expect("FFI JSON result")
}

fn until<T>(mut read: impl FnMut() -> Option<T>) -> T {
    let deadline = Instant::now() + Duration::from_secs(4);
    loop {
        if let Some(value) = read() {
            return value;
        }
        assert!(
            Instant::now() < deadline,
            "fixture did not reach expected state"
        );
        thread::sleep(Duration::from_millis(15));
    }
}

fn apply(id: u64, version: u64, ops: Value) -> Value {
    let ops = CString::new(ops.to_string()).unwrap();
    take(unsafe { ffi::alula_doc_apply(id, version, ops.as_ptr()) })
}

fn set_uri(id: u64, uri: &str) {
    let uri = CString::new(uri).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(id, uri.as_ptr()) })["known"],
        true
    );
}

fn open_lsp(id: u64, language: &str) {
    let language = CString::new(language).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(id, language.as_ptr()) })["ok"],
        true
    );
}

fn mirror(server: &LspServer, uri: &str) -> Value {
    server
        .request("test/mirror", json!({"uri": uri}), 2500)
        .expect("mirror response")
}

fn assert_mirrors_editor(server: &LspServer, id: u64, uri: &str, text: &str, version: u64) {
    let rust = take(ffi::alula_doc_resync(id));
    assert_eq!(rust["content"], text);
    assert_eq!(rust["version"], version);
    assert_eq!(
        mirror(server, uri),
        json!({"version": version, "text": text})
    );
}

#[test]
fn ffi_uses_utf16_and_service_mirrors_full_or_incremental_changes() {
    for (index, (encoding, sync)) in [("utf-8", 2), ("utf-16", 2), ("utf-32", 2), ("utf-8", 1)]
        .into_iter()
        .enumerate()
    {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path().to_string_lossy();
        let trace = directory.path().join("trace.ndjson");
        std::fs::write(
            directory.path().join("other file.rs"),
            "\u{feff}👩‍💻e\u{301} MARK\r\n",
        )
        .unwrap();
        let command = vec![
            env!("CARGO_BIN_EXE_workspace_lifecycle_fake_lsp").to_string(),
            trace.to_string_lossy().into_owned(),
            encoding.to_string(),
            sync.to_string(),
        ];
        let workspace = CString::new(root.as_ref()).unwrap();
        let command_json = CString::new(json!(command).to_string()).unwrap();
        let id = 81_900 + index as u64;
        let uri = normalize_uri(
            &path_to_uri(&directory.path().join("fixture.rs").to_string_lossy()).unwrap(),
        );
        const BEFORE: &str = "\u{feff}👩\u{200d}💻e\u{301} MARK\r\nlast";
        let content = CString::new(BEFORE).unwrap();
        assert_eq!(
            take(unsafe { ffi::alula_doc_open(id, content.as_ptr()) })["version"],
            1
        );
        assert_eq!(
            take(unsafe { ffi::alula_lsp_start(id, workspace.as_ptr(), command_json.as_ptr()) })
                ["attached"],
            true
        );
        let mut server = lsp_start_for_workspace(&root, &command).unwrap();
        set_uri(id, &uri);
        open_lsp(id, "rust");
        assert_mirrors_editor(&server, id, &uri, BEFORE, 1);

        assert_eq!(take(ffi::alula_doc_retain_view(id))["version"], 1);
        assert_eq!(take(ffi::alula_doc_close(id))["removed"], false);
        assert_mirrors_editor(&server, id, &uri, BEFORE, 1);

        let edit = apply(
            id,
            1,
            json!([
                {"type":"delete", "offset_utf16":1, "len_utf16":5},
                {"type":"insert", "offset_utf16":1, "text":"文🦉"},
            ]),
        );
        assert_eq!(edit["version"], 3, "{edit}");
        let edited = "\u{feff}文🦉e\u{301} MARK\r\nlast";
        assert_mirrors_editor(&server, id, &uri, edited, 3);
        let position = edited.split_once("MARK").unwrap().0.encode_utf16().count() as u64;
        let started = take(ffi::alula_definition_start(id, position, 2500));
        let request = started["requestId"].as_u64().expect("definition request");
        let result = until(|| {
            let polled = take(ffi::alula_definition_poll(request));
            (polled["status"] != "pending").then_some(polled)
        });
        assert_eq!(result["definition"]["character"], position, "{result}");
        assert_eq!(result["definitions"][0]["endCharacter"], position + 4);
        let target = &result["definitions"][1];
        let target_prefix = "👩‍💻e\u{301} ".encode_utf16().count();
        assert_eq!(target["character"], target_prefix);
        assert_eq!(target["endCharacter"], target_prefix + 4);

        let request = take(ffi::alula_semantic_tokens_start(id, 2500))["requestId"]
            .as_u64()
            .expect("semantic token request");
        let tokens = until(|| {
            let response = take(ffi::alula_semantic_tokens_poll(request));
            (response["status"] != "pending").then_some(response)
        });
        assert_eq!(tokens["tokens"][0]["start_utf16"], position, "{tokens}");
        assert_eq!(tokens["tokens"][0]["end_utf16"], position + 4);

        until(|| {
            let snapshot = take(ffi::alula_diagnostics(id));
            let item = &snapshot["items"][0];
            (item["character"] == position && item["endCharacter"] == position + 4).then_some(())
        });
        assert_eq!(take(ffi::alula_lsp_did_save(id))["ok"], true);

        let invalid = apply(
            id,
            3,
            json!([
                {"type":"insert", "offset_utf16":0, "text":"should not commit"},
                {"type":"delete", "offset_utf16":9999, "len_utf16":1},
            ]),
        );
        assert_eq!(invalid["ok"], false);
        assert_mirrors_editor(&server, id, &uri, edited, 3);

        // Splitting a CRLF is a legal FFI operation, but has no ranged
        // equivalent inside the delimiter on the wire.
        let cr = edited.split_once('\r').unwrap().0.encode_utf16().count();
        assert_eq!(
            apply(
                id,
                3,
                json!([
                    {"type":"delete", "offset_utf16":cr, "len_utf16":1},
                ])
            )["version"],
            4
        );
        let changed = edited.replace("\r\n", "\n");
        assert_mirrors_editor(&server, id, &uri, &changed, 4);

        open_lsp(id, "javascript");
        assert_mirrors_editor(&server, id, &uri, &changed, 4);
        let renamed = normalize_uri(
            &path_to_uri(&directory.path().join("renamed.js").to_string_lossy()).unwrap(),
        );
        set_uri(id, &renamed);
        assert_eq!(mirror(&server, &uri), Value::Null);
        open_lsp(id, "javascript");
        assert_mirrors_editor(&server, id, &renamed, &changed, 4);

        if encoding == "utf-8" && sync == 2 {
            server.request("test/disconnect", json!({}), 2500).unwrap();
            until(|| (!server.is_alive()).then_some(()));
            assert_eq!(
                apply(
                    id,
                    4,
                    json!([
                        {"type":"insert", "offset_utf16":0, "text":"+"},
                    ])
                )["version"],
                5
            );
            assert_eq!(
                take(unsafe {
                    ffi::alula_lsp_start(id, workspace.as_ptr(), command_json.as_ptr())
                })["attached"],
                true
            );
            server = lsp_start_for_workspace(&root, &command).unwrap();
            open_lsp(id, "javascript");
            assert_mirrors_editor(&server, id, &renamed, &format!("+{changed}"), 5);
        }

        assert_eq!(take(ffi::alula_doc_close(id))["removed"], true);
        assert_eq!(mirror(&server, &renamed), Value::Null);
        assert_eq!(
            take(unsafe { ffi::alula_lsp_shutdown_workspace(workspace.as_ptr()) })["stopped"],
            true
        );
        let trace = std::fs::read_to_string(&trace).unwrap();
        let changes = trace
            .lines()
            .map(|line| serde_json::from_str::<Value>(line).unwrap())
            .filter(|message| message["method"] == "textDocument/didChange")
            .collect::<Vec<_>>();
        assert_eq!(changes.len(), 2);
        let delta = changes[0]["params"]["contentChanges"].as_array().unwrap();
        if sync == 2 {
            assert_eq!(delta.len(), 2);
            assert_eq!(
                delta[0]["range"]["start"]["character"],
                if encoding == "utf-8" { 3 } else { 1 }
            );
            assert_eq!(delta[1]["range"]["start"], delta[0]["range"]["start"]);
            assert_eq!(
                changes[1]["params"]["contentChanges"][0]["range"]["start"]["character"],
                0
            );
        } else {
            assert_eq!(delta.len(), 1);
            assert!(delta[0].get("range").is_none());
            assert_eq!(delta[0]["text"], edited);
        }
    }
}
