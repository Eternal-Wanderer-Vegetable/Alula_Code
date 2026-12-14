use crate::DocRegistry;
use editor_buffer::{TextBuffer, TextOp};
use editor_lsp::{WorkspaceMarkerPublication, WorkspaceMarkerSource};
use editor_tsserver::{ScriptKind, TsServer, TypeAcquisitionOptions};
use std::collections::BTreeMap;
use std::ops::Deref;
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock, Weak};

const MAX_WORKSPACES: usize = 64;
const MAX_OPEN_DOCUMENTS: usize = 128;
const MAX_MIRROR_UTF16: usize = 256 * 1024;

type WorkspaceServices = BTreeMap<(u64, String), Weak<TsWorkspace>>;
static SERVICES: OnceLock<Mutex<WorkspaceServices>> = OnceLock::new();

pub(crate) struct TsWorkspace {
    pub(crate) root: String,
    pub(crate) server: Arc<TsServer>,
    pub(crate) markers: WorkspaceMarkerSource,
    diagnostic_epoch: Mutex<u64>,
    leases: AtomicUsize,
}

impl TsWorkspace {
    pub(crate) fn invalidate_diagnostics(&self, clear: bool) -> u64 {
        let mut epoch = self
            .diagnostic_epoch
            .lock()
            .unwrap_or_else(|error| error.into_inner());
        *epoch += 1;
        if clear {
            self.markers.clear();
        }
        *epoch
    }

    pub(crate) fn diagnostic_ticket_is_current(&self, epoch: u64) -> bool {
        self.diagnostic_epoch
            .lock()
            .is_ok_and(|current| *current == epoch && self.server.is_alive())
    }

    pub(crate) fn publish_diagnostics(
        &self,
        epoch: u64,
        publications: Vec<WorkspaceMarkerPublication>,
    ) -> Result<bool, &'static str> {
        let current = self
            .diagnostic_epoch
            .lock()
            .map_err(|_| "TypeScript diagnostic epoch is unavailable")?;
        if *current != epoch || !self.server.is_alive() {
            return Ok(false);
        }
        self.markers.replace(publications)?;
        Ok(true)
    }

    fn forget_markers(&self, file: &str) {
        self.invalidate_diagnostics(false);
        if let Ok(uri) = crate::typescript_diagnostics::marker_uri(file) {
            self.markers.discard(&uri);
        }
    }
}

// A pending attach and an attached document both keep the service alive.
// Diagnostic readers hold the workspace Arc without extending service life.
pub(crate) struct TsWorkspaceLease(Arc<TsWorkspace>);

impl Deref for TsWorkspaceLease {
    type Target = Arc<TsWorkspace>;

    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl Drop for TsWorkspaceLease {
    fn drop(&mut self) {
        if self.leases.fetch_sub(1, Ordering::AcqRel) == 1 {
            self.server.shutdown();
        }
    }
}

pub(crate) struct TsDocument {
    pub(crate) workspace: TsWorkspaceLease,
    pub(crate) file: String,
    kind: ScriptKind,
}

impl TsDocument {
    pub(crate) fn change(
        &self,
        before: &TextBuffer,
        after: &TextBuffer,
        operations: &[TextOp],
    ) -> Result<(), String> {
        self.workspace.invalidate_diagnostics(false);
        self.workspace
            .server
            .change(&self.file, self.kind, before, after, operations)
    }
}

impl Drop for TsDocument {
    fn drop(&mut self) {
        let _ = self.workspace.server.close(&self.file);
        self.workspace.forget_markers(&self.file);
    }
}

pub(crate) fn server_for_workspace(
    owner: u64,
    root: &str,
    file: &str,
    runtime: &Path,
    sdk: Option<&Path>,
    type_acquisition: TypeAcquisitionOptions,
) -> Result<TsWorkspaceLease, String> {
    if owner == 0
        || !runtime.is_absolute()
        || !Path::new(root).is_absolute()
        || !crate::typescript_diagnostics::within_root(file, root)
    {
        return Err("the TypeScript document and runtime must be in their configured roots".into());
    }
    let mut services = SERVICES
        .get_or_init(Mutex::default)
        .lock()
        .map_err(|_| "TypeScript service registry unavailable")?;
    let key = (owner, root.to_owned());
    if let Some(workspace) = services.get(&key).and_then(Weak::upgrade) {
        if workspace.server.is_alive() {
            let mut leases = workspace.leases.load(Ordering::Acquire);
            while leases != 0 {
                match workspace.leases.compare_exchange_weak(
                    leases,
                    leases + 1,
                    Ordering::AcqRel,
                    Ordering::Acquire,
                ) {
                    Ok(_) => {
                        let lease = TsWorkspaceLease(workspace);
                        if lease.server.sdk_directory() != sdk {
                            return Err(
                                "close the current TypeScript SDK session before switching".into(),
                            );
                        }
                        if lease.server.type_acquisition() != &type_acquisition {
                            return Err("close the TypeScript service before changing automatic type acquisition".into());
                        }
                        return Ok(lease);
                    }
                    Err(current) => leases = current,
                }
            }
        }
        workspace.server.shutdown();
    }
    services.retain(|_, service| {
        service
            .upgrade()
            .is_some_and(|workspace| workspace.server.is_alive())
    });
    if services.len() >= MAX_WORKSPACES {
        return Err("TypeScript workspace capacity reached".into());
    }
    let workspace = Arc::new(TsWorkspace {
        root: root.to_owned(),
        server: Arc::new(TsServer::spawn(runtime, root, sdk, type_acquisition)?),
        markers: WorkspaceMarkerSource::default(),
        diagnostic_epoch: Mutex::new(0),
        leases: AtomicUsize::new(1),
    });
    services.insert(key, Arc::downgrade(&workspace));
    Ok(TsWorkspaceLease(workspace))
}

impl DocRegistry {
    pub(crate) fn can_attach_typescript(&self, id: u64) -> bool {
        self.docs
            .get(&id)
            .is_some_and(|buffer| buffer.len_utf16() <= MAX_MIRROR_UTF16)
    }

    pub(crate) fn attach_typescript(
        &mut self,
        id: u64,
        workspace: TsWorkspaceLease,
        file: String,
        kind: ScriptKind,
    ) -> Result<(), String> {
        let buffer = self.docs.get(&id).ok_or("unknown TypeScript document")?;
        if self.typescript.get(&id).is_some_and(|existing| {
            Arc::ptr_eq(&existing.workspace, &workspace)
                && existing.file == file
                && existing.kind == kind
        }) {
            return Ok(());
        }
        if self
            .typescript
            .iter()
            .filter(|(other, item)| **other != id && Arc::ptr_eq(&item.workspace, &workspace))
            .count()
            >= MAX_OPEN_DOCUMENTS
        {
            return Err("TypeScript open document capacity reached".into());
        }
        self.typescript.remove(&id);
        workspace.server.open(&file, kind, buffer)?;
        workspace.forget_markers(&file);
        self.typescript.insert(
            id,
            TsDocument {
                workspace,
                file,
                kind,
            },
        );
        Ok(())
    }

    pub(crate) fn typescript_document(&self, id: u64) -> Option<&TsDocument> {
        self.typescript.get(&id)
    }

    pub(crate) fn typescript_workspace_documents(
        &self,
        workspace: &Arc<TsWorkspace>,
    ) -> Vec<(u64, String, u64)> {
        self.typescript
            .iter()
            .filter(|(_, document)| Arc::ptr_eq(&document.workspace, workspace))
            .filter_map(|(id, document)| Some((*id, document.file.clone(), self.version_of(*id)?)))
            .collect()
    }

    pub(crate) fn detach_typescript(&mut self, id: u64) -> bool {
        self.typescript.remove(&id).is_some()
    }
}
