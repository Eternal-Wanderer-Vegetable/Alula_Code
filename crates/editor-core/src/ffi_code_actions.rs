use super::*;
use editor_lsp::MAX_CODE_ACTION_BYTES;
use serde::Deserialize;
use serde_json::Value;

#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "camelCase")]
enum CodeActionRequest {
    List {
        start: usize,
        end: usize,
        only: Option<String>,
        #[serde(default)]
        automatic: bool,
    },
    Prepare {
        version: u64,
        generation: u64,
        action: String,
    },
    Execute {
        version: u64,
        generation: u64,
        command: String,
        arguments: Vec<Value>,
    },
}

impl CodeActionRequest {
    fn query(&self) -> LocationQuery {
        match self {
            Self::List { .. } => LocationQuery::CodeActionList,
            Self::Prepare { .. } => LocationQuery::CodeActionPrepare,
            Self::Execute { .. } => LocationQuery::CodeActionExecute,
        }
    }

    fn matches(&self, version: u64, generation: u64) -> bool {
        match self {
            Self::List { .. } => true,
            Self::Prepare {
                version: expected,
                generation: provider,
                ..
            }
            | Self::Execute {
                version: expected,
                generation: provider,
                ..
            } => version == *expected && generation == *provider,
        }
    }
}

#[no_mangle]
pub extern "C" fn alula_code_action_has_provider(id: u64) -> u8 {
    catch_unwind(AssertUnwindSafe(|| {
        u8::from(
            registry_lock()
                .lsp_of(id)
                .is_some_and(|server| server.code_action_provider().is_some()),
        )
    }))
    .unwrap_or_default()
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_code_action_start(id: u64, request: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match unsafe { read_c_str(request) } {
            Ok(raw) if raw.len() <= 2 * MAX_CODE_ACTION_BYTES + 4096 => raw,
            Ok(_) => return err_json("InvalidArgument", json!("code action request is too large")),
            Err(error) => return error,
        };
        let Ok(request) = serde_json::from_str::<CodeActionRequest>(raw) else {
            return err_json("InvalidArgument", json!("invalid code action request"));
        };
        start(id, request)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_action_start")))
}

fn start(id: u64, request: CodeActionRequest) -> *mut c_char {
    let scope = {
        let registry = registry_lock();
        let Some(version) = registry.version_of(id) else {
            return err_json("UnknownDoc", json!({"id":id}));
        };
        let (Some(uri), Some(server), Some(generation)) = (
            registry.uri_of(id),
            registry.lsp_of(id),
            registry.language_generation(id),
        ) else {
            return to_c_ptr(json!({"ok":true,"supported":false}).to_string());
        };
        if !request.matches(version, generation) {
            return to_c_ptr(json!({"ok":true,"status":"stale"}).to_string());
        }
        (uri, server, version, generation)
    };
    let (uri, server, version, generation) = scope;
    let query = request.query();
    let action = if let CodeActionRequest::Prepare { action, .. } = &request {
        if action.len() > MAX_CODE_ACTION_BYTES {
            return err_json(query.error_code(), json!("code action is too large"));
        }
        let Ok(action) = serde_json::from_str::<Value>(action) else {
            return err_json(query.error_code(), json!("invalid code action payload"));
        };
        if !server.code_action_requires_resolve(&action) {
            if !language_request_is_current(&registry_lock(), id, version, generation) {
                return to_c_ptr(json!({"ok":true,"status":"stale"}).to_string());
            }
            return match server.code_action_result(action) {
                Ok(action) => {
                    to_c_ptr(json!({"ok":true,"status":"completed","action":action}).to_string())
                }
                Err(error) => err_json(query.error_code(), json!(error)),
            };
        }
        Some(action)
    } else {
        None
    };
    let response = queue_location_request(
        query,
        (id, version, generation),
        8000,
        None,
        &server,
        || match request {
            CodeActionRequest::List {
                start,
                end,
                only,
                automatic,
            } => {
                if start > end || only.as_ref().is_some_and(|kind| kind.len() > 128) {
                    return Err("invalid code action selection or kind".into());
                }
                server.code_actions_async(&uri, start, end, version, only.as_deref(), automatic)
            }
            CodeActionRequest::Prepare { .. } => server
                .code_action_resolve_async(action.expect("validated code action"))
                .map(Some),
            CodeActionRequest::Execute {
                command, arguments, ..
            } => server
                .execute_code_action_command(&command, arguments)
                .map(Some),
        },
    );
    match response {
        Ok(request_id) => {
            to_c_ptr(json!({"ok":true,"requestId":request_id,"version":version}).to_string())
        }
        Err(reply) => reply,
    }
}

fn query(operation: u8) -> Option<LocationQuery> {
    match operation {
        0 => Some(LocationQuery::CodeActionList),
        1 => Some(LocationQuery::CodeActionPrepare),
        2 => Some(LocationQuery::CodeActionExecute),
        _ => None,
    }
}

#[no_mangle]
pub extern "C" fn alula_code_action_poll(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query(operation).map_or_else(
            || err_json("InvalidArgument", json!("invalid code action operation")),
            |query| poll_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_action_poll")))
}

#[no_mangle]
pub extern "C" fn alula_code_action_cancel(id: u64, operation: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        query(operation).map_or_else(
            || err_json("InvalidArgument", json!("invalid code action operation")),
            |query| cancel_location_query(id, query),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_code_action_cancel")))
}
