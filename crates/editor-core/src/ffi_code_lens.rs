use super::*;
use editor_lsp::MAX_CODE_LENS_ITEM_BYTES;
use serde_json::Value;

#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "camelCase")]
enum Operation {
    List,
    Resolve {
        item: Value,
    },
    Execute {
        command: String,
        arguments: Vec<Value>,
    },
}

impl Operation {
    fn query(&self) -> LocationQuery {
        match self {
            Self::List => LocationQuery::CodeLensList,
            Self::Resolve { .. } => LocationQuery::CodeLensResolve,
            Self::Execute { .. } => LocationQuery::CodeLensExecute,
        }
    }
}

#[derive(Deserialize)]
struct CodeLensRequest {
    version: u64,
    generation: u64,
    revision: u64,
    #[serde(flatten)]
    operation: Operation,
}

#[no_mangle]
pub extern "C" fn alula_code_lens_status(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let registry = registry_lock();
        let source = registry.lsp_of(id).and_then(|server| {
            let generation = registry.language_generation(id)?;
            let (resolve, revision) = server.code_lens_provider()?;
            Some(json!({"generation":generation,"revision":revision,"resolve":resolve}))
        });
        to_c_ptr(json!({"ok":true,"source":source}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_lens_status")))
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_code_lens_start(id: u64, request: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match unsafe { read_c_str(request) } {
            Ok(raw) if raw.len() <= MAX_CODE_LENS_ITEM_BYTES + 1024 => raw,
            Ok(_) => return err_json("InvalidArgument", json!("CodeLens request is too large")),
            Err(error) => return error,
        };
        let Ok(request) = serde_json::from_str::<CodeLensRequest>(raw) else {
            return err_json("InvalidArgument", json!("invalid CodeLens request"));
        };
        let (uri, server) = {
            let registry = registry_lock();
            let (Some(uri), Some(server)) = (registry.uri_of(id), registry.lsp_of(id)) else {
                return to_c_ptr(json!({"ok":true,"supported":false}).to_string());
            };
            (uri, server)
        };
        let query = request.operation.query();
        let timeout = if query == LocationQuery::CodeLensExecute {
            8000
        } else {
            2500
        };
        match queue_location_request(
            query,
            (id, request.version, request.generation),
            timeout,
            None,
            &server,
            || {
                if !server
                    .code_lens_provider()
                    .is_some_and(|(_, revision)| revision == request.revision)
                {
                    return Ok(None);
                }
                match request.operation {
                    Operation::List => server.code_lenses_async(&uri),
                    Operation::Resolve { item } => server.resolve_code_lens_async(&uri, item),
                    Operation::Execute { command, arguments } => {
                        server.execute_code_lens_command(&command, arguments)
                    }
                }
            },
        ) {
            Ok(request_id) => to_c_ptr(json!({"ok":true,"requestId":request_id}).to_string()),
            Err(reply) => reply,
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_lens_start")))
}

fn query_from_operation(operation: u8) -> Option<LocationQuery> {
    match operation {
        0 => Some(LocationQuery::CodeLensList),
        1 => Some(LocationQuery::CodeLensResolve),
        2 => Some(LocationQuery::CodeLensExecute),
        _ => None,
    }
}

#[no_mangle]
pub extern "C" fn alula_code_lens_poll(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query_from_operation(operation).map_or_else(
            || err_json("InvalidArgument", json!("unknown CodeLens operation")),
            |query| poll_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_lens_poll")))
}

#[no_mangle]
pub extern "C" fn alula_code_lens_cancel(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query_from_operation(operation).map_or_else(
            || err_json("InvalidArgument", json!("unknown CodeLens operation")),
            |query| cancel_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_lens_cancel")))
}
