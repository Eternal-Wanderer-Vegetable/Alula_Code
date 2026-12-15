use super::*;
use crate::language_services::{
    attach_lsp_for_workspace, attach_running_lsp_for_workspace, lsp_workspace_status,
    shutdown_service, ServiceFamily,
};

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
enum WorkspaceAction {
    Start { command: Vec<String> },
    Shutdown,
    Attach,
    Status,
}

/// Start, attach, stop, or inspect the HTML service without modifying another
/// language service at the same workspace root.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_html_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    scoped_workspace_action(id, root, request, ServiceFamily::Html)
}

/// Manage the stylesheet service shared by CSS, SCSS and LESS at a root.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_stylesheet_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    scoped_workspace_action(id, root, request, ServiceFamily::Stylesheet)
}

/// Manage the JSON and JSONC language service at a workspace root.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_json_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    scoped_workspace_action(id, root, request, ServiceFamily::Json)
}

/// Manage the Markdown language service at a workspace root.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_markdown_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    scoped_workspace_action(id, root, request, ServiceFamily::Markdown)
}

/// Manage the built-in PHP language service at a workspace root.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_php_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    scoped_workspace_action(id, root, request, ServiceFamily::Php)
}

pub(super) unsafe fn scoped_workspace_action(
    id: u64,
    root: *const c_char,
    request: *const c_char,
    family: ServiceFamily,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let root = match read_c_str(root) {
            Ok(root) => root,
            Err(error) => return error,
        };
        let request = match read_c_str(request) {
            Ok(request) => request,
            Err(error) => return error,
        };
        let Ok(action) = serde_json::from_str::<WorkspaceAction>(request) else {
            return err_json(
                "InvalidArgument",
                json!("Invalid language service workspace action"),
            );
        };
        match action {
            WorkspaceAction::Start { command } => {
                if registry_lock().version_of(id).is_none() {
                    return to_c_ptr(json!({"ok": true, "attached": false}).to_string());
                }
                match attach_lsp_for_workspace(id, root, &command, family) {
                    Ok(attached) => to_c_ptr(json!({"ok": true, "attached": attached}).to_string()),
                    Err(error) => err_json("SpawnFailed", json!(error)),
                }
            }
            WorkspaceAction::Shutdown => match shutdown_service(root, family) {
                Ok(stopped) => to_c_ptr(json!({"ok": true, "stopped": stopped}).to_string()),
                Err(error) => err_json("ShutdownFailed", json!(error)),
            },
            WorkspaceAction::Attach => {
                let attached = attach_running_lsp_for_workspace(id, root, family);
                to_c_ptr(json!({"ok": true, "attached": attached}).to_string())
            }
            WorkspaceAction::Status => {
                let service = lsp_workspace_status(root, family);
                to_c_ptr(json!({"ok": true, "service": service}).to_string())
            }
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in scoped language service workspace action"),
        )
    })
}

/// # Safety
/// Settings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_html_configure(id: u64, settings: *const c_char) -> *mut c_char {
    configure_scoped_document(id, settings, "html")
}

/// # Safety
/// Settings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_stylesheet_configure(
    id: u64,
    settings: *const c_char,
) -> *mut c_char {
    configure_scoped_document(id, settings, "stylesheet")
}

/// # Safety
/// Settings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_json_configure(id: u64, settings: *const c_char) -> *mut c_char {
    configure_scoped_document(id, settings, "json")
}

/// # Safety
/// Settings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_markdown_configure(
    id: u64,
    settings: *const c_char,
) -> *mut c_char {
    configure_scoped_document(id, settings, "markdown")
}

/// # Safety
/// Settings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_php_configure(id: u64, settings: *const c_char) -> *mut c_char {
    configure_scoped_document(id, settings, "php")
}

unsafe fn configure_scoped_document(
    id: u64,
    settings: *const c_char,
    section: &str,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        // The JSON profile schema can contain the complete desktop setting catalog.
        let maximum_bytes = if section == "json" {
            2 * 1024 * 1024
        } else {
            64 * 1024
        };
        let settings = match read_c_str(settings) {
            Ok(settings) if settings.len() <= maximum_bytes => settings,
            Ok(_) => {
                return err_json(
                    "InvalidArgument",
                    json!("Language service settings are too large"),
                )
            }
            Err(error) => return error,
        };
        let Ok(settings @ serde_json::Value::Object(_)) = serde_json::from_str(settings) else {
            return err_json(
                "InvalidArgument",
                json!("Invalid language service settings"),
            );
        };
        let (uri, server) = {
            let registry = registry_lock();
            let (Some(uri), Some(server)) = (registry.uri_of(id), registry.lsp_of(id)) else {
                return err_json("NoLsp", json!({"id": id}));
            };
            (uri, server)
        };
        match server.configure_document_language(&uri, section, settings) {
            Ok(()) => to_c_ptr(json!({"ok": true}).to_string()),
            Err(error) => err_json("SendFailed", json!(error)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in configure_scoped_document")))
}

/// Runs off the UI isolate. The captured document and service generation
/// must still match when the server returns link ranges.
#[no_mangle]
pub extern "C" fn alula_lsp_document_links(id: u64, version: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let stale = || to_c_ptr(json!({"ok": true, "links": null}).to_string());
        let (uri, server, generation) = {
            let registry = registry_lock();
            if registry.version_of(id) != Some(version) {
                return stale();
            }
            let (Some(uri), Some(server), Some(generation)) = (
                registry.uri_of(id),
                registry.lsp_of(id),
                registry.language_generation(id),
            ) else {
                return stale();
            };
            (uri, server, generation)
        };
        let links = server.document_link_offsets(&uri, 1500);
        let registry = registry_lock();
        if registry.version_of(id) != Some(version)
            || registry.language_generation(id) != Some(generation)
        {
            return stale();
        }
        match links {
            Ok(links) => to_c_ptr(json!({"ok": true, "links": links}).to_string()),
            Err(error) => err_json("DocumentLinksFailed", json!(error)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_document_links")))
}

/// Read paired-name ranges or a closing-tag insertion off the UI isolate.
#[no_mangle]
pub extern "C" fn alula_lsp_html_editing(
    id: u64,
    version: u64,
    offset: usize,
    operation: u8,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let unavailable = || to_c_ptr(json!({"ok":true,"result":null}).to_string());
        let (uri, server, buffer, generation) = {
            let registry = registry_lock();
            if registry.version_of(id) != Some(version) {
                return unavailable();
            }
            let (Some(uri), Some(server), Some(buffer), Some(generation)) = (
                registry.uri_of(id),
                registry.lsp_of(id),
                registry.text_buffer(id),
                registry.language_generation(id),
            ) else {
                return unavailable();
            };
            (uri, server, buffer.clone(), generation)
        };
        let response = match operation {
            0 => server.html_linked_editing(&uri, &buffer, offset),
            1 => server.html_closing_tag(&uri, &buffer, offset),
            _ => return err_json("InvalidArgument", json!("Unknown HTML editing operation")),
        };
        let registry = registry_lock();
        if registry.version_of(id) != Some(version)
            || registry.language_generation(id) != Some(generation)
        {
            return unavailable();
        }
        match response {
            Ok(result) => to_c_ptr(json!({"ok":true,"result":result}).to_string()),
            Err(error) => err_json("HtmlEditingFailed", json!(error)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_html_editing")))
}
