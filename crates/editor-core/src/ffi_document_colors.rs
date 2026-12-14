use super::*;
use editor_lsp::{default_document_colors, DocumentColor};

#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "camelCase")]
enum ColorOperation {
    List,
    Present {
        start: usize,
        end: usize,
        color: DocumentColor,
    },
}

#[derive(Deserialize)]
struct ColorRequest {
    version: u64,
    generation: u64,
    #[serde(flatten)]
    operation: ColorOperation,
}

#[no_mangle]
pub extern "C" fn alula_document_color_generation(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let registry = registry_lock();
        let generation = registry.lsp_of(id).and_then(|server| {
            if server.supports_document_colors() {
                registry.language_generation(id)
            } else {
                None
            }
        });
        to_c_ptr(json!({"ok":true,"generation":generation}).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_document_color_generation"),
        )
    })
}

#[no_mangle]
pub extern "C" fn alula_default_document_colors(id: u64, version: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let read = {
            let registry = registry_lock();
            if registry.version_of(id) != Some(version) {
                return to_c_ptr(json!({"ok":true,"colors":null}).to_string());
            }
            registry.read_range(id, 0, editor_buffer::MAX_READ_RANGE_UTF16)
        };
        let Some(Ok(read)) = read else {
            return err_json("DocumentColorFailed", json!("color source is unavailable"));
        };
        let colors = default_document_colors(&read.text, read.end_utf16 == read.total_utf16_length);
        to_c_ptr(json!({"ok":true,"colors":colors}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_default_document_colors")))
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_document_color_start(
    id: u64,
    request: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match unsafe { read_c_str(request) } {
            Ok(raw) if raw.len() <= 1024 => raw,
            Ok(_) => {
                return err_json(
                    "InvalidArgument",
                    json!("document color request is too large"),
                )
            }
            Err(error) => return error,
        };
        let Ok(request) = serde_json::from_str::<ColorRequest>(raw) else {
            return err_json("InvalidArgument", json!("invalid document color request"));
        };
        let (uri, server) = {
            let registry = registry_lock();
            let (Some(uri), Some(server)) = (registry.uri_of(id), registry.lsp_of(id)) else {
                return to_c_ptr(json!({"ok":true,"supported":false}).to_string());
            };
            (uri, server)
        };
        let query = match request.operation {
            ColorOperation::List => LocationQuery::DocumentColorList,
            ColorOperation::Present { .. } => LocationQuery::ColorPresentation,
        };
        match queue_location_request(
            query,
            (id, request.version, request.generation),
            2500,
            None,
            &server,
            || match request.operation {
                ColorOperation::List => server.document_colors_async(&uri),
                ColorOperation::Present { start, end, color } => {
                    server.color_presentations_async(&uri, start, end, color)
                }
            },
        ) {
            Ok(request_id) => to_c_ptr(json!({"ok":true,"requestId":request_id}).to_string()),
            Err(reply) => reply,
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_color_start")))
}

fn query_for(operation: u8) -> Option<LocationQuery> {
    match operation {
        0 => Some(LocationQuery::DocumentColorList),
        1 => Some(LocationQuery::ColorPresentation),
        _ => None,
    }
}

#[no_mangle]
pub extern "C" fn alula_document_color_poll(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query_for(operation).map_or_else(
            || err_json("InvalidArgument", json!("unknown document color operation")),
            |query| poll_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_color_poll")))
}

#[no_mangle]
pub extern "C" fn alula_document_color_cancel(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query_for(operation).map_or_else(
            || err_json("InvalidArgument", json!("unknown document color operation")),
            |query| cancel_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_color_cancel")))
}
