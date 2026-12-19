use alula_core::ffi;
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};

fn take(ptr: *mut c_char) -> Value {
    let reply = unsafe { serde_json::from_slice(CStr::from_ptr(ptr).to_bytes()) };
    unsafe { ffi::alula_string_free(ptr) };
    reply.unwrap()
}

#[test]
fn direct_roots_invalidate_shared_scopes() {
    let doc = 58_100;
    let source = "\u{feff}name = 🌟\r\n";
    let text = CString::new(source).unwrap();
    let len = source.encode_utf16().count() as u32;
    let read = |language: &str, version, length| {
        let language = CString::new(language).unwrap();
        take(unsafe { ffi::alula_syntax_for_view(doc, version, language.as_ptr(), 0, length) })
    };
    assert_eq!(
        take(unsafe { ffi::alula_doc_open(doc, text.as_ptr()) })["version"],
        1
    );
    for language in ["ini", "properties", "ini", "dockercompose", "yaml"] {
        let view = read(language, 1, len);
        let tokens = view["tokens"].as_array().unwrap();
        assert!(!tokens.is_empty());
        assert!(
            tokens.iter().all(|t| t["language_id"] == language),
            "{view}"
        );
    }
    for language in ["plaintext", "jsx-tags", "juliamarkdown", "source.ini"] {
        assert_eq!(read(language, 1, len)["tokens"], json!([]));
    }
    let edit =
        CString::new(json!([{"type":"insert","offset_utf16":1,"text":"🌟"}]).to_string()).unwrap();
    assert_eq!(
        take(unsafe { ffi::alula_doc_apply(doc, 1, edit.as_ptr()) })["version"],
        2
    );
    assert_eq!(read("ini", 1, len)["error"]["code"], "StaleSyntaxView");
    let current = read("ini", 2, len + 2);
    assert_eq!(
        current["tokens"].as_array().unwrap().last().unwrap()["end_utf16"],
        len
    );
    assert_eq!(take(ffi::alula_doc_close(doc))["removed"], true);
    assert_eq!(read("ini", 2, len + 2)["error"]["code"], "StaleSyntaxView");
}
