//! Off-isolate PHP lint with window-scoped markers and cancellable process ownership.

use std::collections::HashMap;
use std::ffi::c_char;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::Duration;

use editor_buffer::MAX_READ_RANGE_UTF16;
use editor_lsp::{Diagnostic, WorkspaceMarkerSource};
use serde::Deserialize;
use serde_json::{json, Value};

use super::{err_json, read_c_str, registry_lock, to_c_ptr};
use crate::{php_validation, DocRegistry};

const MAX_OWNERS: usize = 64;
const MAX_BUFFER_UTF16: usize = 1024 * 1024;
const VALIDATION_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Default)]
struct Owner {
    markers: Arc<WorkspaceMarkerSource>,
    active: Mutex<Option<Ticket>>,
    running: AtomicBool,
}

struct Ticket {
    id: u64,
    cancelled: Arc<AtomicBool>,
}

impl Owner {
    fn active(&self) -> MutexGuard<'_, Option<Ticket>> {
        self.active
            .lock()
            .unwrap_or_else(|error| error.into_inner())
    }

    fn cancel(&self) {
        if let Some(ticket) = self.active().take() {
            ticket.cancelled.store(true, Ordering::Release);
        }
    }
}

type Owners = HashMap<u64, Arc<Owner>>;

fn owners() -> MutexGuard<'static, Owners> {
    static OWNERS: OnceLock<Mutex<Owners>> = OnceLock::new();
    OWNERS
        .get_or_init(Mutex::default)
        .lock()
        .unwrap_or_else(|error| error.into_inner())
}

pub(super) fn marker_sources(id: u64, others: &[u64]) -> Vec<Arc<WorkspaceMarkerSource>> {
    let owners = owners();
    std::iter::once(&id)
        .chain(others.iter().take(MAX_OWNERS))
        .filter_map(|id| owners.get(id))
        .map(|owner| Arc::clone(&owner.markers))
        .collect()
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
enum Request {
    Open,
    Close,
    Begin { ticket: u64 },
    Cancel,
    Discard { uri: String },
    Run(LintRequest),
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LintRequest {
    ticket: u64,
    doc: u64,
    version: u64,
    file: PathBuf,
    uri: String,
    root: Option<PathBuf>,
    executable: Option<PathBuf>,
    on_type: bool,
}

fn cancelled() -> Value {
    json!({ "ok": true, "status": "cancelled" })
}

fn read_buffer(registry: &DocRegistry, doc: u64) -> Result<String, &'static str> {
    let mut text = String::new();
    let mut offset = 0;
    loop {
        let Some(Ok(chunk)) = registry.read_range(doc, offset, MAX_READ_RANGE_UTF16) else {
            return Err("cancelled");
        };
        if chunk.total_utf16_length > MAX_BUFFER_UTF16 {
            return Err("bufferTooLarge");
        }
        text.push_str(&chunk.text);
        offset = chunk.end_utf16;
        if offset == chunk.total_utf16_length {
            return Ok(text);
        }
    }
}

fn lint(owner: &Owner, request: LintRequest) -> Value {
    let cancellation = {
        let active = owner.active();
        let Some(ticket) = active.as_ref().filter(|ticket| ticket.id == request.ticket) else {
            return cancelled();
        };
        Arc::clone(&ticket.cancelled)
    };
    if owner.running.swap(true, Ordering::AcqRel) {
        return json!({ "ok": true, "status": "busy" });
    }
    struct Running<'a>(&'a AtomicBool);
    impl Drop for Running<'_> {
        fn drop(&mut self) {
            self.0.store(false, Ordering::Release);
        }
    }
    let _running = Running(&owner.running);

    if !request.file.is_absolute()
        || request
            .root
            .as_deref()
            .is_some_and(|root| !root.is_absolute())
        || !request.uri.starts_with("file:")
    {
        return json!({ "ok": true, "status": "commandFailed" });
    }
    let buffer = {
        let registry = registry_lock();
        if registry.version_of(request.doc) != Some(request.version) {
            return cancelled();
        }
        if request.on_type {
            match read_buffer(&registry, request.doc) {
                Ok(text) => Some(text),
                Err(status) => return json!({ "ok": true, "status": status }),
            }
        } else {
            None
        }
    };
    let lint = php_validation::validate(
        request
            .executable
            .as_deref()
            .filter(|path| *path != Path::new("")),
        request.root.as_deref(),
        &request.file,
        buffer,
        &cancellation,
        VALIDATION_TIMEOUT,
    );

    let mut active = owner.active();
    if active.as_ref().is_none_or(|ticket| {
        ticket.id != request.ticket || !Arc::ptr_eq(&ticket.cancelled, &cancellation)
    }) {
        return cancelled();
    }
    *active = None;
    let registry = registry_lock();
    let Ok(version) = i64::try_from(request.version) else {
        return cancelled();
    };
    if registry.version_of(request.doc) != Some(request.version) {
        return cancelled();
    }

    let errors = match lint {
        Ok(errors) => errors,
        Err(failure) => return json!({ "ok": true, "status": failure.tag() }),
    };
    let markers = errors
        .into_iter()
        .filter_map(|error| {
            let offset = registry.line_offset_utf16(request.doc, error.line)?.ok()?;
            let boundary = registry
                .line_boundary_utf16(request.doc, offset.offset_utf16)?
                .ok()?;
            let line = error.line as u64;
            let mut diagnostic = Diagnostic::workspace_marker(
                1,
                (line, 0),
                (line, (boundary.end_utf16 - boundary.start_utf16) as u64),
                error.message,
            );
            diagnostic.source = Some("php".into());
            diagnostic.document_version = Some(version);
            Some(diagnostic)
        })
        .collect();
    owner.markers.publish(&request.uri, markers);
    json!({ "ok": true, "status": "published" })
}

fn control(id: u64, request: Request) -> Result<Value, &'static str> {
    let ok = json!({ "ok": true });
    match request {
        Request::Open => {
            let mut owners = owners();
            if owners.len() >= MAX_OWNERS && !owners.contains_key(&id) {
                return Err("PHP lint owner limit");
            }
            owners.entry(id).or_default();
            return Ok(ok);
        }
        Request::Close => {
            if let Some(owner) = owners().remove(&id) {
                owner.cancel();
            }
            return Ok(ok);
        }
        _ => {}
    }
    let Some(owner) = owners().get(&id).cloned() else {
        return Ok(cancelled());
    };
    match request {
        Request::Begin { ticket } => {
            owner.cancel();
            *owner.active() = Some(Ticket {
                id: ticket,
                cancelled: Arc::new(AtomicBool::new(false)),
            });
        }
        Request::Cancel => owner.cancel(),
        Request::Discard { uri } => owner.markers.discard(&uri),
        Request::Run(request) => return Ok(lint(&owner, request)),
        Request::Open | Request::Close => unreachable!(),
    }
    Ok(ok)
}

/// Control the PHP lint owner. The run action waits for the supervised child and
/// must be called off the UI isolate. Other actions do not wait for the child.
///
/// # Safety
/// `request` must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_php_lint(id: u64, request: *const c_char) -> *mut c_char {
    std::panic::catch_unwind(|| {
        let input = match read_c_str(request) {
            Ok(input) => input,
            Err(error) => return error,
        };
        let request = match serde_json::from_str(input) {
            Ok(request) => request,
            Err(error) => return err_json("ParseError", json!(error.to_string())),
        };
        match control(id, request) {
            Ok(reply) => to_c_ptr(reply.to_string()),
            Err(error) => err_json("PhpLint", json!(error)),
        }
    })
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_php_lint")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn buffer_snapshot_joins_utf16_chunks_without_splitting_a_surrogate_pair() {
        let mut registry = DocRegistry::new();
        let source = format!("{}😀\r\n<?php echo ;", "x".repeat(MAX_READ_RANGE_UTF16 - 1));
        registry.open(1, &source);
        assert_eq!(read_buffer(&registry, 1).unwrap(), source);
        registry.open(2, &"x".repeat(MAX_BUFFER_UTF16 + 1));
        assert_eq!(read_buffer(&registry, 2), Err("bufferTooLarge"));
    }

    #[test]
    fn retired_owner_and_replaced_tickets_cannot_start_a_lint() {
        const OWNER: u64 = 453_903;
        const DOC: u64 = 453_904;
        let scratch = tempfile::tempdir().unwrap();
        let root = scratch.path().to_owned();
        let file = root.join("broken.php");
        let uri = editor_lsp::path_to_uri(file.to_str().unwrap()).unwrap();
        let version = registry_lock().open(DOC, "<?php echo ;");
        let run = |ticket| {
            Request::Run(LintRequest {
                ticket,
                doc: DOC,
                version,
                file: file.clone(),
                uri: uri.clone(),
                root: Some(root.clone()),
                executable: Some(root.join("does-not-exist.exe")),
                on_type: true,
            })
        };

        control(OWNER, Request::Open).unwrap();
        assert_eq!(marker_sources(0, &[OWNER]).len(), 1);
        control(OWNER, Request::Begin { ticket: 1 }).unwrap();
        let previous = owners().get(&OWNER).cloned().unwrap();
        let first = Arc::clone(&previous.active().as_ref().unwrap().cancelled);
        control(OWNER, Request::Begin { ticket: 2 }).unwrap();
        assert!(first.load(Ordering::Acquire));
        assert_eq!(control(OWNER, run(1)).unwrap()["status"], "cancelled");

        control(OWNER, Request::Cancel).unwrap();
        assert_eq!(control(OWNER, run(2)).unwrap()["status"], "cancelled");
        control(OWNER, Request::Begin { ticket: 3 }).unwrap();
        assert_eq!(
            control(OWNER, run(3)).unwrap()["status"],
            "invalidExecutable"
        );

        control(OWNER, Request::Begin { ticket: 4 }).unwrap();
        control(OWNER, Request::Close).unwrap();
        assert!(marker_sources(0, &[OWNER]).is_empty());
        // Work already dispatched to a worker may still hold the old owner.
        assert_eq!(
            lint(
                &previous,
                match run(4) {
                    Request::Run(request) => request,
                    _ => unreachable!(),
                }
            )["status"],
            "cancelled"
        );
        assert_eq!(control(OWNER, run(4)).unwrap()["status"], "cancelled");
        registry_lock().close(DOC);
    }
}
