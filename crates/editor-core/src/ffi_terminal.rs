//! ABI 132. Calls run on a background Dart isolate. No pointer survives a call.
use super::{err_json, read_c_str, to_c_ptr, ALULA_ABI_VERSION};
use serde_json::{json, Value};
use std::ffi::c_char;

#[cfg(any(windows, test))]
#[path = "terminal_frame.rs"]
mod frame;
#[cfg(windows)]
#[path = "terminal_host.rs"]
mod host;

const MAX_JSON: usize = 192 * 1024;

fn dispatch(raw: &str) -> Result<Value, &'static str> {
    if raw.len() > MAX_JSON {
        return Err("TooLarge");
    }
    let req: Value = serde_json::from_str(raw).map_err(|_| "InvalidRequest")?;
    if req["abi"] != ALULA_ABI_VERSION {
        return Err("AbiMismatch");
    }
    let action = req["action"].as_str().ok_or("InvalidRequest")?;
    match action {
        "hello" => Ok(json!({"abi":ALULA_ABI_VERSION,"supported":cfg!(windows)})),
        #[cfg(windows)]
        _ => host::dispatch(req),
        #[cfg(not(windows))]
        _ => Err("UnsupportedPlatform"),
    }
}

/// Returns an owned JSON string. Free it once with alula_string_free.
///
/// # Safety
/// request must point to a NUL-terminated UTF-8 string for this call.
#[no_mangle]
pub unsafe extern "C" fn alula_terminal_json(request: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| {
        let raw = match unsafe { read_c_str(request) } {
            Ok(s) => s,
            Err(ptr) => return ptr,
        };
        match dispatch(raw) {
            Ok(data) => to_c_ptr(json!({"ok":true,"data":data}).to_string()),
            Err(code) => err_json(code, Value::Null),
        }
    })
    .unwrap_or_else(|_| err_json("Internal", Value::Null))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn terminal_abi_and_error_envelope() {
        for (input, expected) in [
            ("{".to_owned(), "InvalidRequest"),
            (
                json!({"action":"hello","abi":ALULA_ABI_VERSION-1}).to_string(),
                "AbiMismatch",
            ),
            ("x".repeat(MAX_JSON + 1), "TooLarge"),
        ] {
            let input = CString::new(input).unwrap();
            // SAFETY: the request lives for this call. Take ownership of the result once.
            let result = unsafe { CString::from_raw(alula_terminal_json(input.as_ptr())) };
            let response: Value = serde_json::from_slice(result.as_bytes()).unwrap();
            assert_eq!(response["error"]["code"], expected);
        }
        let hello =
            dispatch(&json!({"action":"hello","abi":ALULA_ABI_VERSION}).to_string()).unwrap();
        assert_eq!(hello["abi"], ALULA_ABI_VERSION);
        #[cfg(not(windows))]
        assert_eq!(
            dispatch(&json!({"action":"open","abi":ALULA_ABI_VERSION}).to_string()),
            Err("UnsupportedPlatform")
        );
    }
}
