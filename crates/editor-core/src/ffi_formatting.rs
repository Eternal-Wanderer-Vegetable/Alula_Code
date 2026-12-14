use super::*;
use editor_lsp::{FormattingOptions, FormattingTarget};
use serde::Deserialize;

#[derive(Deserialize)]
struct OnTypeTarget {
    offset: usize,
    character: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FormattingRequest {
    version: u64,
    generation: Option<u64>,
    range: Option<(usize, usize)>,
    on_type: Option<OnTypeTarget>,
    timeout_ms: Option<u64>,
    options: FormattingOptions,
}

#[no_mangle]
pub extern "C" fn alula_formatting_provider(id: u64) -> u8 {
    catch_unwind(AssertUnwindSafe(|| {
        registry_lock().lsp_of(id).map_or(0, |server| {
            u8::from(server.formatting_provider(false))
                | (u8::from(server.formatting_provider(true)) << 1)
        })
    }))
    .unwrap_or_default()
}

#[no_mangle]
pub extern "C" fn alula_formatting_triggers(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let triggers = registry_lock()
            .lsp_of(id)
            .map(|server| server.formatting_trigger_characters())
            .unwrap_or_default();
        to_c_ptr(json!({"ok":true,"triggers":triggers}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_formatting_triggers")))
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_formatting_start(id: u64, request: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match unsafe { read_c_str(request) } {
            Ok(raw) if raw.len() <= 4096 => raw,
            Ok(_) => return err_json("InvalidArgument", json!("formatting request is too large")),
            Err(error) => return error,
        };
        let Ok(request) = serde_json::from_str::<FormattingRequest>(raw) else {
            return err_json("InvalidArgument", json!("invalid formatting request"));
        };
        if !(1..=64).contains(&request.options.tab_size)
            || request.range.is_some_and(|(start, end)| start > end)
        {
            return err_json(
                "InvalidArgument",
                json!("invalid formatting options or range"),
            );
        }
        let (uri, server, generation) = {
            let registry = registry_lock();
            let (Some(uri), Some(server), Some(generation)) = (
                registry.uri_of(id),
                registry.lsp_of(id),
                registry.language_generation(id),
            ) else {
                return to_c_ptr(json!({"ok":true,"supported":false}).to_string());
            };
            if request
                .generation
                .is_some_and(|expected| expected != generation)
            {
                return to_c_ptr(json!({"ok":true,"status":"stale"}).to_string());
            }
            (uri, server, generation)
        };
        let target = match (request.range, request.on_type) {
            (None, None) => FormattingTarget::Document,
            (Some((start, end)), None) => FormattingTarget::Range(start, end),
            (None, Some(OnTypeTarget { offset, character })) => {
                FormattingTarget::OnType { offset, character }
            }
            _ => return err_json("InvalidArgument", json!("ambiguous formatting target")),
        };
        match queue_location_request(
            LocationQuery::Formatting,
            (id, request.version, generation),
            request.timeout_ms.unwrap_or(8000),
            None,
            &server,
            || server.format_async(&uri, target, request.options),
        ) {
            Ok(request_id) => to_c_ptr(json!({"ok":true,"requestId":request_id}).to_string()),
            Err(reply) => reply,
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_formatting_start")))
}

#[no_mangle]
pub extern "C" fn alula_formatting_poll(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(id, LocationQuery::Formatting)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_formatting_poll")))
}

#[no_mangle]
pub extern "C" fn alula_formatting_cancel(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(id, LocationQuery::Formatting)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_formatting_cancel")))
}
