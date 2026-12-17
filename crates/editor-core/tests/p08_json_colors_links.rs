//! Exercise schema colors and local references through the actual exported C ABI.
use alula_core::ffi;
use editor_lsp::{normalize_uri, path_to_uri};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

// These ABI exports live in private implementation modules.
unsafe extern "C" {
    fn alula_lsp_json_configure(id: u64, settings: *const c_char) -> *mut c_char;
    fn alula_lsp_document_links(id: u64, version: u64) -> *mut c_char;
    fn alula_document_color_generation(id: u64) -> *mut c_char;
    fn alula_default_document_colors(id: u64, version: u64) -> *mut c_char;
    fn alula_document_color_start(id: u64, request: *const c_char) -> *mut c_char;
    fn alula_document_color_poll(request_id: u64, operation: u8) -> *mut c_char;
    fn alula_document_color_cancel(request_id: u64, operation: u8) -> *mut c_char;
}

fn take(ptr: *mut c_char) -> Value {
    let reply = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    let reply: Value = reply.expect("valid FFI JSON");
    assert_eq!(reply["ok"], true, "{reply}");
    reply
}

fn finish(id: u64, operation: u8) -> Value {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        let reply = take(unsafe { alula_document_color_poll(id, operation) });
        if reply["status"] != "pending" {
            return reply;
        }
        assert!(Instant::now() < deadline);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
#[ignore = "requires the pinned Node runtime and npm ci in scripts/html-language-server"]
fn native_json_colors_and_links() {
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let runtime =
        repo.join("app/native/tsserver")
            .join(if cfg!(windows) { "node.exe" } else { "node" });
    let command = CString::new(
        json!([
            runtime,
            repo.join("scripts/html-language-server/json_server.mjs")
        ])
        .to_string(),
    )
    .unwrap();
    let fixture = tempfile::tempdir().unwrap();
    let root = CString::new(fixture.path().to_str().unwrap()).unwrap();
    let doc = 57_500;
    let text = concat!(
        "{\r\n",
        "  \"🌟\": \"#ffffff\", \"accent\": \"#aabbcc\",\r\n",
        "  \"$defs\": {\"n\":{\"type\":\"string\"}},\r\n",
        "  \"item\": {\"$ref\":\"#/$defs/n\"},\r\n",
        "  \"missing\": {\"$ref\":\"#/$defs/bad\"},\r\n",
        "  \"url\":\"https://example.org/\"\r\n",
        "}\r\n"
    );
    let source = CString::new(text).unwrap();
    let bytes = format!("\u{feff}{text}");
    let offset = |token| text[..text.find(token).unwrap()].encode_utf16().count();
    let accent = offset("\"#aabbcc\"");
    let link = offset("#/$defs/n");
    for dialect in ["json", "jsonc"] {
        let language = CString::new(dialect).unwrap();
        let file = format!("palette.{dialect}");
        let path = fixture.path().join(&file);
        fs::write(&path, &bytes).unwrap();
        let uri = normalize_uri(&path_to_uri(path.to_str().unwrap()).unwrap());
        let address = CString::new(uri.as_str()).unwrap();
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
        take(unsafe { ffi::alula_lsp_did_open(doc, language.as_ptr()) });
        let generation = take(unsafe { alula_document_color_generation(doc) })["generation"]
            .as_u64()
            .unwrap();
        let start = |mut request: Value| {
            request["generation"] = json!(generation);
            request["version"] = json!(1);
            let request = CString::new(request.to_string()).unwrap();
            take(unsafe { alula_document_color_start(doc, request.as_ptr()) })["requestId"]
                .as_u64()
                .unwrap()
        };
        let list = || start(json!({"operation":"list"}));
        assert_eq!(finish(list(), 0)["colors"], json!([]));
        let local = take(unsafe { alula_default_document_colors(doc, 1) });
        assert_eq!(local["colors"].as_array().unwrap().len(), 2);
        assert_eq!(local["colors"][1]["startUtf16"], accent + 1);
        let settings = CString::new(json!({"schemas":[{
            "fileMatch":[file], "schema":{"properties":{"accent":{"type":"string","format":"color-hex"}}}
        }]}).to_string()).unwrap();
        take(unsafe { alula_lsp_json_configure(doc, settings.as_ptr()) });
        let service = finish(list(), 0);
        assert_eq!(service["colors"].as_array().unwrap().len(), 1, "{service}");
        let color = &service["colors"][0];
        assert_eq!(color["startUtf16"], accent);
        assert_eq!(color["endUtf16"], accent + 9);
        assert_eq!(color["color"]["red"], 170.0 / 255.0);
        let links = take(unsafe { alula_lsp_document_links(doc, 1) });
        assert_eq!(
            links["links"],
            json!([{
                "uri": format!("{uri}#3,17"),"isWeb":false,
                "startUtf16":link,"endUtf16":link+9
            }])
        );
        let present = finish(
            start(json!({
                "operation":"present","start":accent,"end":accent+9,
                "color":{"red":1,"green":0,"blue":0,"alpha":1}
            })),
            1,
        );
        let edit = &present["presentations"][0]["textEdit"];
        let column = accent - 3;
        assert_eq!(
            edit["range"],
            json!({
                "start":{"line":1,"character":column},"end":{"line":1,"character":column+9}
            })
        );
        assert_eq!(edit["newText"], "\"#ff0000\"");
        let cancelled = list();
        take(unsafe { alula_document_color_cancel(cancelled, 0) });
        assert_eq!(finish(cancelled, 0)["status"], "cancelled");
        let stale = list();
        let mut version = 1;
        let mut replace = |replacement: &str| {
            let ops = CString::new(
                json!([
                    {"type":"delete","offset_utf16":accent,"len_utf16":9},
                    {"type":"insert","offset_utf16":accent,"text":replacement}
                ])
                .to_string(),
            )
            .unwrap();
            version = take(unsafe { ffi::alula_doc_apply(doc, version, ops.as_ptr()) })["version"]
                .as_u64()
                .unwrap();
            take(ffi::alula_doc_read_range(doc, 0, 1024))["text"].clone()
        };
        assert_eq!(
            replace(edit["newText"].as_str().unwrap()),
            text.replace("#aabbcc", "#ff0000")
        );
        assert_eq!(finish(stale, 0)["status"], "stale");
        assert!(take(unsafe { alula_lsp_document_links(doc, 1) })["links"].is_null());
        assert_eq!(replace("\"#aabbcc\""), text);
        assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
        assert_eq!(
            take(unsafe { ffi::alula_lsp_shutdown_workspace(root.as_ptr()) })["stopped"],
            true
        );
        assert_eq!(fs::read(&path).unwrap(), bytes.as_bytes());
    }
}
