use alula_core::ffi;
use editor_lsp::path_to_uri;
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs, thread,
    time::{Duration, Instant},
};

fn take(pointer: *mut c_char) -> Value {
    let value = unsafe { serde_json::from_slice(CStr::from_ptr(pointer).to_bytes()) };
    unsafe { ffi::alula_string_free(pointer) };
    value.expect("FFI JSON")
}

fn finish(id: u64) -> Value {
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let result = take(ffi::alula_hover_poll(id));
        if result["status"] != "pending" {
            return result;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn hover_round_trips_utf8_ranges_and_cancels_closed_documents() {
    let fixture = tempfile::tempdir().unwrap();
    let path = fixture.path().join("fixture.rs");
    let root = CString::new(fixture.path().to_string_lossy().as_bytes()).unwrap();
    let uri = CString::new(path_to_uri(&path.to_string_lossy()).unwrap()).unwrap();
    let trace = fixture.path().join("hover.log");
    let command = CString::new(
        json!([
            env!("CARGO_BIN_EXE_async_completion_fake_lsp"),
            trace.to_string_lossy(),
            "0",
            "hover-list",
        ])
        .to_string(),
    )
    .unwrap();
    let text = CString::new("😀alpha beta\r\n\u{feff}second line").unwrap();
    let language = CString::new("rust").unwrap();
    let document = 82_904;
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
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(document, language.as_ptr()) })["ok"],
        true
    );

    let start = |offset| {
        let result = take(ffi::alula_hover_start(document, offset, 1500));
        result["requestId"]
            .as_u64()
            .unwrap_or_else(|| panic!("{result}"))
    };
    let beta = finish(start(9));
    assert_eq!(beta["version"], 1);
    assert_eq!(beta["hover"]["contents"][0]["format"], "plaintext");
    assert_eq!(beta["hover"]["contents"][0]["text"], "Beta documentation");
    assert_eq!(
        beta["hover"]["range"],
        json!({"startUtf16":8,"endUtf16":12})
    );
    assert!(finish(start(16))["hover"].is_null());

    let first_alpha = start(4);
    let deadline = Instant::now() + Duration::from_secs(3);
    while !fs::read_to_string(&trace)
        .unwrap_or_default()
        .lines()
        .any(|line| line.starts_with("textDocument/hover ") && line.contains(r#""character":6"#))
    {
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
    take(ffi::alula_hover_cancel(first_alpha));
    assert_eq!(finish(first_alpha)["status"], "cancelled");
    fs::write(trace.with_extension("hover-release"), "").unwrap();
    let alpha = finish(start(4));
    assert_eq!(
        alpha["hover"]["range"],
        json!({"startUtf16":2,"endUtf16":7})
    );
    assert_eq!(alpha["hover"]["contents"][0]["format"], "markdown");
    assert_eq!(alpha["hover"]["contents"][1]["language"], "rust");

    fs::remove_file(trace.with_extension("hover-release")).unwrap();
    let closing = start(4);
    assert_eq!(take(ffi::alula_doc_close(document))["removed"], true);
    assert_eq!(finish(closing)["status"], "cancelled");
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_markdown_media_hover_is_metadata_only() {
    use std::{net::TcpListener, path::Path};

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
    let path = fixture.path().join("test.md");
    let address = CString::new(path_to_uri(path.to_str().unwrap()).unwrap()).unwrap();
    let language = CString::new("markdown").unwrap();
    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    listener.set_nonblocking(true).unwrap();
    let remote = format!("http://{}/demo.png", listener.local_addr().unwrap());
    let text=format!(
        "🌟 ![alt](./missing%20image.png \"caption\")\r\n[play](./video.mp4 \"title\")\r\n[text](./notes.md)\r\n[remote]({remote})"
    );
    let bytes = format!("\u{feff}{text}");
    fs::write(&path, &bytes).unwrap();
    let source = CString::new(text.as_str()).unwrap();
    let doc = 57_800;
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, source.as_ptr()) })["version"],
        1
    );
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(doc, address.as_ptr()) })["known"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_start(doc, root.as_ptr(), command.as_ptr()) })["attached"],
        true
    );
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) })["ok"],
        true
    );
    let offset = |token: &str| text[..text.find(token).unwrap()].encode_utf16().count();
    let start = |token: &str| {
        let reply = take(ffi::alula_hover_start(doc, offset(token) as u64 + 1, 2500));
        reply["requestId"]
            .as_u64()
            .unwrap_or_else(|| panic!("{reply}"))
    };
    for token in ["alt", "caption", "title", "./notes.md"] {
        let result = finish(start(token));
        assert_eq!(result["status"], "completed", "{result}");
        assert!(result["hover"].is_null());
    }
    for token in ["./missing%20image.png", "./video.mp4", &remote] {
        let reply = finish(start(token));
        assert_eq!(reply["version"], 1, "{reply}");
        let hover = &reply["hover"];
        let start = offset(token);
        assert_eq!(
            hover["range"],
            json!({"startUtf16":start,"endUtf16":start+token.encode_utf16().count()})
        );
        let contents = &hover["contents"][0];
        assert_eq!(contents["format"], "markdown");
        let value = contents["text"].as_str().unwrap();
        if token == remote {
            assert_eq!(value, format!("[![]({remote}|width=300)]({remote})"));
        } else if token.ends_with(".png") {
            assert!(
                value.starts_with("[![](file:///") && value.ends_with("/missing%20image.png)"),
                "{value}"
            );
        } else {
            assert!(
                value.starts_with("<video width=\"300\" src=\"file:///")
                    && value.ends_with("/video.mp4\" autoplay loop controls muted></video>"),
                "{value}"
            );
        }
    }
    let stale = start("video.mp4");
    let insert =
        CString::new(json!([{"type":"insert","offset_utf16":0,"text":"🌟"}]).to_string()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_apply(doc, 1, insert.as_ptr()) })["version"],
        2
    );
    assert_eq!(finish(stale)["status"], "stale");
    assert_eq!(
        finish(start("video.mp4"))["hover"]["range"]["startUtf16"],
        offset("./video.mp4") + 2
    );
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
        true
    );
    assert_eq!(
        listener.accept().unwrap_err().kind(),
        std::io::ErrorKind::WouldBlock
    );
    assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
}
