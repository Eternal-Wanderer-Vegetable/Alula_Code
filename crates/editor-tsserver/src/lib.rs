//! Native TypeScript server protocol over newline JSON requests and framed replies.

use std::collections::{BTreeMap, VecDeque};
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex, MutexGuard, OnceLock, Weak};
use std::time::{Duration, Instant};

use editor_buffer::{PositionEncoding, TextBuffer, TextOp};
use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor, SupervisedChild};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

const RUNTIME_LOCK: &str = include_str!("../../../scripts/tsserver-runtime.lock.json");
const MAX_DOCUMENT_UTF16: usize = 256 * 1024;
const MAX_FRAME_BYTES: usize = 2 * 1024 * 1024;
const MAX_QUEUE: usize = 16;
const MAX_PENDING: usize = 32;
const MAX_TRACE: usize = 128;
const MAX_EVENT_BYTES: usize = 1024 * 1024;
const MAX_CONFIGURATION_EVENTS: usize = 32;
const MAX_CONFIGURATION_EVENT_BYTES: usize = 256 * 1024;
const MAX_EXIT_SUBSCRIPTIONS: usize = 8;
const MAX_HEADER_BYTES: u64 = 8192;
const MAX_REQUEST_AGE: Duration = Duration::from_secs(12);
const START_TIMEOUT: Duration = Duration::from_secs(5);
const MAX_SDK_METADATA_BYTES: u64 = 64 * 1024;
static NEXT_GENERATION: AtomicU64 = AtomicU64::new(1);
static NEXT_SUBSCRIPTION: AtomicU64 = AtomicU64::new(1);

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, Serialize)]
pub enum OrganizeImportsMode {
    All,
    SortAndCombine,
    RemoveUnused,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ScriptKind {
    JavaScript,
    JavaScriptReact,
    TypeScript,
    TypeScriptReact,
}

impl ScriptKind {
    pub fn for_language(language: &str) -> Option<Self> {
        Some(match language {
            "javascript" => Self::JavaScript,
            "javascriptreact" => Self::JavaScriptReact,
            "typescript" => Self::TypeScript,
            "typescriptreact" => Self::TypeScriptReact,
            _ => return None,
        })
    }

    fn as_protocol_name(self) -> &'static str {
        match self {
            Self::JavaScript => "JS",
            Self::JavaScriptReact => "JSX",
            Self::TypeScript => "TS",
            Self::TypeScriptReact => "TSX",
        }
    }
}

#[derive(Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub enum RequestState {
    Pending,
    Completed { response: Value },
    Cancelled,
    Stale,
    Disconnected,
}

struct Frame {
    request: Option<u64>,
    bytes: Vec<u8>,
}

struct Pending {
    scope: Option<(u64, u64)>,
    deadline: Instant,
    response: Option<Value>,
    cancelled: bool,
}

#[derive(Default)]
struct Protocol {
    seq: u64,
    pending: BTreeMap<u64, Pending>,
    trace: VecDeque<Value>,
    events: VecDeque<(usize, Value)>,
    event_bytes: usize,
    configuration_events: VecDeque<(usize, Value)>,
    configuration_event_bytes: usize,
}

impl Protocol {
    fn record(&mut self, item: Value) {
        if self.trace.len() == MAX_TRACE {
            self.trace.pop_front();
        }
        self.trace.push_back(item);
    }

    fn push_event(&mut self, event: Value, length: usize) {
        if length > MAX_EVENT_BYTES {
            return;
        }
        if event["event"] == "configFileDiag" {
            self.remember_configuration_event(&event["body"], length);
        }
        while self.events.len() >= MAX_TRACE || self.event_bytes + length > MAX_EVENT_BYTES {
            if let Some((bytes, _)) = self.events.pop_front() {
                self.event_bytes -= bytes;
            }
        }
        self.events.push_back((length, event));
        self.event_bytes += length;
    }

    fn remember_configuration_event(&mut self, body: &Value, length: usize) {
        let Some(path) = body["configFile"].as_str() else {
            return;
        };
        if let Some(index) = self
            .configuration_events
            .iter()
            .position(|(_, event)| event["configFile"] == path)
        {
            let (old, _) = self.configuration_events.remove(index).unwrap();
            self.configuration_event_bytes -= old;
        }
        if length > MAX_CONFIGURATION_EVENT_BYTES {
            return;
        }
        while self.configuration_events.len() >= MAX_CONFIGURATION_EVENTS
            || self.configuration_event_bytes + length > MAX_CONFIGURATION_EVENT_BYTES
        {
            let (old, _) = self.configuration_events.pop_front().unwrap();
            self.configuration_event_bytes -= old;
        }
        self.configuration_events.push_back((length, body.clone()));
        self.configuration_event_bytes += length;
    }
}

struct ServerCallbacks {
    exit: extern "C" fn(),
    typings: Option<extern "C" fn()>,
}

struct Shared {
    protocol: Mutex<Protocol>,
    alive: AtomicBool,
    cancellation: PathBuf,
    exit_subscriptions: Mutex<BTreeMap<u64, ServerCallbacks>>,
}

impl Shared {
    fn lock(&self) -> MutexGuard<'_, Protocol> {
        self.protocol
            .lock()
            .unwrap_or_else(|error| error.into_inner())
    }

    fn cancellation_path(&self, seq: u64) -> PathBuf {
        self.cancellation.join(format!("request-{seq}"))
    }

    fn clear_request(&self, protocol: &mut Protocol, seq: u64) {
        if protocol
            .pending
            .remove(&seq)
            .is_some_and(|item| item.cancelled)
        {
            let _ = fs::remove_file(self.cancellation_path(seq));
        }
    }

    fn expire(&self, protocol: &mut Protocol) {
        let now = Instant::now();
        let expired: Vec<_> = protocol
            .pending
            .iter()
            .filter_map(|(seq, item)| (item.deadline <= now).then_some(*seq))
            .collect();
        for seq in expired {
            self.clear_request(protocol, seq);
        }
    }

    fn disconnect(&self) {
        if self.alive.swap(false, Ordering::AcqRel) {
            self.lock().record(json!({"type":"disconnected"}));
            if let Ok(subscriptions) = self.exit_subscriptions.lock() {
                for callbacks in subscriptions.values() {
                    (callbacks.exit)();
                }
            }
        }
    }

    fn notify_typings_changed(&self) {
        if let Ok(subscriptions) = self.exit_subscriptions.lock() {
            for callback in subscriptions
                .values()
                .filter_map(|callbacks| callbacks.typings)
            {
                callback();
            }
        }
    }
}

pub struct TsExitSubscription {
    shared: Weak<Shared>,
    id: u64,
}

impl Drop for TsExitSubscription {
    fn drop(&mut self) {
        if let Some(shared) = self.shared.upgrade() {
            if let Ok(mut subscriptions) = shared.exit_subscriptions.lock() {
                subscriptions.remove(&self.id);
            }
        }
    }
}

#[derive(Clone, Default, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TypeAcquisitionOptions {
    pub enabled: bool,
    pub npm_path: Option<PathBuf>,
}

impl TypeAcquisitionOptions {
    fn configure(&self, command: &mut Command) -> bool {
        let npm_command = self.npm_path.as_deref().and_then(quoted_npm_command);
        if !self.enabled || (self.npm_path.is_some() && npm_command.is_none()) {
            command.arg("--disableAutomaticTypingAcquisition");
            return false;
        }
        command.arg("--validateDefaultNpmLocation");
        if let Some(npm_command) = npm_command {
            command.arg("--npmLocation").arg(npm_command);
        }
        true
    }
}

// The upstream types installer uses a shell command for npm. Supply one
// absolute, quoted executable path, with shell expansion disabled.
fn quoted_npm_command(path: &Path) -> Option<String> {
    let value = path.to_str()?;
    if !path.is_absolute()
        || value
            .chars()
            .any(|character| character.is_control() || character == '"')
    {
        return None;
    }
    if cfg!(windows) {
        if value.contains(['%', '!']) {
            return None;
        }
        return Some(format!(r#""{value}""#));
    }
    let escaped = value
        .replace('\\', "\\\\")
        .replace('$', "\\$")
        .replace('`', "\\`");
    Some(format!(r#""{escaped}""#))
}

pub struct TsServer {
    generation: u64,
    root: String,
    version: String,
    sdk_directory: Option<PathBuf>,
    type_acquisition: TypeAcquisitionOptions,
    type_acquisition_enabled: bool,
    script: PathBuf,
    protocol_version: OnceLock<Result<(), String>>,
    child: Mutex<SupervisedChild>,
    writer: mpsc::SyncSender<Frame>,
    shared: Arc<Shared>,
    _cancellation_directory: tempfile::TempDir,
}

impl TsServer {
    pub fn spawn(
        runtime: &Path,
        root: &str,
        sdk: Option<&Path>,
        type_acquisition: TypeAcquisitionOptions,
    ) -> Result<Self, String> {
        let node = runtime.join(if cfg!(windows) { "node.exe" } else { "node" });
        let bundled_sdk = runtime.join("typescript").join("lib");
        let directory = sdk.unwrap_or(&bundled_sdk);
        let script = directory.join("tsserver.js");
        if !node.is_file() || !directory.is_absolute() || !script.is_file() {
            return Err("the TypeScript SDK or bundled Node.js is unavailable".into());
        }
        let version = sdk_version(directory)?;
        if sdk.is_none() {
            let lock: Value =
                serde_json::from_str(RUNTIME_LOCK).map_err(|error| error.to_string())?;
            if lock["typescript"]["version"].as_str() != Some(version.as_str()) {
                return Err("the bundled TypeScript runtime does not match its lock".into());
            }
        }
        let cancellation_directory = tempfile::Builder::new()
            .prefix("alula-tsserver-")
            .tempdir()
            .map_err(|error| error.to_string())?;
        let cancellation = cancellation_directory.path().join("request-");
        let cancellation_pattern = format!("{}*", cancellation.display());
        let mut command = Command::new(node);
        command
            .arg(&script)
            .args([
                "--useInferredProjectPerProjectRoot",
                "--cancellationPipeName",
                &cancellation_pattern,
            ])
            .current_dir(root)
            .env_remove("NODE_OPTIONS")
            .env_remove("NODE_PATH")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());
        let type_acquisition_enabled = type_acquisition.configure(&mut command);
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x0800_0000);
        }
        let mut child = ProcessSupervisor::global()
            .spawn(
                &mut command,
                ProcessMetadata::new(
                    "tsserver",
                    ProcessKind::LanguageServer,
                    Some(root.to_owned()),
                ),
            )
            .map_err(|error| format!("cannot start tsserver: {error}"))?;
        let stdin = child.take_stdin().ok_or("tsserver has no input pipe")?;
        let stdout = child.take_stdout().ok_or("tsserver has no output pipe")?;
        let shared = Arc::new(Shared {
            alive: AtomicBool::new(true),
            protocol: Mutex::new(Protocol::default()),
            cancellation: cancellation_directory.path().to_owned(),
            exit_subscriptions: Mutex::new(BTreeMap::new()),
        });
        let (writer, queue) = mpsc::sync_channel::<Frame>(MAX_QUEUE);
        let write_state = Arc::clone(&shared);
        std::thread::Builder::new()
            .name("tsserver-writer".into())
            .spawn(move || write_requests(stdin, queue, write_state))
            .map_err(|error| error.to_string())?;
        let read_state = Arc::clone(&shared);
        std::thread::Builder::new()
            .name("tsserver-reader".into())
            .spawn(move || {
                read_replies(BufReader::new(stdout), &read_state);
                read_state.disconnect();
            })
            .map_err(|error| error.to_string())?;
        Ok(Self {
            generation: NEXT_GENERATION.fetch_add(1, Ordering::Relaxed),
            root: root.to_owned(),
            version,
            sdk_directory: sdk.map(Path::to_path_buf),
            type_acquisition,
            type_acquisition_enabled,
            script,
            protocol_version: OnceLock::new(),
            child: Mutex::new(child),
            writer,
            shared,
            _cancellation_directory: cancellation_directory,
        })
    }

    pub fn generation(&self) -> u64 {
        self.generation
    }

    pub fn sdk_directory(&self) -> Option<&Path> {
        self.sdk_directory.as_deref()
    }

    pub fn reload_projects(&self) -> Result<(), String> {
        self.send("reloadProjects", json!({}), false, None)?;
        Ok(())
    }

    pub fn confirm_protocol_version(&self) -> Result<(), String> {
        self.protocol_version
            .get_or_init(|| {
                let seq = self.request("status", json!({}), None)?;
                let deadline = Instant::now() + START_TIMEOUT;
                loop {
                    match self.poll(seq, None) {
                        RequestState::Completed { response }
                            if response["success"] == true
                                && response["body"]["version"].as_str()
                                    == Some(self.version.as_str()) =>
                        {
                            return Ok(());
                        }
                        RequestState::Completed { .. } => {
                            return Err(
                                "tsserver reported a different or missing SDK version".into()
                            );
                        }
                        RequestState::Pending if Instant::now() < deadline => {
                            std::thread::sleep(Duration::from_millis(15));
                        }
                        RequestState::Pending => {
                            return Err(
                                "tsserver did not report its SDK version before the timeout".into(),
                            );
                        }
                        _ => return Err("tsserver exited before reporting its SDK version".into()),
                    }
                }
            })
            .clone()
    }

    pub fn is_alive(&self) -> bool {
        self.shared.alive.load(Ordering::Acquire)
    }

    /// Callbacks post an asynchronous signal and must not reenter the server.
    pub fn subscribe_to_exit(
        &self,
        exit: extern "C" fn(),
        typings: Option<extern "C" fn()>,
    ) -> Option<TsExitSubscription> {
        let mut subscriptions = self.shared.exit_subscriptions.lock().ok()?;
        if !self.is_alive() || subscriptions.len() >= MAX_EXIT_SUBSCRIPTIONS {
            return None;
        }
        let id = NEXT_SUBSCRIPTION.fetch_add(1, Ordering::Relaxed);
        subscriptions.insert(id, ServerCallbacks { exit, typings });
        Some(TsExitSubscription {
            shared: Arc::downgrade(&self.shared),
            id,
        })
    }

    pub fn type_acquisition(&self) -> &TypeAcquisitionOptions {
        &self.type_acquisition
    }

    pub fn status(&self) -> Value {
        let protocol = self.shared.lock();
        let pid = self.child.lock().ok().map(|process| process.id());
        json!({
            "root":self.root, "version":self.version, "generation":self.generation,
            "serverPath":self.script, "sdkDirectory":self.sdk_directory,
            "typeAcquisitionEnabled":self.type_acquisition_enabled,
            "typeAcquisitionInvalidNpmPath":self.type_acquisition.enabled && !self.type_acquisition_enabled,
            "pid":pid, "alive":self.is_alive(), "pending":protocol.pending.len(),
        })
    }

    pub fn trace(&self) -> Value {
        json!(self.shared.lock().trace)
    }

    pub fn take_events(&self) -> Vec<Value> {
        let mut protocol = self.shared.lock();
        protocol.event_bytes = 0;
        protocol.events.drain(..).map(|(_, event)| event).collect()
    }

    pub fn configuration_events(&self) -> Vec<Value> {
        self.shared
            .lock()
            .configuration_events
            .iter()
            .map(|(_, event)| event.clone())
            .collect()
    }

    pub fn configure_inferred_project(
        &self,
        options: serde_json::Map<String, Value>,
    ) -> Result<(), String> {
        #[cfg(windows)]
        let root = self.root.replace('\\', "/");
        #[cfg(not(windows))]
        let root = &self.root;
        self.send(
            "compilerOptionsForInferredProjects",
            json!({"options":options,"projectRootPath":root}),
            false,
            None,
        )?;
        Ok(())
    }

    fn send(
        &self,
        command: &str,
        arguments: Value,
        reply: bool,
        scope: Option<(u64, u64)>,
    ) -> Result<u64, String> {
        if !self.is_alive() {
            return Err("tsserver disconnected".into());
        }
        let mut protocol = self.shared.lock();
        self.shared.expire(&mut protocol);
        if reply && protocol.pending.len() >= MAX_PENDING {
            return Err("tsserver request capacity reached".into());
        }
        protocol.seq += 1;
        let seq = protocol.seq;
        let mut bytes = serde_json::to_vec(&json!({
            "seq":seq,"type":"request","command":command,"arguments":arguments,
        }))
        .map_err(|error| error.to_string())?;
        if bytes.len() >= MAX_FRAME_BYTES {
            return Err("tsserver request exceeds the frame budget".into());
        }
        bytes.push(b'\n');
        if reply {
            protocol.pending.insert(
                seq,
                Pending {
                    scope,
                    deadline: Instant::now() + MAX_REQUEST_AGE,
                    response: None,
                    cancelled: false,
                },
            );
        }
        match self.writer.try_send(Frame {
            request: reply.then_some(seq),
            bytes,
        }) {
            Ok(()) => {
                protocol.record(json!({"type":"request","seq":seq,"command":command}));
                Ok(seq)
            }
            Err(_) => {
                self.shared.clear_request(&mut protocol, seq);
                drop(protocol);
                if !reply {
                    // Losing a sync frame makes the mirror unsafe for further requests.
                    self.shared.disconnect();
                }
                Err("tsserver write queue unavailable".into())
            }
        }
    }

    pub fn open(&self, file: &str, kind: ScriptKind, buffer: &TextBuffer) -> Result<(), String> {
        if buffer.len_utf16() > MAX_DOCUMENT_UTF16 {
            return Err("document exceeds the tsserver mirror budget".into());
        }
        self.send(
            "open",
            json!({
                "file":file, "fileContent":buffer.text(), "scriptKindName":kind.as_protocol_name(),
                "projectRootPath":self.root,
            }),
            false,
            None,
        )?;
        Ok(())
    }

    pub fn change(
        &self,
        file: &str,
        kind: ScriptKind,
        before: &TextBuffer,
        after: &TextBuffer,
        operations: &[TextOp],
    ) -> Result<(), String> {
        if after.len_utf16() > MAX_DOCUMENT_UTF16 {
            return Err("document exceeds the tsserver mirror budget".into());
        }
        if let Some(changes) = incremental_changes(before, operations) {
            if !changes.is_empty() {
                self.send(
                    "updateOpen",
                    json!({
                        "changedFiles":[{"fileName":file,"textChanges":changes}],
                    }),
                    false,
                    None,
                )?;
            }
            return Ok(());
        }
        // A boundary inside CRLF cannot be represented by native line/column.
        self.close(file)?;
        self.open(file, kind, after)
    }

    pub fn close(&self, file: &str) -> Result<(), String> {
        self.send("close", json!({"file":file}), false, None)?;
        Ok(())
    }

    pub fn request(
        &self,
        command: &str,
        arguments: Value,
        scope: Option<(u64, u64)>,
    ) -> Result<u64, String> {
        self.send(command, arguments, true, scope)
    }

    pub fn workspace_symbols(
        &self,
        arguments: Value,
        exclude_library_symbols: bool,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        self.send(
            "configure",
            json!({"preferences":{"excludeLibrarySymbolsInNavTo":exclude_library_symbols}}),
            false,
            None,
        )?;
        self.request("navto", arguments, Some(scope))
    }

    /// Apply per-file preferences on the same protocol stream as completion.
    pub fn completion(
        &self,
        command: &str,
        arguments: Value,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        if !matches!(
            command,
            "completionInfo" | "completionEntryDetails" | "docCommentTemplate"
        ) {
            return Err("completion options require a completion request".into());
        }
        self.configure_then_request(command, arguments, configuration, scope)
    }

    pub fn organize_imports(
        &self,
        file: &str,
        mode: OrganizeImportsMode,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        self.configure_then_request(
            "organizeImports",
            json!({
                "scope": {"type":"file","args":{"file":file}},
                "mode": mode,
                "skipDestructiveCodeActions": mode == OrganizeImportsMode::SortAndCombine,
            }),
            configuration,
            scope,
        )
    }

    pub fn rename(
        &self,
        command: &str,
        arguments: Value,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        if !matches!(command, "rename" | "getEditsForFileRename") {
            return Err("rename options require a rename request".into());
        }
        self.configure_then_request(command, arguments, configuration, scope)
    }

    pub fn code_action(
        &self,
        command: &str,
        file: &str,
        mut arguments: Value,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        if !matches!(
            command,
            "getCodeFixes"
                | "getCombinedCodeFix"
                | "getApplicableRefactors"
                | "getEditsForRefactor"
        ) {
            return Err("code action options require a code action request".into());
        }
        if command == "getCombinedCodeFix" {
            arguments["scope"] = json!({"type":"file","args":{"file":file}});
        }
        self.configure_then_request(command, arguments, configuration, scope)
    }

    pub fn editor_feature(
        &self,
        command: &str,
        arguments: Value,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        if !matches!(command, "format" | "formatonkey" | "provideInlayHints") {
            return Err("editor feature options require formatting or inlay hints".into());
        }
        self.configure_then_request(command, arguments, configuration, scope)
    }

    fn configure_then_request(
        &self,
        command: &str,
        arguments: Value,
        configuration: Value,
        scope: (u64, u64),
    ) -> Result<u64, String> {
        self.send("configure", configuration, false, None)?;
        self.request(command, arguments, Some(scope))
    }

    pub fn poll(&self, seq: u64, scope: Option<(u64, u64)>) -> RequestState {
        if !self.is_alive() {
            return RequestState::Disconnected;
        }
        let mut protocol = self.shared.lock();
        self.shared.expire(&mut protocol);
        let Some(item) = protocol.pending.get_mut(&seq) else {
            return RequestState::Stale;
        };
        if item.scope != scope {
            return RequestState::Stale;
        }
        if item.cancelled {
            return RequestState::Cancelled;
        }
        if let Some(response) = item.response.take() {
            protocol.pending.remove(&seq);
            RequestState::Completed { response }
        } else {
            RequestState::Pending
        }
    }

    pub fn cancel(&self, seq: u64, scope: Option<(u64, u64)>) -> Result<bool, String> {
        let mut protocol = self.shared.lock();
        self.shared.expire(&mut protocol);
        let Some(item) = protocol.pending.get_mut(&seq) else {
            return Ok(false);
        };
        if item.scope != scope || item.cancelled {
            return Ok(false);
        }
        fs::File::create(self.shared.cancellation_path(seq)).map_err(|error| error.to_string())?;
        item.cancelled = true;
        item.response = None;
        protocol.record(json!({"type":"cancel","seq":seq}));
        Ok(true)
    }

    pub fn shutdown(&self) {
        self.shared.disconnect();
        if let Ok(mut child) = self.child.lock() {
            let _ = child.kill_tree_and_wait();
        }
    }
}

impl Drop for TsServer {
    fn drop(&mut self) {
        self.shutdown();
    }
}

fn sdk_version(directory: &Path) -> Result<String, String> {
    let package = directory
        .parent()
        .ok_or("the TypeScript SDK has no package directory")?;
    let metadata = fs::File::open(package.join("package.json"))
        .map_err(|error| format!("TypeScript SDK metadata is unavailable: {error}"))?;
    let mut bytes = Vec::new();
    metadata
        .take(MAX_SDK_METADATA_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|error| error.to_string())?;
    if bytes.len() as u64 > MAX_SDK_METADATA_BYTES {
        return Err("TypeScript SDK metadata exceeds the size budget".into());
    }
    let metadata: Value = serde_json::from_slice(&bytes).map_err(|error| error.to_string())?;
    metadata["version"]
        .as_str()
        .filter(|version| !version.is_empty() && version.len() <= 96)
        .map(str::to_owned)
        .ok_or_else(|| "missing TypeScript SDK version".into())
}

fn incremental_changes(before: &TextBuffer, operations: &[TextOp]) -> Option<Vec<Value>> {
    let mut mirror = before.clone();
    let mut changes = Vec::with_capacity(operations.len().min(1024));
    if operations.len() > 1024 {
        return None;
    }
    for operation in operations {
        let (start, end, text) = match operation {
            TextOp::Insert { offset_utf16, text } => (*offset_utf16, *offset_utf16, text.as_str()),
            TextOp::Delete {
                offset_utf16,
                len_utf16,
            } => (*offset_utf16, offset_utf16.checked_add(*len_utf16)?, ""),
        };
        let position = |offset| {
            let (line, character) = mirror.encoded_position(offset, PositionEncoding::Utf16)?;
            Some(json!({"line":line+1,"offset":character+1}))
        };
        changes.push(json!({"start":position(start)?,"end":position(end)?,"newText":text}));
        mirror.apply_ops(std::slice::from_ref(operation)).ok()?;
    }
    // updateOpen resolves the next edit against the current script and visits
    // the wire array in reverse. Preserve the editor's sequential order.
    changes.reverse();
    Some(changes)
}

fn write_requests(mut stdin: impl Write, queue: mpsc::Receiver<Frame>, shared: Arc<Shared>) {
    while let Ok(frame) = queue.recv() {
        if !shared.alive.load(Ordering::Acquire) {
            return;
        }
        if let Some(seq) = frame.request {
            let mut protocol = shared.lock();
            shared.expire(&mut protocol);
            if !protocol.pending.contains_key(&seq) {
                continue;
            }
        }
        if stdin
            .write_all(&frame.bytes)
            .and_then(|_| stdin.flush())
            .is_err()
        {
            shared.disconnect();
            return;
        }
    }
}

fn read_replies(mut reader: impl BufRead, shared: &Shared) {
    let mut line = String::new();
    loop {
        let mut length = None;
        let mut header = reader.by_ref().take(MAX_HEADER_BYTES);
        loop {
            line.clear();
            match header.read_line(&mut line) {
                Ok(0) | Err(_) => return,
                Ok(_) if !line.ends_with('\n') => return,
                Ok(_) => {}
            }
            let line = line.trim_end();
            if line.is_empty() {
                // tsserver counts one byte for its trailing newline. On
                // Windows the second byte can precede the next header.
                if length.is_none() {
                    continue;
                }
                break;
            }
            if let Some(value) = line.strip_prefix("Content-Length:") {
                length = value.trim().parse::<usize>().ok();
            }
        }
        let Some(length) = length.filter(|length| *length <= MAX_FRAME_BYTES) else {
            return;
        };
        let mut bytes = vec![0; length];
        if reader.read_exact(&mut bytes).is_err() {
            return;
        }
        let Ok(message) = serde_json::from_slice::<Value>(&bytes) else {
            continue;
        };
        let mut protocol = shared.lock();
        shared.expire(&mut protocol);
        match message["type"].as_str() {
            Some("response") => {
                let Some(seq) = message["request_seq"].as_u64() else {
                    continue;
                };
                protocol.record(json!({"type":"response","requestSeq":seq,
                    "command":message["command"],"success":message["success"]}));
                if let Some(item) = protocol.pending.get_mut(&seq) {
                    if item.cancelled {
                        shared.clear_request(&mut protocol, seq);
                    } else {
                        item.response = Some(message);
                    }
                }
            }
            Some("event") => {
                let seq = message["body"]["request_seq"].as_u64();
                protocol.record(json!({"type":"event","event":message["event"],"requestSeq":seq}));
                if message["event"] == "requestCompleted" {
                    if let Some(seq) = seq {
                        if let Some(item) = protocol.pending.get_mut(&seq) {
                            if item.cancelled {
                                shared.clear_request(&mut protocol, seq);
                            } else if item.response.is_none() {
                                item.response = Some(message.clone());
                            }
                        }
                    }
                }
                let typings_changed =
                    message["event"] == "setTypings" && message["body"]["typings"].is_array();
                protocol.push_event(message, length);
                if typings_changed {
                    drop(protocol);
                    shared.notify_typings_changed();
                }
            }
            _ => {}
        }
    }
}
