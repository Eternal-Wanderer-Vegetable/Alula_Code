use crate::DocRegistry;
use editor_buffer::{TextBuffer, TextOp};
use editor_tsserver::{ScriptKind, TsServer};
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock, Weak};

const MAX_WORKSPACES: usize = 64;
const MAX_OPEN_DOCUMENTS: usize = 128;
const MAX_MIRROR_UTF16: usize = 256 * 1024;

type WorkspaceServices = BTreeMap<(u64, String), Weak<TsServer>>;
static SERVICES: OnceLock<Mutex<WorkspaceServices>> = OnceLock::new();

pub(crate) struct TsDocument {
    pub(crate) server: Arc<TsServer>,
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
        self.server
            .change(&self.file, self.kind, before, after, operations)
    }
}

impl Drop for TsDocument {
    fn drop(&mut self) {
        let _ = self.server.close(&self.file);
    }
}

pub(crate) fn server_for_workspace(
    owner: u64,
    root: &str,
    file: &str,
    runtime: &Path,
    sdk: Option<&Path>,
) -> Result<Arc<TsServer>, String> {
    if owner == 0
        || !runtime.is_absolute()
        || !Path::new(root).is_absolute()
        || !Path::new(file).is_absolute()
        || !Path::new(file).starts_with(Path::new(root))
    {
        return Err("the TypeScript document and runtime must be in their configured roots".into());
    }
    let mut services = SERVICES
        .get_or_init(Mutex::default)
        .lock()
        .map_err(|_| "TypeScript service registry unavailable")?;
    let key = (owner, root.to_owned());
    if let Some(server) = services.get(&key).and_then(Weak::upgrade) {
        if server.is_alive() {
            if server.sdk_directory() != sdk {
                return Err("close the current TypeScript SDK session before switching".into());
            }
            return Ok(server);
        }
        server.shutdown();
    }
    services.retain(|_, service| service.upgrade().is_some_and(|server| server.is_alive()));
    if services.len() >= MAX_WORKSPACES {
        return Err("TypeScript workspace capacity reached".into());
    }
    let server = Arc::new(TsServer::spawn(runtime, root, sdk)?);
    services.insert(key, Arc::downgrade(&server));
    Ok(server)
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
        server: Arc<TsServer>,
        file: String,
        kind: ScriptKind,
    ) -> Result<(), String> {
        let buffer = self.docs.get(&id).ok_or("unknown TypeScript document")?;
        if self.typescript.get(&id).is_some_and(|existing| {
            Arc::ptr_eq(&existing.server, &server) && existing.file == file && existing.kind == kind
        }) {
            return Ok(());
        }
        if self
            .typescript
            .iter()
            .filter(|(other, item)| **other != id && Arc::ptr_eq(&item.server, &server))
            .count()
            >= MAX_OPEN_DOCUMENTS
        {
            return Err("TypeScript open document capacity reached".into());
        }
        self.typescript.remove(&id);
        server.open(&file, kind, buffer)?;
        self.typescript
            .insert(id, TsDocument { server, file, kind });
        Ok(())
    }

    pub(crate) fn typescript_document(&self, id: u64) -> Option<&TsDocument> {
        self.typescript.get(&id)
    }

    pub(crate) fn detach_typescript(&mut self, id: u64) -> bool {
        self.typescript.remove(&id).is_some()
    }
}
