use super::*;
use crate::typescript_services::TsWorkspace;
use editor_tsserver::{
    OrganizeImportsMode, RequestState, ScriptKind, TsExitSubscription, TsServer,
    TypeAcquisitionOptions,
};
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
    #[serde(default)]
    type_acquisition: TypeAcquisitionOptions,
}

#[derive(Deserialize)]
struct Request {
    version: u64,
    command: String,
    #[serde(default)]
    arguments: serde_json::Map<String, serde_json::Value>,
    workspace_symbol_options: Option<WorkspaceSymbolOptions>,
    completion_options: Option<CompletionOptions>,
    organize_imports_options: Option<OrganizeImportsOptions>,
    rename_options: Option<CompletionOptions>,
    code_action_options: Option<CompletionOptions>,
    editor_feature_options: Option<CompletionOptions>,
}

#[derive(Deserialize)]
struct WorkspaceSymbolOptions {
    all_projects: bool,
    exclude_libraries: bool,
}

#[derive(Deserialize)]
struct CompletionOptions {
    preferences: serde_json::Map<String, serde_json::Value>,
    format_options: serde_json::Map<String, serde_json::Value>,
}

impl CompletionOptions {
    fn configure_file(self, file: &str) -> serde_json::Value {
        json!({"file":file,"preferences":self.preferences,"formatOptions":self.format_options})
    }
}

#[derive(Deserialize)]
struct OrganizeImportsOptions {
    mode: OrganizeImportsMode,
    configuration: CompletionOptions,
}

fn answer(payload: serde_json::Value) -> *mut c_char {
    to_c_ptr(payload.to_string())
}

fn failed(message: impl Into<String>) -> *mut c_char {
    err_json("TypeScriptFailed", json!(message.into()))
}

fn workspace(id: u64) -> Option<Arc<TsWorkspace>> {
    registry_lock()
        .typescript_document(id)
        .map(|doc| Arc::clone(&doc.workspace))
}

fn server(id: u64) -> Option<Arc<TsServer>> {
    workspace(id).map(|workspace| Arc::clone(&workspace.server))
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
        let workspace = match crate::typescript_services::server_for_workspace(
            attach.owner,
            &attach.root,
            &attach.file,
            Path::new(&attach.runtime),
            attach.sdk_directory.as_deref().map(Path::new),
            attach.type_acquisition,
        ) {
            Ok(server) => server,
            Err(error) => return failed(error),
        };
        if let Err(error) = workspace.server.confirm_protocol_version() {
            workspace.server.shutdown();
            return failed(error);
        }
        let status = workspace.server.status();
        match registry_lock().attach_typescript(id, workspace, attach.file, kind) {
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
        let Some(workspace) = workspace(id) else {
            return failed("no TypeScript service attached");
        };
        workspace.invalidate_diagnostics(true);
        match workspace.server.reload_projects() {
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

#[no_mangle]
pub extern "C" fn alula_tsserver_diagnostic_ticket(id: u64, clear: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(workspace) = workspace(id) else {
            return failed("no TypeScript service attached");
        };
        let epoch = workspace.invalidate_diagnostics(clear != 0);
        answer(json!({"ok":true,"epoch":epoch,"generation":workspace.server.generation()}))
    }))
    .unwrap_or_else(|_| failed("panic invalidating TypeScript diagnostics"))
}

/// Collect and publish a bounded, version-fenced diagnostic snapshot off the UI thread.
///
/// # Safety
/// The request must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_collect_diagnostics(
    id: u64,
    request: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match unsafe { read_c_str(request) } {
            Ok(input) if input.len() <= 32 * 1024 => input,
            Ok(_) => return failed("TypeScript diagnostics request exceeds the input budget"),
            Err(error) => return error,
        };
        let Ok(request) =
            serde_json::from_str::<crate::typescript_diagnostics::DiagnosticRequest>(input)
        else {
            return failed("invalid TypeScript diagnostics request");
        };
        let (workspace, documents) = {
            let registry = registry_lock();
            let Some(document) = registry.typescript_document(id) else {
                return answer(json!({"ok":true,"published":false}));
            };
            let workspace = Arc::clone(&document.workspace);
            if workspace.server.generation() != request.generation
                || !workspace.diagnostic_ticket_is_current(request.epoch)
            {
                return answer(json!({"ok":true,"published":false}));
            }
            let documents = registry.typescript_workspace_documents(&workspace);
            (workspace, documents)
        };
        let publications =
            match crate::typescript_diagnostics::collect(&workspace, &request, documents) {
                Ok(publications) => publications,
                Err(_) if !workspace.diagnostic_ticket_is_current(request.epoch) => {
                    return answer(json!({"ok":true,"published":false}));
                }
                Err(error) => return failed(error),
            };
        match workspace.publish_diagnostics(request.epoch, publications) {
            Ok(published) => answer(json!({"ok":true,"published":published})),
            Err(error) => failed(error),
        }
    }))
    .unwrap_or_else(|_| failed("panic collecting TypeScript diagnostics"))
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
        let Some(workspace) = workspace(id) else {
            return failed("no TypeScript service attached");
        };
        workspace.invalidate_diagnostics(true);
        match workspace.server.configure_inferred_project(options) {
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
        let scope = (id, request.version);
        let command = request.command;
        let server = &doc.workspace.server;
        let result = if let Some(options) = request.editor_feature_options {
            if request.code_action_options.is_some()
                || request.completion_options.is_some()
                || request.workspace_symbol_options.is_some()
                || request.organize_imports_options.is_some()
                || request.rename_options.is_some()
            {
                return failed("conflicting TypeScript request options");
            }
            request.arguments.insert("file".to_owned(), json!(doc.file));
            server.editor_feature(
                &command,
                serde_json::Value::Object(request.arguments),
                options.configure_file(&doc.file),
                scope,
            )
        } else if let Some(options) = request.code_action_options {
            if request.completion_options.is_some()
                || request.workspace_symbol_options.is_some()
                || request.organize_imports_options.is_some()
                || request.rename_options.is_some()
            {
                return failed("conflicting TypeScript request options");
            }
            request.arguments.insert("file".to_owned(), json!(doc.file));
            server.code_action(
                &command,
                &doc.file,
                serde_json::Value::Object(request.arguments),
                options.configure_file(&doc.file),
                scope,
            )
        } else if let Some(options) = request.rename_options {
            if request.completion_options.is_some()
                || request.workspace_symbol_options.is_some()
                || request.organize_imports_options.is_some()
            {
                return failed("conflicting TypeScript request options");
            }
            request.arguments.insert("file".to_owned(), json!(doc.file));
            server.rename(
                &command,
                serde_json::Value::Object(request.arguments),
                options.configure_file(&doc.file),
                scope,
            )
        } else if let Some(options) = request.organize_imports_options {
            if command != "organizeImports"
                || request.completion_options.is_some()
                || request.workspace_symbol_options.is_some()
                || !request.arguments.is_empty()
            {
                return failed("organize imports requires document-scoped options");
            }
            server.organize_imports(&doc.file, options.mode, options.configuration.configure_file(&doc.file), scope)
        } else if let Some(options) = request.completion_options {
            if request.workspace_symbol_options.is_some() {
                return failed("conflicting TypeScript request options");
            }
            request.arguments.insert("file".to_owned(), json!(doc.file));
            server.completion(
                &command,
                serde_json::Value::Object(request.arguments),
                options.configure_file(&doc.file),
                scope,
            )
        } else if let Some(options) = request.workspace_symbol_options {
            if command != "navto" {
                return failed("workspace symbol options require a navto request");
            }
            if options.all_projects {
                request.arguments.remove("file");
                request.arguments.remove("projectFileName");
                request.arguments.remove("currentFileOnly");
            } else {
                request.arguments.insert("file".to_owned(), json!(doc.file));
            }
            server.workspace_symbols(
                serde_json::Value::Object(request.arguments),
                options.exclude_libraries,
                scope,
            )
        } else {
            // Expansions refer to the selected hierarchy node, which can be
            // in another file of the source document's project.
            let Some(file) = hierarchy_target_file(
                &command,
                &doc.file,
                &doc.workspace.root,
                request.arguments.get("file"),
            ) else {
                return failed("invalid TypeScript call hierarchy target");
            };
            request.arguments.insert("file".to_owned(), json!(file));
            server.request(
                &command,
                serde_json::Value::Object(request.arguments),
                Some(scope),
            )
        };
        match result {
            Ok(seq) => answer(json!({
                "ok":true,"seq":seq,"generation":doc.workspace.server.generation(),"version":request.version,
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
            .filter(|doc| doc.workspace.server.generation() == generation)
        else {
            return answer(json!({"ok":true,"result":RequestState::Stale}));
        };
        let scope = Some((id, version));
        let result = if registry.version_of(id) == Some(version) {
            doc.workspace.server.poll(seq, scope)
        } else {
            let _ = doc.workspace.server.cancel(seq, scope);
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
    unsafe { alula_tsserver_subscribe_with_typings(id, callback, None) }
}

/// # Safety
/// Both callbacks must remain valid until the subscription is released.
#[no_mangle]
pub unsafe extern "C" fn alula_tsserver_subscribe_with_typings(
    id: u64,
    on_exit: Option<extern "C" fn()>,
    on_typings: Option<extern "C" fn()>,
) -> *mut std::ffi::c_void {
    catch_unwind(AssertUnwindSafe(|| {
        server(id)
            .and_then(|service| service.subscribe_to_exit(on_exit?, on_typings))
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

fn hierarchy_target_file<'a>(
    command: &str,
    source: &'a str,
    root: &str,
    target: Option<&'a serde_json::Value>,
) -> Option<&'a str> {
    if !matches!(
        command,
        "provideCallHierarchyIncomingCalls" | "provideCallHierarchyOutgoingCalls"
    ) {
        return Some(source);
    }
    let file = target?.as_str()?;
    (!file.contains('\0') && crate::typescript_diagnostics::within_root(file, root)).then_some(file)
}

#[cfg(test)]
mod hierarchy_tests {
    use super::*;

    #[test]
    fn only_call_expansions_can_address_sibling_files() {
        let root = std::env::temp_dir().join("调用 😀");
        let path = root.to_str().unwrap();
        let source = root.join("entry.ts");
        let source = source.to_str().unwrap();
        let other = json!(root.join("other.ts"));
        let file = |command: &str, target: &serde_json::Value| {
            hierarchy_target_file(command, source, path, Some(target)).map(str::to_owned)
        };
        assert_eq!(
            file("prepareCallHierarchy", &other).as_deref(),
            Some(source)
        );
        assert_eq!(file("references", &other).as_deref(), Some(source));
        for command in [
            "provideCallHierarchyIncomingCalls",
            "provideCallHierarchyOutgoingCalls",
        ] {
            assert_eq!(file(command, &other).as_deref(), other.as_str());
            assert!(file(command, &json!("relative.ts")).is_none());
            assert!(file(command, &json!(root.join("../other.ts"))).is_none());
            assert!(file(command, &json!(root.with_extension("other").join("a.ts"))).is_none());
        }
    }
}
