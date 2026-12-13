use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs, thread,
    time::{Duration, Instant},
};

fn take(ptr: *mut c_char) -> Value {
    let value = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    value.expect("FFI JSON")
}

fn wait_for_reply(request: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let reply = take(ffi::alula_signature_help_poll(request));
        if reply["status"] != "pending" {
            return reply;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn signature_help_retains_utf16_labels_and_sends_selected_overload() {
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let path = fixture.path().join("fixture.rs");
    let uri = CString::new(path_to_uri(&path.to_string_lossy()).unwrap()).unwrap();
    let trace = fixture.path().join("signature.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "signature-list",
        ])
        .to_string(),
    )
    .unwrap();
    let text = CString::new("\u{feff}// header\r\n😀outer(,inner())").unwrap();
    let language = CString::new("rust").unwrap();
    let document = 82_905;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(document, text.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(document, uri.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(document, root.as_ptr(), command.as_ptr()) })
            ["attached"],
        true,
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(document, language.as_ptr()) })["ok"],
        true,
    );
    let provider = take(ffi::alula_signature_help_provider(document));
    assert_eq!(provider["triggers"], json!(["("]));
    assert_eq!(provider["retriggers"], json!([",", ")"]));
    let start = |offset, context: Value| {
        let context = CString::new(context.to_string()).unwrap();
        let response = take(unsafe {
            ffi::alula_signature_help_start(document, offset, 1500, context.as_ptr())
        });
        response["requestId"]
            .as_u64()
            .unwrap_or_else(|| panic!("{response}"))
    };
    let prefix = "\u{feff}// header\r\n😀outer(";
    let caret = prefix.encode_utf16().count() as u64;
    let trigger =
        |ch, retrigger| json!({"triggerKind": 2, "triggerCharacter": ch, "isRetrigger": retrigger});
    let first = wait_for_reply(start(caret, trigger("(", false)));
    assert_eq!(first["version"], 1);
    assert_eq!(
        first["signatureHelp"]["signatures"][0]["parameters"][0]["label"],
        json!([6, 13])
    );
    let mut previous = first["signatureHelp"].clone();
    previous["activeSignature"] = json!(1);
    let selected = wait_for_reply(start(
        caret + 1,
        json!({
            "triggerKind": 2, "triggerCharacter": ",", "isRetrigger": true,
            "activeSignatureHelp": previous,
        }),
    ));
    assert_eq!(selected["signatureHelp"]["activeSignature"], 1);
    assert_eq!(
        selected["signatureHelp"]["signatures"][1]["activeParameter"],
        1
    );
    let closing = start(caret + 7, trigger("(", true));
    let deadline = Instant::now() + Duration::from_secs(3);
    while !fs::read_to_string(&trace)
        .unwrap_or_default()
        .lines()
        .any(|line| {
            line.starts_with("textDocument/signatureHelp ") && line.contains(r#""character":17"#)
        })
    {
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
    assert_eq!(take(ffi::alula_doc_close(document))["removed"], true);
    assert_eq!(wait_for_reply(closing)["status"], "cancelled");
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true,
    );
}
