//! LSP 客户端（stdio JSON-RPC）：按需启动语言服务器、维护诊断快照、转发补全请求。
//!
//! MVP 范围（docs/02 §3 的最小实现）：
//! - Initialize/initialized 握手 + 退出握手；
//! - didOpen / didChange / didClose with negotiated position encoding and sync kind;
//! - 接收 textDocument/publishDiagnostics（后台读线程，不阻塞 UI）；
//! - textDocument/definition / completion / semanticTokens（可取消异步请求）；
//! - 其余通知（$/progress、window/logMessage 等）静默忽略。

use std::collections::{BTreeMap, BTreeSet};
use std::io::{BufRead, BufReader, Read};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::{Duration, Instant};

use editor_buffer::TextBuffer;
use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor, SupervisedChild};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

mod code_actions;
pub use code_actions::MAX_CODE_ACTION_BYTES;
mod code_lens;
pub use code_lens::MAX_CODE_LENS_ITEM_BYTES;
mod completion;
pub use completion::{completion_candidates, extract_completion_labels, CompletionTrigger};
mod connection;
use connection::{Connection, MAX_REQUEST_LIFETIME};
pub use connection::{MAX_PENDING_REQUESTS, REQUEST_BACKPRESSURE};
mod diagnostic_navigation;
mod document_symbols;
mod document_sync;
mod folding_ranges;
pub use folding_ranges::MAX_FOLDING_RANGES;
mod formatting;
pub use formatting::{FormattingOptions, FormattingTarget};
mod hover;
mod semantic_tokens;
use semantic_tokens::SemanticTokenCache;
pub use semantic_tokens::{
    decode_semantic_token_words, semantic_token_payload, SemanticTokenCapabilities,
    SemanticTokenQuery,
};
mod document_colors;
mod document_highlights;
mod document_links;
mod html_editing;
mod inlay_hints;
pub use document_colors::{default_document_colors, DocumentColor};
pub use document_symbols::extract_document_symbols;
pub use hover::extract_hover;
pub use inlay_hints::MAX_INLAY_HINT_ITEM_BYTES;
mod selection_ranges;
pub use selection_ranges::MAX_SELECTION_POSITIONS;
mod signature_help;
pub use signature_help::{extract_signature_help, signature_help_context};
mod positions;
use document_sync::{DocumentProtocol, Documents};
mod hierarchy;
pub use diagnostic_navigation::{
    WorkspaceDiagnosticCandidate, WorkspaceDiagnosticCounts, WorkspaceDiagnosticCursor,
    WorkspaceDiagnosticEntry, WorkspaceDiagnosticPage, WorkspaceDiagnosticPageRequest,
    WorkspaceMarkerPublication, WorkspaceMarkerSource,
};
pub use hierarchy::{
    extract_hierarchy_entries, HierarchyDirection, HierarchyEntry, HierarchyKind,
    HierarchyPosition, HierarchyRange,
};

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(untagged)]
pub enum DiagnosticCode {
    Integer(i64),
    Text(String),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Diagnostic {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub owner: Option<u64>,
    /// LSP severity：1=Error 2=Warning 3=Information 4=Hint
    pub severity: u32,
    pub line: u64,
    pub character: u64,
    #[serde(rename = "endLine", skip_serializing_if = "Option::is_none")]
    pub end_line: Option<u64>,
    #[serde(rename = "endCharacter", skip_serializing_if = "Option::is_none")]
    pub end_character: Option<u64>,
    #[serde(rename = "documentVersion", skip_serializing_if = "Option::is_none")]
    pub document_version: Option<i64>,
    #[serde(
        default,
        rename = "workspaceConfig",
        skip_serializing_if = "Option::is_none"
    )]
    pub workspace_config: Option<bool>,
    pub message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub code: Option<DiagnosticCode>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tags: Vec<u32>,
    #[serde(
        rename = "relatedInformation",
        default,
        skip_serializing_if = "Vec::is_empty"
    )]
    pub related_information: Vec<serde_json::Value>,
    #[serde(skip)]
    action_data: Option<serde_json::Value>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SemanticTokenLegend {
    pub token_types: Vec<String>,
    pub token_modifiers: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SemanticToken {
    pub line: u32,
    pub start_character: u32,
    pub length: u32,
    pub kind: String,
}

/// Position-based navigation providers that share the definition result shape.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SymbolLocationKind {
    Declaration,
    Implementation,
    TypeDefinition,
}

/// First usable LSP definition target. `line` and `character` use LSP's
/// zero-based UTF-16 coordinates.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DefinitionLocation {
    pub uri: String,
    pub line: u64,
    pub character: u64,
}

/// An enclosing symbol range in zero-based UTF-16 coordinates.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DefinitionTargetRange {
    pub line: u64,
    pub character: u64,
    pub end_line: u64,
    pub end_character: u64,
}

/// The selection range and optional enclosing extent of a location result.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DefinitionTarget {
    pub uri: String,
    pub line: u64,
    pub character: u64,
    pub end_line: u64,
    pub end_character: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub target_range: Option<DefinitionTargetRange>,
}

pub const MAX_WORKSPACE_SYMBOL_ITEM_BYTES: usize = 8192;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WorkspaceSymbolLocation {
    pub name: String,
    pub kind: u64,
    pub uri: String,
    pub range: Option<DefinitionTargetRange>,
    pub resolve_item: Option<String>,
    pub container_name: Option<String>,
}

/// Retain URI-only symbols for providers that can resolve them. An invalid
/// range cannot be resolved as a missing one.
pub fn extract_workspace_symbols(
    value: &serde_json::Value,
    allow_unresolved: bool,
) -> Result<Vec<WorkspaceSymbolLocation>, String> {
    if value.is_null() {
        return Ok(Vec::new());
    }
    let entries = value
        .as_array()
        .ok_or("workspace symbols must be an array")?;
    if entries.len() > 2000 {
        return Err("workspace symbol result exceeds 2000 entries".into());
    }
    let mut symbols = Vec::with_capacity(entries.len());
    let mut resolve_bytes_left = 4 * 1024 * 1024usize;
    for entry in entries {
        let Some(name) = entry
            .get("name")
            .and_then(|value| value.as_str())
            .filter(|name| !name.is_empty() && name.len() <= 4096)
        else {
            continue;
        };
        let Some(kind) = entry
            .get("kind")
            .and_then(|value| value.as_u64())
            .filter(|kind| (1..=26).contains(kind))
        else {
            continue;
        };
        let Some(location) = entry.get("location") else {
            continue;
        };
        let Some(uri) = location
            .get("uri")
            .and_then(|value| value.as_str())
            .filter(|uri| !uri.is_empty() && uri.len() <= 8192)
        else {
            continue;
        };
        let (range, resolve_item) = if let Some(range) = location.get("range") {
            let coordinates = [
                range.pointer("/start/line"),
                range.pointer("/start/character"),
                range.pointer("/end/line"),
                range.pointer("/end/character"),
            ]
            .into_iter()
            .map(|value| {
                value
                    .and_then(|value| value.as_u64())
                    .filter(|value| *value <= i32::MAX as u64)
            })
            .collect::<Option<Vec<_>>>();
            let Some(coordinates) = coordinates else {
                continue;
            };
            if (coordinates[2], coordinates[3]) < (coordinates[0], coordinates[1]) {
                continue;
            }
            (
                Some(DefinitionTargetRange {
                    line: coordinates[0],
                    character: coordinates[1],
                    end_line: coordinates[2],
                    end_character: coordinates[3],
                }),
                None,
            )
        } else if allow_unresolved {
            let item = entry.to_string();
            if item.len() > MAX_WORKSPACE_SYMBOL_ITEM_BYTES {
                continue;
            }
            resolve_bytes_left = resolve_bytes_left
                .checked_sub(item.len())
                .ok_or("workspace symbol resolve items exceed the byte budget")?;
            (None, Some(item))
        } else {
            continue;
        };
        symbols.push(WorkspaceSymbolLocation {
            name: name.to_owned(),
            kind,
            uri: normalize_uri(uri),
            range,
            resolve_item,
            container_name: entry
                .get("containerName")
                .and_then(|value| value.as_str())
                .filter(|name| name.len() <= 4096)
                .map(str::to_owned),
        });
    }
    Ok(symbols)
}

fn definition_target(entry: &serde_json::Value) -> Option<DefinitionTarget> {
    let uri = entry.get("targetUri").or_else(|| entry.get("uri"))?;
    let selection = entry
        .get("targetSelectionRange")
        .or_else(|| entry.get("range"))
        .or_else(|| entry.get("targetRange"))?;
    let mut target = location_target(uri, selection)?;
    target.target_range = entry
        .get("targetRange")
        .and_then(location_range)
        .filter(|extent| {
            (extent.line, extent.character) <= (target.line, target.character)
                && (target.end_line, target.end_character)
                    <= (extent.end_line, extent.end_character)
        });
    Some(target)
}

fn location_range(range: &serde_json::Value) -> Option<DefinitionTargetRange> {
    let position = |value: &serde_json::Value| {
        let line = value.get("line")?.as_u64()?;
        let character = value.get("character")?.as_u64()?;
        (line <= i32::MAX as u64 && character <= i32::MAX as u64).then_some((line, character))
    };
    let (line, character) = position(range.get("start")?)?;
    // A start-only position still supports navigation for older providers.
    let (end_line, end_character) = range
        .get("end")
        .and_then(position)
        .filter(|end| *end >= (line, character))
        .unwrap_or((line, character));
    Some(DefinitionTargetRange {
        line,
        character,
        end_line,
        end_character,
    })
}

fn location_target(uri: &serde_json::Value, range: &serde_json::Value) -> Option<DefinitionTarget> {
    let uri = uri.as_str()?;
    if uri.is_empty() || uri.len() > 8192 {
        return None;
    }
    let selection = location_range(range)?;
    Some(DefinitionTarget {
        uri: uri.to_owned(),
        line: selection.line,
        character: selection.character,
        end_line: selection.end_line,
        end_character: selection.end_character,
        target_range: None,
    })
}

fn definition_entries(value: &serde_json::Value) -> &[serde_json::Value] {
    value
        .as_array()
        .map(Vec::as_slice)
        .unwrap_or_else(|| std::slice::from_ref(value))
}

/// Read the first usable Location or LocationLink for callers that navigate
/// to a single definition.
pub fn extract_definition_location(value: &serde_json::Value) -> Option<DefinitionLocation> {
    definition_entries(value)
        .iter()
        .find_map(definition_target)
        .map(|target| DefinitionLocation {
            uri: target.uri,
            line: target.line,
            character: target.character,
        })
}

/// Decode all definition candidates in provider order. Invalid entries do not
/// hide usable candidates, and oversize results fail as a whole.
pub fn extract_definition_targets(
    value: &serde_json::Value,
) -> Result<Vec<DefinitionTarget>, String> {
    let entries = definition_entries(value);
    if entries.len() > 2000 {
        return Err("definition result exceeds 2000 entries".into());
    }
    Ok(entries.iter().filter_map(definition_target).collect())
}

pub const MAX_REFERENCE_RESULTS: usize = 16_384;
const MAX_REFERENCE_URI_BYTES: usize = 4 * 1024 * 1024;

/// Decode the Location array returned by textDocument/references. Definition
/// links are handled by the definition decoder, since references use Location.
pub fn extract_reference_targets(
    value: &serde_json::Value,
) -> Result<Vec<DefinitionTarget>, String> {
    if value.is_null() {
        return Ok(Vec::new());
    }
    let entries = value
        .as_array()
        .ok_or("expected a reference location array")?;
    if entries.len() > MAX_REFERENCE_RESULTS {
        return Err(format!(
            "reference result exceeds {MAX_REFERENCE_RESULTS} entries"
        ));
    }
    let mut targets = Vec::with_capacity(entries.len());
    let mut uri_bytes = 0;
    for entry in entries {
        let Some(target) = entry
            .get("uri")
            .zip(entry.get("range"))
            .and_then(|(uri, range)| location_target(uri, range))
        else {
            continue;
        };
        uri_bytes += target.uri.len();
        if uri_bytes > MAX_REFERENCE_URI_BYTES {
            return Err("reference result exceeds the URI byte budget".into());
        }
        targets.push(target);
    }
    Ok(targets)
}

const LSP_REQUEST_CANCELLED: i64 = -32800;
const LSP_CONTENT_MODIFIED: i64 = -32801;
const LSP_SERVER_CANCELLED: i64 = -32802;

/// Result from a request that opts in to receiving LSP error outcomes.
pub enum LspRequestOutcome {
    Result(serde_json::Value),
    ContentModified,
    Cancelled,
}

impl LspRequestOutcome {
    fn into_value(self) -> serde_json::Value {
        match self {
            Self::Result(value) => value,
            Self::ContentModified | Self::Cancelled => serde_json::Value::Null,
        }
    }
}

type LspResponse = Result<LspRequestOutcome, String>;

struct PendingResponse {
    sender: mpsc::SyncSender<LspResponse>,
    report_server_errors: bool,
    deadline: Instant,
}

static DIAGNOSTIC_REVISIONS: AtomicU64 = AtomicU64::new(1);
const MAX_DIAGNOSTIC_RESOURCES: usize = 16_384;
const MAX_DIAGNOSTIC_CACHE_BYTES: usize = 64 * 1024 * 1024;

struct DiagnosticCache {
    by_uri: BTreeMap<String, Vec<Diagnostic>>,
    retained_bytes: usize,
    // Keep a version watermark even for an empty publication.
    versions: BTreeMap<String, i64>,
    retired: BTreeSet<String>,
    owner: u64,
    revision: u64,
    listener: Option<DiagnosticListener>,
}

struct DiagnosticListener {
    callback: extern "C" fn(),
    pending: bool,
}

impl DiagnosticCache {
    fn new() -> Self {
        let owner = DIAGNOSTIC_REVISIONS.fetch_add(1, Ordering::Relaxed);
        Self {
            by_uri: BTreeMap::new(),
            retained_bytes: 0,
            versions: BTreeMap::new(),
            retired: BTreeSet::new(),
            owner,
            revision: owner,
            listener: None,
        }
    }

    fn publish(&mut self, uri: String, version: Option<i64>, mut diagnostics: Vec<Diagnostic>) {
        if self.retired.contains(&uri) {
            return;
        }
        if version.is_some_and(|version| !self.remember_version(&uri, version)) {
            return;
        }
        let previous = self
            .by_uri
            .get(&uri)
            .map_or(0, |items| diagnostic_bytes(&uri, items));
        let retained = self.retained_bytes - previous;
        let mut incoming = uri.len();
        let count = diagnostics
            .iter()
            .take_while(|diagnostic| {
                incoming = incoming.saturating_add(diagnostic.payload_bytes());
                retained + incoming <= MAX_DIAGNOSTIC_CACHE_BYTES
            })
            .count();
        // Allocate storage only for the portion that fits the owner budget.
        diagnostics.truncate(count);
        diagnostics.shrink_to_fit();
        for diagnostic in &mut diagnostics {
            diagnostic.owner = Some(self.owner);
        }
        if diagnostics.is_empty() {
            self.discard(&uri);
        } else if self.by_uri.get(&uri) != Some(&diagnostics) {
            if self.by_uri.len() >= MAX_DIAGNOSTIC_RESOURCES && !self.by_uri.contains_key(&uri) {
                return;
            }
            let is_file = uri.starts_with("file://");
            self.retained_bytes = retained + diagnostic_bytes(&uri, &diagnostics);
            self.by_uri.insert(uri, diagnostics);
            if is_file {
                self.advance_revision();
            }
        }
    }

    fn reopen(&mut self, uri: &str) {
        self.versions.remove(uri);
        self.retired.remove(uri);
        self.discard(uri);
    }

    fn remember_version(&mut self, uri: &str, version: i64) -> bool {
        if let Some(known) = self.versions.get_mut(uri) {
            if version < *known {
                return false;
            }
            *known = version;
            return true;
        }
        if self.versions.len() >= MAX_DIAGNOSTIC_RESOURCES {
            return false;
        }
        self.versions.insert(uri.to_owned(), version);
        true
    }

    fn close(&mut self, uri: &str, version: i64) {
        self.remember_version(uri, version);
        if self.by_uri.get(uri).is_some_and(|items| {
            items
                .first()
                .and_then(|diagnostic| diagnostic.document_version)
                .is_some_and(|published| published < version)
        }) {
            self.discard(uri);
        }
    }

    fn retire(&mut self, uri: String) {
        self.versions.remove(&uri);
        self.discard(&uri);
        if self.retired.len() >= MAX_DIAGNOSTIC_RESOURCES {
            self.retired.pop_first();
        }
        self.retired.insert(uri);
    }

    fn disconnect(&mut self) {
        self.by_uri.clear();
        self.retained_bytes = 0;
        self.versions.clear();
        self.retired.clear();
        self.advance_revision();
    }

    fn for_code_action(&self, uri: &str, version: i64) -> impl Iterator<Item = &Diagnostic> {
        self.by_uri
            .get(uri)
            .into_iter()
            .flatten()
            .filter(move |diagnostic| {
                diagnostic
                    .document_version
                    .is_none_or(|cached| cached == version)
            })
    }

    fn discard(&mut self, uri: &str) {
        if let Some(removed) = self.by_uri.remove(uri) {
            self.retained_bytes -= diagnostic_bytes(uri, &removed);
            if uri.starts_with("file://") {
                self.advance_revision();
            }
        }
    }

    fn advance_revision(&mut self) {
        self.revision = DIAGNOSTIC_REVISIONS.fetch_add(1, Ordering::Relaxed);
        if let Some(listener) = self.listener.as_mut().filter(|listener| !listener.pending) {
            listener.pending = true;
            (listener.callback)();
        }
    }
}

impl Diagnostic {
    pub fn workspace_marker(
        severity: u32,
        start: (u64, u64),
        end: (u64, u64),
        message: String,
    ) -> Self {
        Self {
            owner: None,
            severity,
            line: start.0,
            character: start.1,
            end_line: Some(end.0),
            end_character: Some(end.1),
            document_version: None,
            workspace_config: None,
            message,
            source: None,
            code: None,
            tags: Vec::new(),
            related_information: Vec::new(),
            action_data: None,
        }
    }

    fn payload_bytes(&self) -> usize {
        let code = match &self.code {
            Some(DiagnosticCode::Text(text)) => text.len(),
            _ => 0,
        };
        std::mem::size_of::<Self>()
            + self.message.len()
            + self.source.as_deref().map_or(0, str::len)
            + code
            + self.tags.len() * std::mem::size_of::<u32>()
            + self
                .related_information
                .iter()
                .map(|item| {
                    item["message"].as_str().map_or(0, str::len)
                        + item["location"]["uri"].as_str().map_or(0, str::len)
                        + 256
                })
                .sum::<usize>()
            + self
                .action_data
                .as_ref()
                .map_or(0, |data| data.to_string().len())
    }
}

fn diagnostic_bytes(uri: &str, diagnostics: &[Diagnostic]) -> usize {
    uri.len()
        + diagnostics
            .iter()
            .map(Diagnostic::payload_bytes)
            .sum::<usize>()
}

struct Shared {
    diagnostics: Mutex<DiagnosticCache>,
    connection: Arc<Connection>,
    server_capabilities: Mutex<Option<serde_json::Value>>,
    protocol: OnceLock<DocumentProtocol>,
    documents: Mutex<Documents>,
    document_updates: Mutex<()>,
    code_lens_revision: AtomicU64,
    inlay_hint_revision: AtomicU64,
    semantic_token_revision: AtomicU64,
    semantic_token_cache: Mutex<SemanticTokenCache>,
}

impl Shared {
    fn new() -> Self {
        Shared {
            diagnostics: Mutex::new(DiagnosticCache::new()),
            connection: Arc::new(Connection::default()),
            server_capabilities: Mutex::new(None),
            protocol: OnceLock::new(),
            documents: Mutex::new(Documents::new()),
            document_updates: Mutex::new(()),
            code_lens_revision: AtomicU64::new(0),
            inlay_hint_revision: AtomicU64::new(0),
            semantic_token_revision: AtomicU64::new(0),
            semantic_token_cache: Mutex::new(SemanticTokenCache::default()),
        }
    }

    fn send(&self, value: &serde_json::Value) -> Result<(), String> {
        self.connection.send(value)
    }
}

pub struct LspServer {
    child: Mutex<SupervisedChild>,
    shared: Arc<Shared>,
    next_id: AtomicI64,
}

/// A diagnostic cache subscription that does not keep its server alive.
pub struct DiagnosticSubscription {
    shared: Weak<Shared>,
}

impl DiagnosticSubscription {
    /// Accept another signal before the caller reads the diagnostic snapshot.
    pub fn resume(&self) {
        if let Some(shared) = self.shared.upgrade() {
            let mut cache = shared
                .diagnostics
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            if let Some(listener) = cache.listener.as_mut() {
                listener.pending = false;
            }
        }
    }
}

impl Drop for DiagnosticSubscription {
    fn drop(&mut self) {
        if let Some(shared) = self.shared.upgrade() {
            // The callback is invoked under this same lock.
            shared
                .diagnostics
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .listener = None;
        }
    }
}

/// 已发送的 JSON-RPC 请求。创建与轮询均不等待服务端响应；调用方应在完成、
/// 超时或生命周期结束时显式取消，以释放 pending 项并通知语言服务器。
pub struct LspPendingRequest {
    id: i64,
    method: String,
    receiver: mpsc::Receiver<LspResponse>,
    connection: Arc<Connection>,
    completed: bool,
}

impl LspPendingRequest {
    pub fn id(&self) -> i64 {
        self.id
    }

    /// 立即检查响应；None 表示仍在等待。
    pub fn try_recv(&mut self) -> Result<Option<serde_json::Value>, String> {
        self.try_recv_outcome()
            .map(|outcome| outcome.map(LspRequestOutcome::into_value))
    }

    pub fn try_recv_outcome(&mut self) -> Result<Option<LspRequestOutcome>, String> {
        match self.receiver.try_recv() {
            Ok(response) => {
                self.completed = true;
                response.map(Some)
            }
            Err(mpsc::TryRecvError::Empty) => Ok(None),
            Err(mpsc::TryRecvError::Disconnected) => {
                self.completed = true;
                Err(format!("请求 {} 的 LSP 响应通道已关闭", self.method))
            }
        }
    }

    /// Shorten the wire deadline to the caller's absolute deadline.
    pub fn set_deadline(&self, deadline: Instant) {
        self.connection.set_deadline(self.id, deadline);
    }

    /// 同步兼容入口使用的有界等待。
    pub fn wait(&mut self, timeout_ms: u64) -> Result<serde_json::Value, String> {
        let timeout = Duration::from_millis(timeout_ms).min(MAX_REQUEST_LIFETIME);
        self.set_deadline(Instant::now() + timeout);
        match self.receiver.recv_timeout(timeout) {
            Ok(response) => {
                self.completed = true;
                response.map(LspRequestOutcome::into_value)
            }
            Err(_) => {
                let _ = self.cancel();
                Err(format!("请求 {} 响应超时（{timeout_ms}ms）", self.method))
            }
        }
    }

    /// 删除本地 pending 项并发送标准 LSP $/cancelRequest 通知。
    pub fn cancel(&mut self) -> Result<(), String> {
        if self.completed {
            return Ok(());
        }
        self.connection.cancel(self.id);
        self.completed = true;
        Ok(())
    }
}

impl Drop for LspPendingRequest {
    fn drop(&mut self) {
        let _ = self.cancel();
    }
}

/// Windows LSP servers may return a lowercase drive or an escaped colon.
pub fn normalize_uri(uri: &str) -> String {
    if cfg!(windows) {
        if let Some(rest) = uri.strip_prefix("file:///") {
            let mut chars = rest.chars();
            if let Some(drive) = chars.next().filter(char::is_ascii_alphabetic) {
                let suffix = chars.as_str();
                if let Some(path) = suffix
                    .strip_prefix(":/")
                    .or_else(|| suffix.strip_prefix("%3A/"))
                    .or_else(|| suffix.strip_prefix("%3a/"))
                {
                    return format!("file:///{}:/{path}", drive.to_ascii_lowercase());
                }
            }
        }
    }
    uri.to_string()
}

/// Formats a native filesystem path for LSP without resolving symlinks.
pub fn path_to_uri(path: &str) -> Result<String, String> {
    let absolute = std::path::absolute(path).map_err(|error| error.to_string())?;
    let path = absolute.to_str().ok_or("本地文件路径不是 UTF-8")?;
    let windows_path;
    let (prefix, path) = if cfg!(windows) {
        windows_path = path.replace('\\', "/");
        if let Some(unc) = windows_path.strip_prefix("//?/UNC/") {
            ("file://", unc)
        } else {
            let path = windows_path.strip_prefix("//?/").unwrap_or(&windows_path);
            if let Some(unc) = path.strip_prefix("//").filter(|unc| !unc.starts_with("./")) {
                ("file://", unc)
            } else if path.as_bytes().first().is_some_and(u8::is_ascii_alphabetic)
                && path.as_bytes().get(1..3) == Some(b":/")
            {
                ("file:///", path)
            } else {
                return Err("不支持的 Windows 文件路径".into());
            }
        }
    } else {
        ("file://", path)
    };
    let drive = cfg!(windows) && prefix == "file:///";
    let mut uri = String::from(prefix);
    use std::fmt::Write as _;
    for (index, byte) in path.bytes().enumerate() {
        if drive && index == 0 {
            uri.push(byte.to_ascii_lowercase().into());
        } else if drive && index == 1
            || byte.is_ascii_alphanumeric()
            || b"/-._~!'()*".contains(&byte)
        {
            uri.push(byte.into());
        } else {
            write!(uri, "%{byte:02X}").expect("writing to String cannot fail");
        }
    }
    Ok(uri)
}

impl LspServer {
    /// 启动服务器进程并完成 Initialize/initialized 握手。
    /// `cmd[0]` 为程序，其余为参数。
    pub fn spawn(workspace_root: &str, cmd: &[String]) -> Result<Self, String> {
        Self::spawn_cancellable(workspace_root, cmd, &AtomicBool::new(false))
    }

    /// Start a supervised server and check for workspace closure throughout
    /// initialization. A failed or cancelled handshake drops the owned tree.
    pub fn spawn_cancellable(
        workspace_root: &str,
        cmd: &[String],
        cancelled: &AtomicBool,
    ) -> Result<Self, String> {
        if cancelled.load(Ordering::Acquire) {
            return Err("LSP startup cancelled".into());
        }
        if cmd.is_empty() {
            return Err("cmd 为空".into());
        }
        let root_uri = path_to_uri(workspace_root)?;
        let mut command = Command::new(&cmd[0]);
        command
            .args(&cmd[1..])
            .current_dir(workspace_root)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::inherit());
        let mut child = ProcessSupervisor::global()
            .spawn(
                &mut command,
                ProcessMetadata::new(
                    cmd[0].clone(),
                    ProcessKind::LanguageServer,
                    Some(workspace_root.to_string()),
                ),
            )
            .map_err(|e| format!("启动 {} 失败: {e}", cmd[0]))?;

        let stdin = child.take_stdin().ok_or("无法获取 stdin")?;
        let stdout = child.take_stdout().ok_or("无法获取 stdout")?;

        let server = LspServer {
            child: Mutex::new(child),
            shared: Arc::new(Shared::new()),
            next_id: AtomicI64::new(1),
        };
        server.shared.connection.start(stdin)?;
        let shared = Arc::clone(&server.shared);
        std::thread::Builder::new()
            .name("lsp-reader".into())
            .spawn(move || {
                reader_loop(stdout, Arc::clone(&shared));
                shared.connection.close();
                if let Ok(mut cache) = shared.diagnostics.lock() {
                    cache.disconnect();
                }
            })
            .map_err(|e| format!("创建读线程失败: {e}"))?;
        server.handshake(&root_uri, cancelled)?;
        Ok(server)
    }

    fn send_message(&self, value: &serde_json::Value) -> Result<(), String> {
        self.shared.send(value)
    }

    fn handshake(&self, root_uri: &str, cancelled: &AtomicBool) -> Result<(), String> {
        let id = self.next_id.fetch_add(1, Ordering::SeqCst);
        let signature_help = serde_json::json!({
            "contextSupport": true,
            "signatureInformation": {
                "documentationFormat": ["markdown", "plaintext"],
                "parameterInformation": {"labelOffsetSupport": true},
                "activeParameterSupport": true
            }
        });
        let mut params = serde_json::json!({
            "processId": std::process::id(),
            "rootUri": root_uri,
            "workspaceFolders": [{"uri": root_uri, "name": "workspace"}],
            "capabilities": {
                "general": {"positionEncodings": ["utf-16", "utf-8", "utf-32"]},
                "textDocument": {
                    "documentSymbol": {"hierarchicalDocumentSymbolSupport": true},
                    "completion": {
                        "contextSupport": true,
                        "completionItem": {
                            "preselectSupport": true,
                            "deprecatedSupport": true,
                            "snippetSupport": true,
                            "commitCharactersSupport": true,
                            "insertReplaceSupport": true,
                            "documentationFormat": ["markdown", "plaintext"],
                            "tagSupport": {"valueSet": [1]},
                            "resolveSupport": {"properties": ["detail", "documentation"]}
                        },
                        "completionList": {
                            "itemDefaults": ["commitCharacters", "editRange", "insertTextFormat", "data"]
                        }
                    },
                    "hover": {"contentFormat": ["markdown", "plaintext"]},
                    "definition": {"linkSupport": true},
                    "declaration": {"linkSupport": true},
                    "implementation": {"linkSupport": true},
                    "typeDefinition": {"linkSupport": true},
                    "callHierarchy": {"dynamicRegistration": false},
                    "typeHierarchy": {"dynamicRegistration": false},
                    "semanticTokens": {
                        "dynamicRegistration": false,
                        "requests": {"range": true, "full": {"delta": true}},
                        "tokenTypes": [
                            "namespace", "type", "class", "enum", "interface", "struct",
                            "typeParameter", "parameter", "variable", "property", "enumMember",
                            "event", "function", "method", "macro", "keyword", "modifier",
                            "comment", "string", "number", "regexp", "operator", "decorator",
                            "attribute", "builtinAttribute", "builtinType", "derive",
                            "deriveHelper", "formatSpecifier", "generic", "invalidEscapeSequence",
                            "selfKeyword", "lifetime", "macroBang", "punctuation",
                            "unresolvedReference", "angle", "arithmetic", "attributeBracket",
                            "bitwise", "boolean", "brace", "bracket", "character", "colon",
                            "comma", "comparison", "const", "constParameter", "dot",
                            "escapeSequence", "logical", "negation", "parenthesis", "procMacro",
                            "selfTypeKeyword", "semicolon", "toolModule", "union", "typeAlias"
                        ],
                        "tokenModifiers": [
                            "declaration", "definition", "readonly", "static", "deprecated",
                            "abstract", "async", "modification", "documentation", "defaultLibrary",
                            "mutable", "consuming", "unsafe", "attribute", "callable", "constant",
                            "associated", "controlFlow", "crateRoot", "injected", "intraDocLink",
                            "library", "macro", "procMacro", "public", "reference", "trait"
                        ],
                        "formats": ["relative"],
                        "overlappingTokenSupport": false,
                        "multilineTokenSupport": false
                    }
                }
            },
        });
        for capability in [
            "formatting",
            "rangeFormatting",
            "onTypeFormatting",
            "colorProvider",
            "documentHighlight",
            "selectionRange",
        ] {
            params["capabilities"]["textDocument"][capability] =
                serde_json::json!({"dynamicRegistration": false});
        }
        params["capabilities"]["textDocument"]["foldingRange"] = json!({
            "dynamicRegistration": false,
            "lineFoldingOnly": true,
            "rangeLimit": MAX_FOLDING_RANGES,
            "foldingRangeKind": {"valueSet": ["comment", "imports", "region"]},
        });
        params["capabilities"]["textDocument"]["codeAction"] = serde_json::json!({
            "codeActionLiteralSupport": {"codeActionKind":{"valueSet":code_actions::CODE_ACTION_KINDS}},
            "isPreferredSupport": true,
            "disabledSupport": true,
            "dataSupport": true,
            "resolveSupport": {"properties":["edit", "command"]},
            "honorsChangeAnnotations": true
        });
        params["capabilities"]["textDocument"]["publishDiagnostics"] = json!({
            "dataSupport": true, "versionSupport": true,
            "relatedInformation": true, "tagSupport":{"valueSet":[1, 2]},
        });
        params["capabilities"]["textDocument"]["rename"] = serde_json::json!({
            "prepareSupport": true,
            "prepareSupportDefaultBehavior": 1,
            "honorsChangeAnnotations": true
        });
        params["capabilities"]["textDocument"]["codeLens"] =
            serde_json::json!({"dynamicRegistration": false});
        params["capabilities"]["experimental"]["commands"] =
            json!({"commands": [code_lens::SHOW_REFERENCES]});
        params["capabilities"]["workspace"]["semanticTokens"] =
            serde_json::json!({"refreshSupport": true});
        params["capabilities"]["workspace"]["codeLens"] =
            serde_json::json!({"refreshSupport": true});
        params["capabilities"]["textDocument"]["inlayHint"] = serde_json::json!({
            "dynamicRegistration": false,
            "resolveSupport": {"properties": ["tooltip", "textEdits", "label.tooltip", "label.location", "label.command"]}
        });
        params["capabilities"]["workspace"]["inlayHint"] =
            serde_json::json!({"refreshSupport": true});
        params["capabilities"]["workspace"]["workspaceEdit"] = serde_json::json!({
            "documentChanges": true,
            "resourceOperations": ["create", "rename", "delete"],
            "changeAnnotationSupport": {}
        });
        params["capabilities"]["textDocument"]["signatureHelp"] = signature_help;
        params["capabilities"]["workspace"]["symbol"] =
            serde_json::json!({"resolveSupport": {"properties": ["location.range"]}});
        self.send_message(&serde_json::json!({
            "jsonrpc": "2.0", "id": id, "method": "initialize", "params": params,
        }))?;
        // 等待 initialize 响应（服务器启动可能较慢）
        let deadline = Instant::now() + Duration::from_secs(30);
        loop {
            self.check_starting(cancelled)?;
            if self
                .shared
                .server_capabilities
                .lock()
                .map(|g| g.is_some())
                .unwrap_or(false)
            {
                break;
            }
            if Instant::now() > deadline {
                return Err("等待 initialize 响应超时（30s）".into());
            }
            std::thread::sleep(Duration::from_millis(25));
        }
        let protocol = {
            let capabilities = self
                .shared
                .server_capabilities
                .lock()
                .map_err(|_| "server capabilities lock poisoned")?;
            DocumentProtocol::from_initialize(
                capabilities.as_ref().ok_or("initialize result missing")?,
            )?
        };
        self.shared
            .protocol
            .set(protocol)
            .map_err(|_| "document protocol initialized twice")?;
        self.send_message(&serde_json::json!({
            "jsonrpc": "2.0", "method": "initialized", "params": {},
        }))?;
        // 与 VS Code 等客户端一致：给服务器一点处理 initialized 的时间，
        // 避免紧随其后的 didOpen 落在 workspace 加载完成之前（诊断调度被丢弃）。
        let ready_at = Instant::now() + Duration::from_secs(1);
        while Instant::now() < ready_at {
            self.check_starting(cancelled)?;
            std::thread::sleep(Duration::from_millis(25));
        }
        self.check_starting(cancelled)
    }

    fn check_starting(&self, cancelled: &AtomicBool) -> Result<(), String> {
        if cancelled.load(Ordering::Acquire) {
            return Err("LSP startup cancelled".into());
        }
        if !self.is_alive() {
            return Err("LSP connection closed during initialization".into());
        }
        Ok(())
    }

    pub fn did_open(
        &self,
        uri: &str,
        language_id: &str,
        version: i64,
        text: &str,
    ) -> Result<(), String> {
        self.open_document(uri, language_id, version, &TextBuffer::open(text))
    }

    /// Synchronize a replacement when the client has no incremental edit list.
    pub fn did_change_full(&self, uri: &str, version: i64, text: &str) -> Result<(), String> {
        self.change_document(uri, version, &TextBuffer::open(text), None)
    }

    /// 该 uri 的最新诊断快照（键按 normalize_uri 归一）。
    pub fn diagnostics(&self, uri: &str) -> Vec<Diagnostic> {
        let key = normalize_uri(uri);
        self.shared
            .diagnostics
            .lock()
            .map(|g| g.by_uri.get(&key).cloned().unwrap_or_default())
            .unwrap_or_default()
    }

    /// didSave：触发 flycheck（cargo check）→ cargo 诊断推送。
    pub fn did_save(&self, uri: &str) -> Result<(), String> {
        self.save_document(uri)
    }

    /// 文档关闭通知。
    pub fn did_close(&self, uri: &str) -> Result<(), String> {
        self.close_document(uri)
    }

    /// 通用异步请求：只注册 pending 并发送 JSON-RPC 消息，不等待响应。
    pub fn request_async(
        &self,
        method: &str,
        params: serde_json::Value,
    ) -> Result<LspPendingRequest, String> {
        self.send_request(method, params, false)
    }

    fn send_request(
        &self,
        method: &str,
        mut params: serde_json::Value,
        report_server_errors: bool,
    ) -> Result<LspPendingRequest, String> {
        let _update = self
            .shared
            .document_updates
            .lock()
            .map_err(|_| "document update lock poisoned")?;
        self.encode_request_position(&mut params)?;
        let id = self.next_id.fetch_add(1, Ordering::SeqCst);
        let (sender, receiver) = mpsc::sync_channel(1);
        self.shared.connection.request(
            id,
            &serde_json::json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params}),
            PendingResponse {
                sender,
                report_server_errors,
                deadline: Instant::now() + MAX_REQUEST_LIFETIME,
            },
            method == "shutdown",
        )?;
        Ok(LspPendingRequest {
            id,
            method: method.to_string(),
            receiver,
            connection: Arc::clone(&self.shared.connection),
            completed: false,
        })
    }

    /// 通用同步兼容请求（pull diagnostics 等非 UI 调用使用）。
    pub fn request(
        &self,
        method: &str,
        params: serde_json::Value,
        timeout_ms: u64,
    ) -> Result<serde_json::Value, String> {
        self.request_async(method, params)?.wait(timeout_ms)
    }

    pub fn semantic_token_legend(&self) -> Option<SemanticTokenLegend> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .get("capabilities")?
            .get("semanticTokensProvider")?;
        let legend = provider.get("legend")?;
        let token_types = legend
            .get("tokenTypes")?
            .as_array()?
            .iter()
            .map(|value| value.as_str().map(str::to_owned))
            .collect::<Option<Vec<_>>>()?;
        let token_modifiers = legend
            .get("tokenModifiers")?
            .as_array()?
            .iter()
            .map(|value| value.as_str().map(str::to_owned))
            .collect::<Option<Vec<_>>>()?;
        Some(SemanticTokenLegend {
            token_types,
            token_modifiers,
        })
    }

    pub fn semantic_tokens_async(&self, uri: &str) -> Result<Option<LspPendingRequest>, String> {
        if !self
            .semantic_token_capabilities()
            .is_some_and(|source| source.full)
            || self.semantic_token_legend().is_none()
        {
            return Ok(None);
        }
        self.request_async(
            "textDocument/semanticTokens/full",
            serde_json::json!({"textDocument": {"uri": normalize_uri(uri)}}),
        )
        .map(Some)
    }

    /// Query the workspace symbol provider only when advertised by the server.
    pub fn workspace_symbols_async(
        &self,
        query: &str,
    ) -> Result<Option<LspPendingRequest>, String> {
        if query.len() > 1024 {
            return Err("workspace symbol query exceeds 1024 bytes".into());
        }
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/workspaceSymbolProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.request_async("workspace/symbol", serde_json::json!({"query": query}))
            .map(Some)
    }

    pub fn workspace_symbol_resolve_supported(&self) -> bool {
        self.shared
            .server_capabilities
            .lock()
            .ok()
            .and_then(|capabilities| {
                capabilities
                    .as_ref()?
                    .pointer("/capabilities/workspaceSymbolProvider/resolveProvider")?
                    .as_bool()
            })
            .unwrap_or(false)
    }

    pub fn workspace_symbol_resolve_async(
        &self,
        item: serde_json::Value,
    ) -> Result<Option<LspPendingRequest>, String> {
        if !self.workspace_symbol_resolve_supported() {
            return Ok(None);
        }
        self.request_async("workspaceSymbol/resolve", item)
            .map(Some)
    }

    /// Send an asynchronous textDocument/definition request.
    pub fn definition_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
    ) -> Result<LspPendingRequest, String> {
        self.request_async(
            "textDocument/definition",
            serde_json::json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
            }),
        )
    }

    pub fn signature_provider(&self) -> Option<(Vec<String>, Vec<String>)> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/signatureHelpProvider")?;
        if !provider.is_object() && provider.as_bool() != Some(true) {
            return None;
        }
        let characters = |name: &str| {
            provider
                .get(name)
                .and_then(serde_json::Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(serde_json::Value::as_str)
                .filter(|text| text.chars().take(2).count() == 1)
                .take(64)
                .map(str::to_owned)
                .collect()
        };
        Some((
            characters("triggerCharacters"),
            characters("retriggerCharacters"),
        ))
    }

    pub fn signature_help_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
        context: &serde_json::Value,
    ) -> Result<Option<LspPendingRequest>, String> {
        let Some((triggers, retriggers)) = self.signature_provider() else {
            return Ok(None);
        };
        if context["triggerKind"] == 2 {
            let Some(character) = context["triggerCharacter"].as_str() else {
                return Err("signature trigger character expected".into());
            };
            let supported = triggers.iter().any(|key| key == character)
                || context["isRetrigger"] == true && retriggers.iter().any(|key| key == character);
            if !supported {
                return Ok(None);
            }
        }
        self.request_async(
            "textDocument/signatureHelp",
            serde_json::json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
                "context": context,
            }),
        )
        .map(Some)
    }

    pub fn hover_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/hoverProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.request_async(
            "textDocument/hover",
            serde_json::json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
            }),
        )
        .map(Some)
    }

    /// Request a semantic location only from its advertised provider.
    pub fn symbol_location_async(
        &self,
        kind: SymbolLocationKind,
        uri: &str,
        line: u64,
        character: u64,
    ) -> Result<Option<LspPendingRequest>, String> {
        let (method, capability) = match kind {
            SymbolLocationKind::Declaration => (
                "textDocument/declaration",
                "/capabilities/declarationProvider",
            ),
            SymbolLocationKind::Implementation => (
                "textDocument/implementation",
                "/capabilities/implementationProvider",
            ),
            SymbolLocationKind::TypeDefinition => (
                "textDocument/typeDefinition",
                "/capabilities/typeDefinitionProvider",
            ),
        };
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer(capability))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.request_async(
            method,
            serde_json::json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
            }),
        )
        .map(Some)
    }

    pub fn rename_provider(&self) -> Option<bool> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/renameProvider")?;
        if provider == true {
            return Some(false);
        }
        provider.as_object().map(|options| {
            options
                .get("prepareProvider")
                .and_then(serde_json::Value::as_bool)
                == Some(true)
        })
    }

    pub fn rename_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
        new_name: Option<&str>,
    ) -> Result<Option<LspPendingRequest>, String> {
        let Some(prepare) = self.rename_provider() else {
            return Ok(None);
        };
        let mut params = serde_json::json!({
            "textDocument": {"uri": normalize_uri(uri)},
            "position": {"line": line, "character": character}
        });
        let method = if let Some(name) = new_name {
            params["newName"] = serde_json::json!(name);
            "textDocument/rename"
        } else if prepare {
            "textDocument/prepareRename"
        } else {
            return Ok(None);
        };
        self.send_request(method, params, true).map(Some)
    }

    /// Query references only when the server advertises a provider.
    pub fn references_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
        include_declaration: bool,
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/referencesProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.send_request(
            "textDocument/references",
            serde_json::json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
                "context": {"includeDeclaration": include_declaration},
            }),
            true,
        )
        .map(Some)
    }

    /// Compute Markdown edits before the workbench changes any paths on disk.
    pub fn markdown_file_move_async(
        &self,
        params: Value,
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/experimental/markdownFileMoves"))
            .is_some_and(|provider| provider == true);
        if !supported {
            return Ok(None);
        }
        self.send_request("workspace/willRenameFiles", params, true)
            .map(Some)
    }

    /// Find incoming links to the whole Markdown file, independent of the cursor.
    pub fn markdown_file_references_async(
        &self,
        uri: &str,
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/experimental/markdownFileReferences"))
            .is_some_and(|provider| provider == true);
        if !supported {
            return Ok(None);
        }
        self.send_request(
            "markdown/getReferencesToFileInWorkspace",
            serde_json::json!({ "uri": normalize_uri(uri) }),
            true,
        )
        .map(Some)
    }

    /// 发送异步补全请求。返回值可立即轮询或取消。
    pub fn completion_async(
        &self,
        uri: &str,
        line: u64,
        character: u64,
    ) -> Result<LspPendingRequest, String> {
        self.completion_with_trigger(uri, line, character, None)
    }

    pub fn completion_with_trigger(
        &self,
        uri: &str,
        line: u64,
        character: u64,
        trigger: Option<CompletionTrigger<'_>>,
    ) -> Result<LspPendingRequest, String> {
        let mut params = serde_json::json!({
            "textDocument": {"uri": uri},
            "position": {"line": line, "character": character},
        });
        if let Some(trigger) = trigger {
            params["context"] = trigger.json();
        }
        self.request_async("textDocument/completion", params)
    }

    pub fn execute_completion_command(
        &self,
        command: &str,
        arguments: Vec<serde_json::Value>,
    ) -> Result<LspPendingRequest, String> {
        self.send_language_command(command, arguments, false)
    }

    fn send_language_command(
        &self,
        command: &str,
        arguments: Vec<serde_json::Value>,
        report_server_errors: bool,
    ) -> Result<LspPendingRequest, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .ok()
            .and_then(|caps| {
                Some(
                    caps.as_ref()?
                        .pointer("/capabilities/executeCommandProvider/commands")?
                        .as_array()?
                        .iter()
                        .any(|declared| declared.as_str() == Some(command)),
                )
            })
            .unwrap_or(false);
        if !supported {
            return Err("Language command was not advertised by the server".to_owned());
        }
        self.send_request(
            "workspace/executeCommand",
            serde_json::json!({"command": command, "arguments": arguments}),
            report_server_errors,
        )
    }

    pub fn can_resolve_completion(&self) -> bool {
        self.shared
            .server_capabilities
            .lock()
            .ok()
            .and_then(|caps| {
                caps.as_ref()?
                    .pointer("/capabilities/completionProvider/resolveProvider")?
                    .as_bool()
            })
            == Some(true)
    }

    pub fn resolve_completion_item(
        &self,
        item: serde_json::Value,
        document: &editor_buffer::TextBuffer,
    ) -> Result<LspPendingRequest, String> {
        if !self.can_resolve_completion() {
            return Err("Completion resolve was not advertised by the server".to_owned());
        }
        let item = completion::completion_resolve_item(item, document, self.position_encoding())
            .ok_or("Invalid completion resolve range")?;
        self.request_async("completionItem/resolve", item)
    }

    pub fn completion_provider(&self) -> Option<Vec<String>> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/completionProvider")?;
        if !provider.is_object() && provider.as_bool() != Some(true) {
            return None;
        }
        Some(
            provider
                .get("triggerCharacters")
                .and_then(serde_json::Value::as_array)
                .into_iter()
                .flatten()
                .filter_map(serde_json::Value::as_str)
                .filter(|character| character.chars().count() == 1)
                .take(64)
                .map(str::to_owned)
                .collect(),
        )
    }

    /// 同步补全请求（带超时）。返回每项的插入文本（insertText/textEdit.newText/label）。
    pub fn completion(
        &self,
        uri: &str,
        line: u64,
        character: u64,
        timeout_ms: u64,
    ) -> Result<Vec<String>, String> {
        let result = self.request(
            "textDocument/completion",
            serde_json::json!({
                "textDocument": {"uri": uri},
                "position": {"line": line, "character": character},
            }),
            timeout_ms,
        )?;
        Ok(extract_completion_labels(&result))
    }

    /// Number of registered wire requests awaiting a response or deadline.
    pub fn pending_request_count(&self) -> usize {
        self.shared.connection.pending_count()
    }

    /// 服务器进程是否仍在运行。
    pub fn is_alive(&self) -> bool {
        self.shared.connection.is_open() && self.child_running()
    }

    fn child_running(&self) -> bool {
        match self.child.lock() {
            Ok(mut child) => child.try_wait().map(|s| s.is_none()).unwrap_or(false),
            Err(_) => false,
        }
    }

    /// Subscribe the workspace diagnostic consumer to cache changes.
    ///
    /// The callback posts an asynchronous signal and returns without calling
    /// into the cache. It must remain valid until the subscription is dropped.
    pub fn subscribe_diagnostics(
        &self,
        callback: extern "C" fn(),
    ) -> Option<DiagnosticSubscription> {
        let mut cache = self.shared.diagnostics.lock().ok()?;
        if cache.listener.is_some() {
            return None;
        }
        cache.listener = Some(DiagnosticListener {
            callback,
            pending: false,
        });
        Some(DiagnosticSubscription {
            shared: Arc::downgrade(&self.shared),
        })
    }

    /// shutdown + exit 握手并回收进程。
    pub fn shutdown(&self) -> Result<(), String> {
        if !self.child_running() {
            return Ok(());
        }
        if !self.shared.connection.is_open() {
            self.child
                .lock()
                .map_err(|_| "LSP child 锁中毒")?
                .kill_tree_and_wait()
                .map_err(|error| error.to_string())?;
            return Ok(());
        }

        let shutdown = self.request("shutdown", serde_json::Value::Null, 1_000);
        let exit = self.send_message(&serde_json::json!({
            "jsonrpc": "2.0", "method": "exit", "params": null,
        }));

        let deadline = Instant::now() + Duration::from_secs(1);
        loop {
            let status = self
                .child
                .lock()
                .map_err(|_| "LSP child 锁中毒")?
                .try_wait()
                .map_err(|e| format!("等待 LSP 退出失败: {e}"))?;
            if status.is_some() {
                break;
            }
            if Instant::now() >= deadline {
                if let Ok(mut child) = self.child.lock() {
                    let _ = child.kill_tree_and_wait();
                }
                return Err("LSP 未在 exit 通知后 1 秒内退出，已强制终止其进程树".into());
            }
            std::thread::sleep(Duration::from_millis(25));
        }

        shutdown?;
        exit?;
        Ok(())
    }
}

impl Drop for LspServer {
    fn drop(&mut self) {
        self.shared.connection.close();
    }
}

pub fn decode_semantic_tokens(
    result: &serde_json::Value,
    legend: &SemanticTokenLegend,
) -> Result<Vec<SemanticToken>, String> {
    let (words, _) = semantic_token_payload(result, &SemanticTokenQuery::Full)?;
    decode_semantic_token_words(&words, legend)
}

// ---------- 后台读线程 ----------

fn reader_loop<R: Read + Send + 'static>(stdout: R, shared: Arc<Shared>) {
    const MAX_HEADER_BYTES: u64 = 8 * 1024;
    const MAX_BODY_BYTES: usize = 32 * 1024 * 1024;
    let mut reader = BufReader::new(stdout);
    loop {
        // 读头部：直到空行，解析 Content-Length
        let mut content_length: Option<usize> = None;
        let mut header = reader.by_ref().take(MAX_HEADER_BYTES);
        let mut line = String::new();
        loop {
            line.clear();
            match header.read_line(&mut line) {
                Ok(0) | Err(_) => return,
                Ok(_) if !line.ends_with('\n') => return,
                Ok(_) => {}
            }
            let line = line.trim_end();
            if line.is_empty() {
                break;
            }
            if let Some(v) = line.strip_prefix("Content-Length:") {
                content_length = v.trim().parse().ok();
            }
        }
        let Some(len) = content_length.filter(|len| *len <= MAX_BODY_BYTES) else {
            return;
        };
        let mut body = vec![0u8; len];
        if reader.read_exact(&mut body).is_err() {
            return;
        }
        let msg: serde_json::Value = match serde_json::from_slice(&body) {
            Ok(v) => v,
            Err(_) => continue,
        };

        if std::env::var("ALULA_LSP_DEBUG").is_ok() {
            let method = msg
                .get("method")
                .and_then(|m| m.as_str())
                .unwrap_or("<response>");
            eprintln!("[lsp-reader] 收到: {method}");
        }

        // 服务端请求（method + id）：必须回应，否则对端管线会阻塞等待。
        // MVP 统一回 null（workspace/diagnostic/refresh、client/registerCapability
        // 等以 null/空 为接受语义的请求均可）。
        if msg.get("method").is_some() && msg.get("id").is_some() {
            match msg["method"].as_str() {
                Some("workspace/codeLens/refresh") => {
                    shared.code_lens_revision.fetch_add(1, Ordering::AcqRel);
                }
                Some("workspace/inlayHint/refresh") => {
                    shared.inlay_hint_revision.fetch_add(1, Ordering::AcqRel);
                }
                Some("workspace/semanticTokens/refresh") => {
                    shared
                        .semantic_token_revision
                        .fetch_add(1, Ordering::AcqRel);
                }
                _ => {}
            }
            let _ = shared.send(&serde_json::json!({
                "jsonrpc": "2.0", "id": msg["id"], "result": null,
            }));
        }

        // 响应（带 id 且含 result/error）
        if let Some(id) = msg.get("id").and_then(|v| v.as_i64()) {
            if msg.get("result").is_some() || msg.get("error").is_some() {
                // initialize 响应特殊处理
                if msg
                    .get("result")
                    .map(|r| r.get("capabilities").is_some())
                    .unwrap_or(false)
                {
                    if let Ok(mut caps) = shared.server_capabilities.lock() {
                        *caps = msg.get("result").cloned();
                    }
                }
                if let Some(pending) = shared.connection.take_response(id) {
                    let response = match msg.get("error").filter(|_| pending.report_server_errors) {
                        Some(error) => {
                            match error.get("code").and_then(serde_json::Value::as_i64) {
                                Some(LSP_CONTENT_MODIFIED) => {
                                    Ok(LspRequestOutcome::ContentModified)
                                }
                                Some(LSP_REQUEST_CANCELLED | LSP_SERVER_CANCELLED) => {
                                    Ok(LspRequestOutcome::Cancelled)
                                }
                                _ => Err(error
                                    .get("message")
                                    .and_then(serde_json::Value::as_str)
                                    .unwrap_or("LSP server returned an error")
                                    .chars()
                                    .take(512)
                                    .collect()),
                            }
                        }
                        None => Ok(LspRequestOutcome::Result(
                            msg.get("result")
                                .cloned()
                                .unwrap_or(serde_json::Value::Null),
                        )),
                    };
                    let _ = pending.sender.send(response);
                }
                continue;
            }
        }

        // 服务端通知；$/progress、window/logMessage 等其余通知：忽略
        if let Some("textDocument/publishDiagnostics") = msg.get("method").and_then(|v| v.as_str())
        {
            let params = &msg["params"];
            let Some(uri) = params.get("uri").and_then(|value| value.as_str()) else {
                continue;
            };
            let document_version = params.get("version").and_then(|v| v.as_i64());
            let normalized_uri = normalize_uri(uri);
            if let Some(version) = document_version {
                let obsolete = shared.documents.lock().is_ok_and(|documents| {
                    documents
                        .get(&normalized_uri)
                        .is_some_and(|doc| doc.version != version)
                });
                if obsolete {
                    continue;
                }
            }
            let mut action_data_budget = if shared
                .documents
                .lock()
                .is_ok_and(|documents| documents.contains_key(&normalized_uri))
            {
                64 * 1024
            } else {
                0
            };
            let mut resolver = positions::PositionResolver::new(&shared);
            let mut related_bytes = 256 * 1024;
            let diags: Vec<Diagnostic> = params
                .get("diagnostics")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|d| {
                            let range = d.get("range")?;
                            let start = range.get("start")?;
                            let start = document_sync::Position {
                                line: start.get("line")?.as_u64()?,
                                character: start
                                    .get("character")
                                    .and_then(serde_json::Value::as_u64)
                                    .unwrap_or(0),
                            };
                            let provided_end = range
                                .get("end")
                                .and_then(|end| serde_json::from_value(end.clone()).ok());
                            let converted = resolver.utf16_range(
                                &normalized_uri,
                                document_sync::Range {
                                    start,
                                    end: provided_end.unwrap_or(start),
                                },
                            )?;
                            let action_data = d
                                .get("data")
                                .filter(|value| {
                                    if action_data_budget == 0 {
                                        return false;
                                    }
                                    let size = value.to_string().len();
                                    if size > action_data_budget.min(4096) {
                                        return false;
                                    }
                                    action_data_budget -= size;
                                    true
                                })
                                .cloned();
                            Some(Diagnostic {
                                owner: None,
                                severity: d.get("severity").and_then(|v| v.as_u64()).unwrap_or(3)
                                    as u32,
                                line: converted.start.line,
                                character: converted.start.character,
                                end_line: provided_end.map(|_| converted.end.line),
                                end_character: provided_end.map(|_| converted.end.character),
                                document_version,
                                workspace_config: None,
                                action_data,
                                message: d.get("message").and_then(|v| v.as_str())?.to_string(),
                                source: d
                                    .get("source")
                                    .and_then(|v| v.as_str())
                                    .map(|s| s.to_string()),
                                code: d
                                    .get("code")
                                    .and_then(|value| DiagnosticCode::deserialize(value).ok()),
                                tags: [1, 2]
                                    .into_iter()
                                    .filter(|tag| {
                                        d["tags"].as_array().is_some_and(|values| {
                                            values.iter().any(|value| {
                                                value.as_u64() == Some(u64::from(*tag))
                                            })
                                        })
                                    })
                                    .collect(),
                                related_information: diagnostic_related_information(
                                    &mut resolver,
                                    &d["relatedInformation"],
                                    &mut related_bytes,
                                ),
                            })
                        })
                        .collect()
                })
                .unwrap_or_default();
            if std::env::var("ALULA_LSP_DEBUG").is_ok() {
                eprintln!(
                    "[lsp-reader] publishDiagnostics uri={uri} 条数={}",
                    diags.len()
                );
            }
            // Recheck after encoding conversion, which may read other files.
            let Ok(_update) = shared.document_updates.lock() else {
                continue;
            };
            if document_version.is_some_and(|version| {
                shared.documents.lock().is_ok_and(|documents| {
                    documents
                        .get(&normalized_uri)
                        .is_some_and(|doc| doc.version != version)
                })
            }) {
                continue;
            }
            if let Ok(mut cache) = shared.diagnostics.lock() {
                cache.publish(normalized_uri, document_version, diags);
            }
        }
    }
}

fn diagnostic_related_information(
    resolver: &mut positions::PositionResolver<'_>,
    value: &serde_json::Value,
    bytes_left: &mut usize,
) -> Vec<serde_json::Value> {
    value
        .as_array()
        .into_iter()
        .flatten()
        .take(32)
        .filter_map(|item| {
            let location = &item["location"];
            let uri = location["uri"].as_str()?;
            let message = item["message"].as_str()?;
            let bytes = uri.len() + message.len();
            if bytes > (*bytes_left).min(16 * 1024) {
                return None;
            }
            let uri = normalize_uri(uri);
            let range = serde_json::from_value(location["range"].clone()).ok()?;
            let range = resolver.utf16_range(&uri, range)?;
            *bytes_left -= bytes;
            Some(json!({"location":{"uri":uri, "range":range}, "message":message}))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_uri_lowercases_windows_drive_only() {
        let source = "file:///E%3A/Alula_Code/x.rs";
        let expected = if cfg!(windows) {
            "file:///e:/Alula_Code/x.rs"
        } else {
            source
        };
        assert_eq!(normalize_uri(source), expected);
        assert_eq!(normalize_uri("file:///e:/a/b.rs"), "file:///e:/a/b.rs");
        assert_eq!(normalize_uri("untitled:1"), "untitled:1");
    }

    #[test]
    fn path_to_uri_encodes_platform_paths() {
        if cfg!(windows) {
            assert_eq!(
                path_to_uri(r"E:\Work\中文 100%25 #.txt").unwrap(),
                "file:///e:/Work/%E4%B8%AD%E6%96%87%20100%2525%20%23.txt"
            );
            assert_eq!(
                path_to_uri(r"\\server\Share\中文 100%.txt").unwrap(),
                "file://server/Share/%E4%B8%AD%E6%96%87%20100%25.txt"
            );
        } else {
            assert_eq!(
                path_to_uri(r"/work/中文 100%25 #.txt").unwrap(),
                "file:///work/%E4%B8%AD%E6%96%87%20100%2525%20%23.txt"
            );
            assert_eq!(
                path_to_uri(r"/work/a\b/../x").unwrap(),
                "file:///work/a%5Cb/../x"
            );
        }
    }

    #[test]
    fn completion_labels_from_shapes() {
        let arr = serde_json::json!([
            {"label": "println!", "textEdit": {"newText": "println!()"}},
            {"label": "format", "insertText": "format!()"},
            {"label": "plain"},
        ]);
        assert_eq!(
            extract_completion_labels(&arr),
            vec!["println!()", "format!()", "plain"]
        );
        let wrapped = serde_json::json!({"isIncomplete": false, "items": [{"label": "x"}]});
        assert_eq!(extract_completion_labels(&wrapped), vec!["x"]);
        assert!(extract_completion_labels(&serde_json::Value::Null).is_empty());
    }

    #[test]
    fn decode_semantic_tokens_uses_relative_utf16_positions_and_legend() {
        let legend = SemanticTokenLegend {
            token_types: vec!["function".into(), "variable".into()],
            token_modifiers: vec!["readonly".into(), "declaration".into()],
        };
        let result = serde_json::json!({"data": [0, 3, 4, 0, 1, 1, 2, 3, 1, 2]});
        assert_eq!(
            decode_semantic_tokens(&result, &legend).unwrap(),
            vec![
                SemanticToken {
                    line: 0,
                    start_character: 3,
                    length: 4,
                    kind: "function.readonly".into(),
                },
                SemanticToken {
                    line: 1,
                    start_character: 2,
                    length: 3,
                    kind: "variable.declaration".into(),
                },
            ]
        );
    }

    #[test]
    fn decode_semantic_tokens_rejects_malformed_data_and_legend_indices() {
        let legend = SemanticTokenLegend {
            token_types: vec!["function".into()],
            token_modifiers: vec![],
        };
        assert!(decode_semantic_tokens(&serde_json::json!({"data": [0, 1]}), &legend).is_err());
        assert!(
            decode_semantic_tokens(&serde_json::json!({"data": [0, 1, 2, 3, 0]}), &legend).is_err()
        );
        assert!(
            decode_semantic_tokens(&serde_json::json!({"data": [0, 1, 0, 0, 0]}), &legend).is_err()
        );
    }

    #[test]
    fn definition_targets_preserve_valid_location_ranges_in_provider_order() {
        let result = serde_json::json!([
            {"uri": "file:///workspace/負例.rs", "range": {"start": {"line": 1, "character": -1}}},
            {"uri": "file:///workspace/z.rs", "range": {
                "start": {"line": 3, "character": 2}, "end": {"line": 4, "character": 6}
            }},
            {"uri": "file:///workspace/a.rs", "range": {"start": {"line": 0, "character": 7}}}
        ]);
        let locations = extract_definition_targets(&result).unwrap();
        assert_eq!(locations.len(), 2);
        assert_eq!(
            serde_json::to_value(locations).unwrap(),
            serde_json::json!([
                {"uri": "file:///workspace/z.rs", "line": 3, "character": 2,
                 "endLine": 4, "endCharacter": 6},
                {"uri": "file:///workspace/a.rs", "line": 0, "character": 7,
                 "endLine": 0, "endCharacter": 7}
            ])
        );
        assert!(extract_definition_targets(&serde_json::Value::Null)
            .unwrap()
            .is_empty());
        let oversized = serde_json::Value::Array(vec![serde_json::Value::Null; 2001]);
        assert!(extract_definition_targets(&oversized).is_err());
    }

    #[test]
    fn definition_response_accepts_location_and_location_link_utf16_positions() {
        let location = serde_json::json!({
            "uri": "file:///workspace/target.rs",
            "range": {"start": {"line": 2, "character": 5}}
        });
        assert_eq!(
            extract_definition_location(&location),
            Some(DefinitionLocation {
                uri: "file:///workspace/target.rs".into(),
                line: 2,
                character: 5,
            })
        );

        let links = serde_json::json!([
            {"not": "a location"},
            {
                "targetUri": "file:///workspace/target.rs",
                "targetRange": {"start": {"line": 8, "character": 0}},
                "targetSelectionRange": {"start": {"line": 3, "character": 7}}
            }
        ]);
        assert_eq!(
            extract_definition_location(&links),
            Some(DefinitionLocation {
                uri: "file:///workspace/target.rs".into(),
                line: 3,
                character: 7,
            })
        );
        assert_eq!(extract_definition_location(&serde_json::Value::Null), None);
    }
}
