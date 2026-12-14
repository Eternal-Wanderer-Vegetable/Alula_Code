use super::*;
use editor_tsserver::{RequestState, ScriptKind, TsExitSubscription, TsServer};
use std::path::Path;

static NEXT_OWNER: AtomicU64 = AtomicU64::new(1);

#[derive(Deserialize)]
struct Attach {
    owner: u64,
    root: String,
    file: String,
    language: String,
    runtime: String,
    sdk_directory: Option<String>,
}

#[derive(Deserialize)]
struct Request {
    version: u64,
    command: String,
    #[serde(default)]
    arguments: serde_json::Map<String, serde_json::Value>,
}

fn answer(payload: serde_json::Value) -> *mut c_char {
    to_c_ptr(payload.to_string())
}

fn failed(message: impl Into<String>) -> *mut c_char {
    err_json("TypeScriptFailed", json!(message.into()))
}

fn server(id: u64) -> Option<Arc<TsServer>> {
    registry_lock()
        .typescript_document(id)
        .map(|doc| Arc::clone(&doc.server))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_new_owner() -> u64 {
    NEXT_OWNER.fetch_add(1, Ordering::Relaxed)
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_attach(id: u64, request: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match unsafe { read_c_str(request) } {
            Ok(input) => input,
            Err(error) => return error,
        };
        let Ok(attach) = serde_json::from_str::<Attach>(input) else {
            return failed("invalid TypeScript attach request");
        };
        let Some(kind) = ScriptKind::for_language(&attach.language) else {
            return failed("unsupported TypeScript document language");
        };
        if !registry_lock().can_attach_typescript(id) {
            return failed("the TypeScript document is unavailable or exceeds the mirror budget");
        }
        let server = match crate::typescript_services::server_for_workspace(
            attach.owner,
            &attach.root,
            &attach.file,
            Path::new(&attach.runtime),
            attach.sdk_directory.as_deref().map(Path::new),
        ) {
            Ok(server) => server,
            Err(error) => return failed(error),
        };
        if let Err(error) = server.confirm_protocol_version() {
            server.shutdown();
            return failed(error);
        }
        let status = server.status();
        match registry_lock().attach_typescript(id, server, attach.file, kind) {
            Ok(()) => answer(json!({"ok":true,"status":status})),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic attaching TypeScript document"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_detach(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let detached = registry_lock().detach_typescript(id);
        answer(json!({"ok":true,"detached":detached}))
    }))
    .unwrap_or_else(|_| failed("panic detaching TypeScript document"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_stop(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let stopped = server(id).is_some_and(|service| {
            service.shutdown();
            true
        });
        answer(json!({"ok":true,"stopped":stopped}))
    }))
    .unwrap_or_else(|_| failed("panic stopping TypeScript workspace"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_reload(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(service) = server(id) else {
            return failed("no TypeScript service attached");
        };
        match service.reload_projects() {
            Ok(()) => answer(json!({"ok":true})),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic reloading TypeScript workspace projects"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_status(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        answer(json!({"ok":true,"status":server(id).map(|service| service.status())}))
    }))
    .unwrap_or_else(|_| failed("panic reading TypeScript status"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_trace(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(service) = server(id) else {
            return failed("no TypeScript service attached");
        };
        answer(json!({"ok":true,"trace":service.trace(),"status":service.status()}))
    }))
    .unwrap_or_else(|_| failed("panic reading TypeScript trace"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_take_events(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(service) = server(id) else {
            return failed("no TypeScript service attached");
        };
        answer(json!({"ok":true,"events":service.take_events()}))
    }))
    .unwrap_or_else(|_| failed("panic reading TypeScript events"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_config_events(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(service) = server(id) else {
            return failed("no TypeScript service attached");
        };
        answer(json!({"ok":true,"events":service.configuration_events()}))
    }))
    .unwrap_or_else(|_| failed("panic reading TypeScript configuration events"))
}

/// # Safety
/// The options must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_configure_inferred(
    id: u64,
    options: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match unsafe { read_c_str(options) } {
            Ok(input) if input.len() <= 8 * 1024 => input,
            Ok(_) => return failed("TypeScript compiler options exceed the argument budget"),
            Err(error) => return error,
        };
        let Ok(options) = serde_json::from_str(input) else {
            return failed("invalid TypeScript compiler options");
        };
        let Some(service) = server(id) else {
            return failed("no TypeScript service attached");
        };
        match service.configure_inferred_project(options) {
            Ok(()) => answer(json!({"ok":true})),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic configuring an inferred TypeScript project"))
}

/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_request(id: u64, request: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match unsafe { read_c_str(request) } {
            Ok(input) if input.len() <= 64 * 1024 => input,
            Ok(_) => return failed("TypeScript request exceeds the argument budget"),
            Err(error) => return error,
        };
        let Ok(mut request) = serde_json::from_str::<Request>(input) else {
            return failed("invalid TypeScript protocol request");
        };
        let registry = registry_lock();
        let Some(doc) = registry.typescript_document(id) else {
            return failed("no TypeScript document attached");
        };
        if registry.version_of(id) != Some(request.version) {
            return failed("TypeScript request document version has changed");
        }
        request.arguments.insert("file".to_owned(), json!(doc.file));
        match doc.server.request(
            &request.command,
            serde_json::Value::Object(request.arguments),
            Some((id, request.version)),
        ) {
            Ok(seq) => answer(json!({
                "ok":true,"seq":seq,"generation":doc.server.generation(),"version":request.version,
            })),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic requesting TypeScript information"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_poll(
    id: u64,
    generation: u64,
    version: u64,
    seq: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let registry = registry_lock();
        let Some(doc) = registry
            .typescript_document(id)
            .filter(|doc| doc.server.generation() == generation)
        else {
            return answer(json!({"ok":true,"result":RequestState::Stale}));
        };
        let scope = Some((id, version));
        let result = if registry.version_of(id) == Some(version) {
            doc.server.poll(seq, scope)
        } else {
            let _ = doc.server.cancel(seq, scope);
            RequestState::Stale
        };
        answer(json!({"ok":true,"result":result}))
    }))
    .unwrap_or_else(|_| failed("panic polling TypeScript response"))
}

#[no_mangle]
pub extern "C" fn alula_tsserver_cancel(
    id: u64,
    generation: u64,
    version: u64,
    seq: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(service) = server(id).filter(|service| service.generation() == generation) else {
            return answer(json!({"ok":true,"cancelled":false}));
        };
        match service.cancel(seq, Some((id, version))) {
            Ok(cancelled) => answer(json!({"ok":true,"cancelled":cancelled})),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic cancelling TypeScript request"))
}

/// # Safety
/// A callback must remain valid until the subscription is released.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_subscribe(
    id: u64,
    callback: Option<extern "C" fn()>,
) -> *mut std::ffi::c_void {
    catch_unwind(AssertUnwindSafe(|| {
        server(id)
            .and_then(|service| service.subscribe_to_exit(callback?))
            .map_or(std::ptr::null_mut(), |subscription| {
                Box::into_raw(Box::new(subscription)).cast()
            })
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// The handle must be null or an unconsumed pointer returned by subscribe.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_unsubscribe(subscription: *mut std::ffi::c_void) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if !subscription.is_null() {
            drop(unsafe { Box::from_raw(subscription.cast::<TsExitSubscription>()) });
        }
    }));
}
