//! 手写 C ABI（MVP 阶段不引入 flutter_rust_bridge 代码生成，保持工具链最简；
//! ABI 面窄且 JSON 承载语义，后续迁移 FRB 时本模块整体替换即可，见 docs/02 §2.2）。
//!
//! 约定：
//! - 所有返回字符串的函数返回 `*mut c_char`（JSON，UTF-8，调用方用
//!   `alula_string_free` 释放）；
//! - 所有跨 FFI 的 offset 为 UTF-16 code unit；
//! - 结果统一为 `{"ok":true,...}` / `{"ok":false,"error":{"code":...}}`。
//!
//! 诊断/补全轮询说明（docs/02 §2.2 的 FRB 事件流迁移前的过渡方案）：
//! Dart 侧以 500ms 级别轮询 `alula_diagnostics` / `alula_syntax`；
//! `alula_completion_start/poll/cancel` 提供有界、可取消的异步补全请求；
//! `alula_completion` 保留为旧调用方的同步兼容入口。

use std::collections::{HashMap, HashSet};
use std::ffi::{c_char, CStr, CString};
use std::io::{self, Write};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use editor_buffer::{
    adjust_number_under_caret, transform_camel_case_text, transform_case_text,
    transform_pascal_case_text, transform_snake_case_text, transform_title_case_text, BufferError,
    LineDeleteDirection, NumberAdjustmentError, TextOp, WordDeleteDirection, WordPartDirection,
};
use editor_doc::{LineEnding, TextEncoding, TextFileOptions};
use editor_lang::{
    inspect_editing, plan_configured_lines, ConfiguredLinePlan, EditingRules, MAX_EDITING_UTF16,
};
use editor_lsp::{
    completion_candidates, decode_semantic_token_words, extract_completion_labels,
    extract_definition_targets, extract_document_symbols, extract_hierarchy_entries,
    extract_reference_targets, extract_workspace_symbols, semantic_token_payload,
    CompletionTrigger, HierarchyDirection, HierarchyKind, LspPendingRequest, LspRequestOutcome,
    LspServer, SemanticToken, SemanticTokenLegend, SemanticTokenQuery, SymbolLocationKind,
    MAX_PENDING_REQUESTS, REQUEST_BACKPRESSURE,
};
use editor_merge::{
    combine_conflict, CombinationError, CombinationLimits, InputSide, MergeError, MergeProjection,
};
use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor, ResourcePressureMonitor};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::file_links::link_at_utf16;
use crate::{ApplyError, DocRegistry, WorkspaceEditError};

/// ABI/协议版本；Dart 侧加载后应校验。
pub const ALULA_ABI_VERSION: u32 = 139;

#[path = "ffi_terminal.rs"]
pub mod terminal;

#[path = "ffi_git.rs"]
pub mod git;

#[path = "ffi_emmet.rs"]
pub mod emmet;

#[path = "ffi_php_lint.rs"]
pub mod php_lint;

#[path = "ffi_tsserver.rs"]
pub mod tsserver;

const MAX_CASE_TRANSFORM_INPUT_BYTES: usize = 8 * 1024 * 1024;
const MAX_CASE_TRANSFORM_OUTPUT_BYTES: usize = 16 * 1024 * 1024;
const MAX_TRANSPOSE_OUTPUT_BYTES: usize = 2 * 1024 * 1024;
const MAX_NUMBER_ADJUSTMENT_JSON_BYTES: usize = 16 * 1024;
const MAX_LINE_COMMENT_JSON_BYTES: usize = editor_buffer::MAX_LINE_COMMENT_SELECTIONS * 44 + 256;
const MAX_BLOCK_COMMENT_JSON_BYTES: usize = editor_buffer::MAX_BLOCK_COMMENT_SELECTIONS * 44 + 512;
const MAX_INDENTATION_CONVERSION_OUTPUT_BYTES: usize = 5 * 1024 * 1024;
const MAX_TRIM_TRAILING_WHITESPACE_OUTPUT_BYTES: usize = 1024 * 1024;

const MAX_PENDING_COMPLETIONS: usize = 32;
static NEXT_COMPLETION_ID: AtomicU64 = AtomicU64::new(1);
const MAX_PENDING_SEMANTIC_TOKENS: usize = 16;
static NEXT_SEMANTIC_TOKENS_ID: AtomicU64 = AtomicU64::new(1);
const MAX_PENDING_DEFINITIONS: usize = 16;
const MAX_HIERARCHY_ITEM_JSON_BYTES: usize = 64 * 1024;
static NEXT_DEFINITION_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Deserialize)]
struct WorkspaceEditDocumentInput {
    id: u64,
    base_version: u64,
    ops: Vec<TextOp>,
}

#[derive(Deserialize)]
struct TextCaseInput {
    text: String,
    uppercase: bool,
}

#[derive(Deserialize)]
struct TitleCaseInput {
    text: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct MergeProjectionInput {
    base: String,
    input1: String,
    input2: String,
    #[serde(default)]
    accept_all: Option<MergeSideInput>,
    #[serde(default)]
    resolutions: Vec<MergeResolutionInput>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MergeCombinationCandidateInput {
    base: String,
    input1: String,
    input2: String,
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "camelCase")]
enum MergeSideInput {
    Input1,
    Input2,
}

impl From<MergeSideInput> for InputSide {
    fn from(value: MergeSideInput) -> Self {
        match value {
            MergeSideInput::Input1 => Self::Input1,
            MergeSideInput::Input2 => Self::Input2,
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct MergeResolutionInput {
    conflict_id: usize,
    side: MergeSideInput,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct MergeProjectionResponse<'a> {
    result: String,
    conflict_count: usize,
    unresolved_conflict_count: usize,
    conflicts: Vec<MergeConflictResponse<'a>>,
}

#[derive(Serialize)]
struct MergeProjectionEnvelope<'a> {
    ok: bool,
    #[serde(flatten)]
    projection: MergeProjectionResponse<'a>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct MergeCombinationCandidateEnvelope {
    ok: bool,
    candidate_text: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct MergeConflictResponse<'a> {
    id: usize,
    base_start_line: usize,
    base_end_line_exclusive: usize,
    result_start_utf16: usize,
    result_end_utf16: usize,
    base_text: &'a str,
    input1_text: &'a str,
    input2_text: &'a str,
    resolution: Option<&'static str>,
}

const MAX_MERGE_REQUEST_JSON_BYTES: usize = 16 * 1024 * 1024;
const MAX_MERGE_RESPONSE_JSON_BYTES: usize = 32 * 1024 * 1024;
const MAX_MERGE_RESOLUTIONS: usize = 1_024;

struct BoundedJsonWriter {
    bytes: Vec<u8>,
    limit: usize,
    exceeded: bool,
}

impl BoundedJsonWriter {
    fn new(limit: usize) -> Self {
        Self {
            bytes: Vec::with_capacity(limit.min(64 * 1024)),
            limit,
            exceeded: false,
        }
    }
}

impl Write for BoundedJsonWriter {
    fn write(&mut self, buffer: &[u8]) -> io::Result<usize> {
        let Some(next_len) = self.bytes.len().checked_add(buffer.len()) else {
            self.exceeded = true;
            return Err(io::Error::other("merge JSON response size overflow"));
        };
        if next_len > self.limit {
            self.exceeded = true;
            return Err(io::Error::other("merge JSON response byte limit exceeded"));
        }
        self.bytes.extend_from_slice(buffer);
        Ok(buffer.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

#[derive(Deserialize)]
struct SnakeCaseInput {
    text: String,
}

#[derive(Deserialize)]
struct PascalCaseInput {
    text: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NumberAdjustmentInput {
    text: String,
    caret_utf16: usize,
    delta_milli: i32,
    includes_line_start: bool,
    includes_line_end: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LineCommentInput {
    id: u64,
    selections: Vec<[u64; 2]>,
    line_comment: String,
    #[serde(default)]
    no_indent: Option<bool>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct EditingInspectionInput {
    id: u64,
    #[serde(default)]
    context_offsets: Vec<usize>,
    bracket_offset: Option<usize>,
    rules: EditingRules,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BlockCommentInput {
    id: u64,
    selections: Vec<[u64; 2]>,
    start_token: String,
    end_token: String,
    insert_space: bool,
}

#[derive(Deserialize)]
struct CompletionCommand {
    command: String,
    #[serde(default)]
    arguments: Vec<serde_json::Value>,
}

enum CompletionRequestKind {
    Candidates,
    Command,
    Resolve(String),
}

struct PendingCompletion {
    document_id: u64,
    document_version: u64,
    language_generation: u64,
    server: Arc<LspServer>,
    request: LspPendingRequest,
    deadline: Instant,
    kind: CompletionRequestKind,
}

struct PendingSemanticTokens {
    document_id: u64,
    document_version: u64,
    language_generation: u64,
    server: Arc<LspServer>,
    legend: SemanticTokenLegend,
    uri: String,
    revision: u64,
    query: SemanticTokenQuery,
    request: LspPendingRequest,
    deadline: Instant,
}

enum LocationOptions {
    Hierarchy(HierarchyDirection, Option<String>),
    FoldingLimit(usize),
    SelectionOffsets(Vec<usize>),
}

struct PendingDefinition {
    document_id: u64,
    document_version: u64,
    language_generation: u64,
    server: Arc<LspServer>,
    request: LspPendingRequest,
    deadline: Instant,
    options: Option<LocationOptions>,
    resolving_workspace_symbol: bool,
}

fn language_request_is_current(
    registry: &DocRegistry,
    id: u64,
    version: u64,
    generation: u64,
) -> bool {
    registry.version_of(id) == Some(version) && registry.language_generation(id) == Some(generation)
}

fn lsp_backpressure(limit: usize) -> *mut c_char {
    err_json("Backpressure", json!({"limit": limit}))
}

fn lsp_issue_error(code: &str, error: String) -> *mut c_char {
    if error == REQUEST_BACKPRESSURE {
        lsp_backpressure(MAX_PENDING_REQUESTS)
    } else {
        err_json(code, json!(error))
    }
}

fn language_deadline(timeout_ms: u64) -> Instant {
    Instant::now() + Duration::from_millis(timeout_ms.min(60_000))
}

static PENDING_COMPLETIONS: OnceLock<Mutex<HashMap<u64, PendingCompletion>>> = OnceLock::new();
static PENDING_SEMANTIC_TOKENS: OnceLock<Mutex<HashMap<u64, PendingSemanticTokens>>> =
    OnceLock::new();
static PENDING_DEFINITIONS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_RENAME_PREPARES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_RENAMES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_CODE_ACTION_LISTS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static PENDING_CODE_ACTION_PREPARES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static PENDING_CODE_ACTION_COMMANDS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();

#[path = "ffi_code_actions.rs"]
mod code_actions;
#[path = "ffi_code_lens.rs"]
mod code_lens;
static PENDING_CODE_LENS_LISTS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_CODE_LENS_RESOLVES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static PENDING_CODE_LENS_COMMANDS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();

#[path = "ffi_inlay_hints.rs"]
mod inlay_hints;
static PENDING_INLAY_HINT_LISTS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_INLAY_HINT_RESOLVES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static PENDING_INLAY_HINT_COMMANDS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();

#[path = "ffi_document_colors.rs"]
mod document_colors;
#[path = "ffi_html.rs"]
mod html;
static PENDING_DOCUMENT_COLORS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_COLOR_PRESENTATIONS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();

#[path = "ffi_formatting.rs"]
mod formatting;
static PENDING_FORMATTING: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();

static PENDING_REFERENCES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_SELECTION_RANGES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_FOLDING_RANGES: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_DOCUMENT_SYMBOLS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_SIGNATURE_HELP: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_DOCUMENT_HIGHLIGHTS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static PENDING_HOVERS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_HIERARCHY: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> = OnceLock::new();
static PENDING_WORKSPACE_SYMBOLS: OnceLock<Mutex<HashMap<u64, PendingDefinition>>> =
    OnceLock::new();
static NEXT_WORKSPACE_SYMBOL_ID: AtomicU64 = AtomicU64::new(1);

fn pending_workspace_symbols_lock() -> MutexGuard<'static, HashMap<u64, PendingDefinition>> {
    PENDING_WORKSPACE_SYMBOLS
        .get_or_init(|| Mutex::new(HashMap::new()))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn cancel_workspace_symbols(mut matches: impl FnMut(&PendingDefinition) -> bool) {
    let requests: Vec<_> = {
        let mut pending = pending_workspace_symbols_lock();
        let ids: Vec<_> = pending
            .iter()
            .filter_map(|(id, request)| matches(request).then_some(*id))
            .collect();
        ids.into_iter()
            .filter_map(|id| pending.remove(&id))
            .collect()
    };
    for mut request in requests {
        let _ = request.request.cancel();
    }
}
static RESOURCE_MONITOR: OnceLock<Mutex<Option<ResourcePressureMonitor>>> = OnceLock::new();

fn pending_completions() -> &'static Mutex<HashMap<u64, PendingCompletion>> {
    PENDING_COMPLETIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn pending_completions_lock() -> MutexGuard<'static, HashMap<u64, PendingCompletion>> {
    pending_completions()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn take_pending_completions(
    mut matches: impl FnMut(&PendingCompletion) -> bool,
) -> Vec<PendingCompletion> {
    let mut pending = pending_completions_lock();
    let ids: Vec<u64> = pending
        .iter()
        .filter_map(|(id, request)| matches(request).then_some(*id))
        .collect();
    ids.into_iter()
        .filter_map(|id| pending.remove(&id))
        .collect()
}

fn cancel_requests(requests: Vec<PendingCompletion>) {
    for mut pending in requests {
        let _ = pending.request.cancel();
    }
}

fn cancel_all_completions() {
    cancel_requests(take_pending_completions(|_| true));
}

fn sample_resource_pressure() -> Result<editor_process::MemorySnapshot, String> {
    let monitor = RESOURCE_MONITOR.get_or_init(|| Mutex::new(None));
    let mut monitor = monitor
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if monitor.is_none() {
        *monitor = Some(ResourcePressureMonitor::new().map_err(|e| e.to_string())?);
    }
    monitor
        .as_mut()
        .expect("resource monitor initialized")
        .sample()
        .map_err(|e| e.to_string())
}

fn cancel_completions_for_doc(id: u64) {
    cancel_requests(take_pending_completions(|request| {
        request.document_id == id
    }));
}

fn pending_semantic_tokens_lock() -> MutexGuard<'static, HashMap<u64, PendingSemanticTokens>> {
    PENDING_SEMANTIC_TOKENS
        .get_or_init(|| Mutex::new(HashMap::new()))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn cancel_semantic_tokens_for_doc(id: u64) {
    let requests: Vec<_> = {
        let mut pending = pending_semantic_tokens_lock();
        let ids: Vec<_> = pending
            .iter()
            .filter_map(|(request_id, request)| (request.document_id == id).then_some(*request_id))
            .collect();
        ids.into_iter()
            .filter_map(|request_id| pending.remove(&request_id))
            .collect()
    };
    for mut pending in requests {
        let _ = pending.request.cancel();
    }
}

pub(crate) fn cancel_semantic_tokens_for_server(server: &Arc<LspServer>) {
    let requests: Vec<_> = {
        let mut pending = pending_semantic_tokens_lock();
        let ids: Vec<_> = pending
            .iter()
            .filter_map(|(request_id, request)| {
                Arc::ptr_eq(&request.server, server).then_some(*request_id)
            })
            .collect();
        ids.into_iter()
            .filter_map(|request_id| pending.remove(&request_id))
            .collect()
    };
    for mut pending in requests {
        let _ = pending.request.cancel();
    }
}

fn pending_definitions_lock() -> MutexGuard<'static, HashMap<u64, PendingDefinition>> {
    PENDING_DEFINITIONS
        .get_or_init(|| Mutex::new(HashMap::new()))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum LocationQuery {
    Definition,
    RenamePrepare,
    RenameApply,
    CodeActionList,
    CodeActionPrepare,
    CodeActionExecute,
    CodeLensList,
    CodeLensResolve,
    CodeLensExecute,
    InlayHintList,
    InlayHintResolve,
    InlayHintExecute,
    DocumentColorList,
    ColorPresentation,
    Formatting,
    References,
    Hierarchy,
    DocumentSymbols,
    FoldingRanges,
    SelectionRanges,
    DocumentHighlights,
    Hover,
    SignatureHelp,
}

#[derive(Clone, Copy)]
enum LocationRequest<'a> {
    Definition,
    Rename(Option<&'a str>),
    Symbol(SymbolLocationKind),
    References { include_declaration: bool },
    FileReferences,
    Hierarchy(HierarchyKind),
    DocumentHighlights,
    Hover,
    SignatureHelp(&'a serde_json::Value),
}

impl LocationQuery {
    fn pending(self) -> MutexGuard<'static, HashMap<u64, PendingDefinition>> {
        match self {
            Self::Definition => pending_definitions_lock(),
            Self::RenamePrepare | Self::RenameApply => {
                let store = if self == Self::RenamePrepare {
                    &PENDING_RENAME_PREPARES
                } else {
                    &PENDING_RENAMES
                };
                store
                    .get_or_init(|| Mutex::new(HashMap::new()))
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
            }
            Self::CodeActionList | Self::CodeActionPrepare | Self::CodeActionExecute => {
                let store = match self {
                    Self::CodeActionList => &PENDING_CODE_ACTION_LISTS,
                    Self::CodeActionPrepare => &PENDING_CODE_ACTION_PREPARES,
                    _ => &PENDING_CODE_ACTION_COMMANDS,
                };
                store
                    .get_or_init(|| Mutex::new(HashMap::new()))
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
            }
            Self::CodeLensList | Self::CodeLensResolve | Self::CodeLensExecute => {
                let store = match self {
                    Self::CodeLensList => &PENDING_CODE_LENS_LISTS,
                    Self::CodeLensResolve => &PENDING_CODE_LENS_RESOLVES,
                    _ => &PENDING_CODE_LENS_COMMANDS,
                };
                store
                    .get_or_init(|| Mutex::new(HashMap::new()))
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
            }
            Self::InlayHintList | Self::InlayHintResolve | Self::InlayHintExecute => {
                let store = match self {
                    Self::InlayHintList => &PENDING_INLAY_HINT_LISTS,
                    Self::InlayHintResolve => &PENDING_INLAY_HINT_RESOLVES,
                    _ => &PENDING_INLAY_HINT_COMMANDS,
                };
                store
                    .get_or_init(|| Mutex::new(HashMap::new()))
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
            }
            Self::DocumentColorList | Self::ColorPresentation => {
                let store = if self == Self::DocumentColorList {
                    &PENDING_DOCUMENT_COLORS
                } else {
                    &PENDING_COLOR_PRESENTATIONS
                };
                store
                    .get_or_init(|| Mutex::new(HashMap::new()))
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner())
            }
            Self::Formatting => PENDING_FORMATTING
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::References => PENDING_REFERENCES
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::SelectionRanges => PENDING_SELECTION_RANGES
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::FoldingRanges => PENDING_FOLDING_RANGES
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::DocumentSymbols => PENDING_DOCUMENT_SYMBOLS
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::SignatureHelp => PENDING_SIGNATURE_HELP
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::DocumentHighlights => PENDING_DOCUMENT_HIGHLIGHTS
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::Hover => PENDING_HOVERS
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
            Self::Hierarchy => PENDING_HIERARCHY
                .get_or_init(|| Mutex::new(HashMap::new()))
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()),
        }
    }

    fn error_code(self) -> &'static str {
        match self {
            Self::Definition => "DefinitionFailed",
            Self::RenamePrepare | Self::RenameApply => "RenameFailed",
            Self::CodeActionList | Self::CodeActionPrepare | Self::CodeActionExecute => {
                "CodeActionFailed"
            }
            Self::CodeLensList | Self::CodeLensResolve | Self::CodeLensExecute => "CodeLensFailed",
            Self::InlayHintList | Self::InlayHintResolve | Self::InlayHintExecute => {
                "InlayHintFailed"
            }
            Self::Formatting => "FormattingFailed",
            Self::DocumentColorList | Self::ColorPresentation => "DocumentColorFailed",
            Self::References => "ReferencesFailed",
            Self::Hierarchy => "HierarchyFailed",
            Self::SelectionRanges => "SelectionRangesFailed",
            Self::FoldingRanges => "FoldingRangesFailed",
            Self::DocumentSymbols => "DocumentSymbolsFailed",
            Self::SignatureHelp => "SignatureHelpFailed",
            Self::DocumentHighlights => "DocumentHighlightFailed",
            Self::Hover => "HoverFailed",
        }
    }

    fn cancel_matching(self, matches: impl Fn(&PendingDefinition) -> bool) {
        let requests: Vec<_> = {
            let mut pending = self.pending();
            let ids: Vec<_> = pending
                .iter()
                .filter_map(|(id, request)| matches(request).then_some(*id))
                .collect();
            ids.into_iter()
                .filter_map(|id| pending.remove(&id))
                .collect()
        };
        for mut pending in requests {
            let _ = pending.request.cancel();
        }
    }
}

fn cancel_definitions_for_doc(id: u64) {
    let matches = |request: &PendingDefinition| request.document_id == id;
    cancel_workspace_symbols(matches);
    LocationQuery::Definition.cancel_matching(matches);
    LocationQuery::References.cancel_matching(matches);
    LocationQuery::Hierarchy.cancel_matching(matches);
    LocationQuery::SelectionRanges.cancel_matching(matches);
    LocationQuery::FoldingRanges.cancel_matching(matches);
    LocationQuery::DocumentSymbols.cancel_matching(matches);
    LocationQuery::DocumentHighlights.cancel_matching(matches);
    LocationQuery::Hover.cancel_matching(matches);
    LocationQuery::SignatureHelp.cancel_matching(matches);
    LocationQuery::RenamePrepare.cancel_matching(matches);
    LocationQuery::RenameApply.cancel_matching(matches);
    LocationQuery::CodeActionList.cancel_matching(matches);
    LocationQuery::CodeActionPrepare.cancel_matching(matches);
    LocationQuery::CodeActionExecute.cancel_matching(matches);
    LocationQuery::Formatting.cancel_matching(matches);
    LocationQuery::CodeLensList.cancel_matching(matches);
    LocationQuery::CodeLensResolve.cancel_matching(matches);
    LocationQuery::CodeLensExecute.cancel_matching(matches);
    LocationQuery::InlayHintList.cancel_matching(matches);
    LocationQuery::InlayHintResolve.cancel_matching(matches);
    LocationQuery::InlayHintExecute.cancel_matching(matches);
    LocationQuery::DocumentColorList.cancel_matching(matches);
    LocationQuery::ColorPresentation.cancel_matching(matches);
}

pub(crate) fn cancel_definitions_for_server(server: &Arc<LspServer>) {
    let matches = |request: &PendingDefinition| Arc::ptr_eq(&request.server, server);
    cancel_workspace_symbols(matches);
    LocationQuery::Definition.cancel_matching(matches);
    LocationQuery::References.cancel_matching(matches);
    LocationQuery::Hierarchy.cancel_matching(matches);
    LocationQuery::SelectionRanges.cancel_matching(matches);
    LocationQuery::FoldingRanges.cancel_matching(matches);
    LocationQuery::DocumentSymbols.cancel_matching(matches);
    LocationQuery::DocumentHighlights.cancel_matching(matches);
    LocationQuery::Hover.cancel_matching(matches);
    LocationQuery::SignatureHelp.cancel_matching(matches);
    LocationQuery::RenamePrepare.cancel_matching(matches);
    LocationQuery::RenameApply.cancel_matching(matches);
    LocationQuery::CodeActionList.cancel_matching(matches);
    LocationQuery::CodeActionPrepare.cancel_matching(matches);
    LocationQuery::CodeActionExecute.cancel_matching(matches);
    LocationQuery::Formatting.cancel_matching(matches);
    LocationQuery::CodeLensList.cancel_matching(matches);
    LocationQuery::CodeLensResolve.cancel_matching(matches);
    LocationQuery::CodeLensExecute.cancel_matching(matches);
    LocationQuery::InlayHintList.cancel_matching(matches);
    LocationQuery::InlayHintResolve.cancel_matching(matches);
    LocationQuery::InlayHintExecute.cancel_matching(matches);
    LocationQuery::DocumentColorList.cancel_matching(matches);
    LocationQuery::ColorPresentation.cancel_matching(matches);
}

fn cancel_all_definitions() {
    cancel_workspace_symbols(|_| true);
    LocationQuery::Definition.cancel_matching(|_| true);
    LocationQuery::References.cancel_matching(|_| true);
    LocationQuery::Hierarchy.cancel_matching(|_| true);
    LocationQuery::SelectionRanges.cancel_matching(|_| true);
    LocationQuery::FoldingRanges.cancel_matching(|_| true);
    LocationQuery::DocumentSymbols.cancel_matching(|_| true);
    LocationQuery::SignatureHelp.cancel_matching(|_| true);
    LocationQuery::RenamePrepare.cancel_matching(|_| true);
    LocationQuery::RenameApply.cancel_matching(|_| true);
    LocationQuery::CodeActionList.cancel_matching(|_| true);
    LocationQuery::CodeActionPrepare.cancel_matching(|_| true);
    LocationQuery::CodeActionExecute.cancel_matching(|_| true);
    LocationQuery::Formatting.cancel_matching(|_| true);
    LocationQuery::CodeLensList.cancel_matching(|_| true);
    LocationQuery::CodeLensResolve.cancel_matching(|_| true);
    LocationQuery::CodeLensExecute.cancel_matching(|_| true);
    LocationQuery::InlayHintList.cancel_matching(|_| true);
    LocationQuery::InlayHintResolve.cancel_matching(|_| true);
    LocationQuery::InlayHintExecute.cancel_matching(|_| true);
    LocationQuery::DocumentColorList.cancel_matching(|_| true);
    LocationQuery::ColorPresentation.cancel_matching(|_| true);
    LocationQuery::DocumentHighlights.cancel_matching(|_| true);
    LocationQuery::Hover.cancel_matching(|_| true);
}

fn strict_encoded_offset(
    buffer: &editor_buffer::TextBuffer,
    line: u64,
    character: u64,
    encoding: editor_buffer::PositionEncoding,
) -> Option<usize> {
    let offset = buffer.offset_at_encoded_position(line, character, encoding)?;
    (buffer.encoded_position(offset, encoding) == Some((line, character))).then_some(offset)
}

fn normalize_semantic_token(
    token: &mut SemanticToken,
    buffer: &editor_buffer::TextBuffer,
    encoding: editor_buffer::PositionEncoding,
) -> Option<()> {
    let line = u64::from(token.line);
    let start = u64::from(token.start_character);
    let end = start + u64::from(token.length);
    let start_offset = strict_encoded_offset(buffer, line, start, encoding)?;
    let end_offset = strict_encoded_offset(buffer, line, end, encoding)?;
    let utf16 = editor_buffer::PositionEncoding::Utf16;
    let (_, utf16_start) = buffer.encoded_position(start_offset, utf16)?;
    token.start_character = u32::try_from(utf16_start).ok()?;
    token.length = u32::try_from(end_offset.checked_sub(start_offset)?).ok()?;
    Some(())
}

fn semantic_token_ranges(
    tokens: &[SemanticToken],
    document_version: u64,
    mut line_offset: impl FnMut(usize) -> Option<Result<editor_buffer::TextLineOffset, BufferError>>,
) -> Result<Vec<serde_json::Value>, String> {
    let mut absolute = Vec::with_capacity(tokens.len());
    let mut previous_end = 0usize;
    for token in tokens {
        let line = line_offset(token.line as usize)
            .ok_or_else(|| "semantic token line is outside the document".to_string())?
            .map_err(|error| error.to_string())?;
        if line.version != document_version {
            return Err("semantic token document version changed".into());
        }
        let start = line
            .offset_utf16
            .checked_add(token.start_character as usize)
            .ok_or_else(|| "semantic token start overflow".to_string())?;
        let end = start
            .checked_add(token.length as usize)
            .ok_or_else(|| "semantic token end overflow".to_string())?;
        if end > line.total_utf16_length || start < previous_end {
            return Err("semantic token range is outside document or overlaps".into());
        }
        previous_end = end;
        absolute.push(json!({
            "start_utf16": start,
            "end_utf16": end,
            "kind": token.kind,
        }));
    }
    Ok(absolute)
}

pub(crate) fn cancel_completions_for_server(server: &Arc<LspServer>) {
    cancel_requests(take_pending_completions(|request| {
        Arc::ptr_eq(&request.server, server)
    }));
}

static REGISTRY: OnceLock<Mutex<DocRegistry>> = OnceLock::new();

pub(crate) fn registry() -> &'static Mutex<DocRegistry> {
    REGISTRY.get_or_init(|| Mutex::new(DocRegistry::new()))
}

fn registry_lock() -> MutexGuard<'static, DocRegistry> {
    // 中毒即恢复：MVP 下 panic 后注册表内容仍是有效文档状态。
    registry().lock().unwrap_or_else(|p| p.into_inner())
}

// ---------- JSON / C 字符串辅助 ----------

fn to_c_ptr(s: String) -> *mut c_char {
    // JSON 序列化不会产生内部 NUL；万一出现则返回错误 JSON。
    match CString::new(s) {
        Ok(c) => c.into_raw(),
        Err(_) => CString::new(r#"{"ok":false,"error":{"code":"Internal"}}"#)
            .unwrap()
            .into_raw(),
    }
}

fn err_json(code: &str, detail: serde_json::Value) -> *mut c_char {
    to_c_ptr(
        json!({
            "ok": false,
            "error": { "code": code, "detail": detail }
        })
        .to_string(),
    )
}

/// # Safety
/// `ptr` 必须是本库返回的指针，且只能释放一次；为 NULL 时不做任何事。
#[no_mangle]
pub unsafe extern "C" fn alula_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

unsafe fn read_c_str<'a>(ptr: *const c_char) -> Result<&'a str, *mut c_char> {
    if ptr.is_null() {
        return Err(err_json("InvalidArgument", json!("null string pointer")));
    }
    CStr::from_ptr(ptr)
        .to_str()
        .map_err(|_| err_json("InvalidArgument", json!("string is not valid UTF-8")))
}

// ---------- 导出函数：文档核心 ----------

/// 返回 ABI/协议版本。
#[no_mangle]
pub extern "C" fn alula_abi_version() -> u32 {
    ALULA_ABI_VERSION
}

fn merge_error_response(error: MergeError) -> *mut c_char {
    match error {
        MergeError::InputByteLimit => {
            err_json("TextTooLarge", json!({ "limit": "totalInputBytes" }))
        }
        MergeError::LineLimit => err_json("MergeLimit", json!({ "limit": "linesPerInput" })),
        MergeError::TraceLimit => err_json("MergeLimit", json!({ "limit": "traceCells" })),
        MergeError::WorkLimit => err_json("MergeLimit", json!({ "limit": "work" })),
        MergeError::ConflictLimit => err_json("MergeLimit", json!({ "limit": "conflicts" })),
        MergeError::ProjectionLimit => {
            err_json("MergeLimit", json!({ "limit": "projectionBytes" }))
        }
        MergeError::UnknownConflict(conflict_id) => {
            err_json("UnknownConflict", json!({ "conflictId": conflict_id }))
        }
        MergeError::InvalidDiff => err_json("Internal", json!("invalid merge diff ranges")),
    }
}

fn merge_combination_error_response(error: CombinationError) -> *mut c_char {
    match error {
        CombinationError::InputByteLimit => err_json(
            "MergeCombinationLimit",
            json!({ "limit": "totalInputBytes" }),
        ),
        CombinationError::TraceLimit => {
            err_json("MergeCombinationLimit", json!({ "limit": "traceCells" }))
        }
        CombinationError::WorkLimit => {
            err_json("MergeCombinationLimit", json!({ "limit": "work" }))
        }
        CombinationError::InvalidDiff => {
            err_json("Internal", json!("invalid merge combination diff ranges"))
        }
    }
}

fn merge_combination_candidate_response_with_limit(
    candidate_text: Option<String>,
    max_response_bytes: usize,
) -> *mut c_char {
    let response = MergeCombinationCandidateEnvelope {
        ok: true,
        candidate_text,
    };
    let mut writer = BoundedJsonWriter::new(max_response_bytes);
    if serde_json::to_writer(&mut writer, &response).is_err() {
        if writer.exceeded {
            return err_json(
                "ResponseTooLarge",
                json!({ "maxBytes": max_response_bytes }),
            );
        }
        return err_json(
            "Internal",
            json!("failed to serialize merge combination candidate"),
        );
    }
    match String::from_utf8(writer.bytes) {
        Ok(response_json) => to_c_ptr(response_json),
        Err(_) => err_json(
            "Internal",
            json!("merge combination response was not valid UTF-8"),
        ),
    }
}

fn merge_combination_candidate_response(candidate_text: Option<String>) -> *mut c_char {
    merge_combination_candidate_response_with_limit(candidate_text, MAX_MERGE_RESPONSE_JSON_BYTES)
}

/// Build a bounded, stateless three-way merge projection.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_merge_project_json(request_json: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_MERGE_REQUEST_JSON_BYTES {
            return err_json(
                "RequestTooLarge",
                json!({ "maxBytes": MAX_MERGE_REQUEST_JSON_BYTES }),
            );
        }

        let request: MergeProjectionInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        if request.resolutions.len() > MAX_MERGE_RESOLUTIONS {
            return err_json(
                "MergeLimit",
                json!({ "limit": "resolutions", "max": MAX_MERGE_RESOLUTIONS }),
            );
        }

        let mut resolution_ids = HashSet::with_capacity(request.resolutions.len());
        for resolution in &request.resolutions {
            if !resolution_ids.insert(resolution.conflict_id) {
                return err_json(
                    "InvalidArgument",
                    json!({ "duplicateConflictId": resolution.conflict_id }),
                );
            }
        }

        let mut projection =
            match MergeProjection::new(&request.base, &request.input1, &request.input2) {
                Ok(projection) => projection,
                Err(error) => return merge_error_response(error),
            };
        if let Some(side) = request.accept_all {
            projection.accept_all(side.into());
        }
        for resolution in request.resolutions {
            if let Err(error) =
                projection.accept_conflict(resolution.conflict_id, resolution.side.into())
            {
                return merge_error_response(error);
            }
        }

        let conflicts = projection
            .conflicts_with_result_ranges()
            .map(
                |(conflict, result_start_utf16, result_end_utf16)| MergeConflictResponse {
                    id: conflict.id,
                    base_start_line: conflict.base_start_line,
                    base_end_line_exclusive: conflict.base_end_line_exclusive,
                    result_start_utf16,
                    result_end_utf16,
                    base_text: &conflict.base_text,
                    input1_text: &conflict.input1_text,
                    input2_text: &conflict.input2_text,
                    resolution: match conflict.resolution {
                        Some(InputSide::Input1) => Some("input1"),
                        Some(InputSide::Input2) => Some("input2"),
                        None => None,
                    },
                },
            )
            .collect();
        let response = MergeProjectionEnvelope {
            ok: true,
            projection: MergeProjectionResponse {
                result: projection.result_text(),
                conflict_count: projection.conflict_count(),
                unresolved_conflict_count: projection.unresolved_conflict_count(),
                conflicts,
            },
        };
        let mut writer = BoundedJsonWriter::new(MAX_MERGE_RESPONSE_JSON_BYTES);
        if serde_json::to_writer(&mut writer, &response).is_err() {
            if writer.exceeded {
                return err_json(
                    "ResponseTooLarge",
                    json!({ "maxBytes": MAX_MERGE_RESPONSE_JSON_BYTES }),
                );
            }
            return err_json("Internal", json!("failed to serialize merge projection"));
        }
        match String::from_utf8(writer.bytes) {
            Ok(response_json) => to_c_ptr(response_json),
            Err(_) => err_json("Internal", json!("merge response was not valid UTF-8")),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_merge_project_json")))
}

/// Compute a bounded, stateless smart-combination candidate for one conflict.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_merge_combination_candidate_json(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_MERGE_REQUEST_JSON_BYTES {
            return err_json(
                "RequestTooLarge",
                json!({ "maxBytes": MAX_MERGE_REQUEST_JSON_BYTES }),
            );
        }

        let request: MergeCombinationCandidateInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let candidate_text = match combine_conflict(
            &request.base,
            &request.input1,
            &request.input2,
            CombinationLimits::default(),
        ) {
            Ok(candidate_text) => candidate_text,
            Err(error) => return merge_combination_error_response(error),
        };

        merge_combination_candidate_response(candidate_text)
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_merge_combination_candidate_json"),
        )
    })
}

/// Apply a full Unicode case mapping to a JSON-encoded text fragment.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_transform_case(request_json: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_CASE_TRANSFORM_INPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_INPUT_BYTES }),
            );
        }
        let request: TextCaseInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let transformed = transform_case_text(&request.text, request.uppercase);
        if transformed.len() > MAX_CASE_TRANSFORM_OUTPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_OUTPUT_BYTES }),
            );
        }
        to_c_ptr(json!({ "ok": true, "text": transformed }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_text_transform_case")))
}

/// Apply the Code-OSS Unicode title-boundary transform to a JSON text fragment.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_transform_title_case(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_CASE_TRANSFORM_INPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_INPUT_BYTES }),
            );
        }
        let request: TitleCaseInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let transformed = transform_title_case_text(&request.text);
        if transformed.len() > MAX_CASE_TRANSFORM_OUTPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_OUTPUT_BYTES }),
            );
        }
        to_c_ptr(json!({ "ok": true, "text": transformed }).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_text_transform_title_case"),
        )
    })
}

/// Apply the Code-OSS Unicode camel-case transform to a JSON text fragment.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_transform_camel_case(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_CASE_TRANSFORM_INPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_INPUT_BYTES }),
            );
        }
        let request: TitleCaseInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let transformed = transform_camel_case_text(&request.text);
        if transformed.len() > MAX_CASE_TRANSFORM_OUTPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_OUTPUT_BYTES }),
            );
        }
        to_c_ptr(json!({ "ok": true, "text": transformed }).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_text_transform_camel_case"),
        )
    })
}

/// Apply the Code-OSS Unicode snake-case transform to a JSON text fragment.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_transform_snake_case(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_CASE_TRANSFORM_INPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_INPUT_BYTES }),
            );
        }
        let request: SnakeCaseInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let transformed = transform_snake_case_text(&request.text);
        if transformed.len() > MAX_CASE_TRANSFORM_OUTPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_OUTPUT_BYTES }),
            );
        }
        to_c_ptr(json!({ "ok": true, "text": transformed }).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_text_transform_snake_case"),
        )
    })
}

/// Apply the Code-OSS Unicode Pascal-case transform to a JSON text fragment.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_transform_pascal_case(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_CASE_TRANSFORM_INPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_INPUT_BYTES }),
            );
        }
        let request: PascalCaseInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let transformed = transform_pascal_case_text(&request.text);
        if transformed.len() > MAX_CASE_TRANSFORM_OUTPUT_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_CASE_TRANSFORM_OUTPUT_BYTES }),
            );
        }
        to_c_ptr(json!({ "ok": true, "text": transformed }).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_text_transform_pascal_case"),
        )
    })
}

/// Resolve one bounded Emmet numeric adjustment inside a logical-line window.
/// All caret/range offsets in the request and response are UTF-16 code units.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_text_adjust_number(request_json: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_text = match unsafe { read_c_str(request_json) } {
            Ok(request_text) => request_text,
            Err(error) => return error,
        };
        if request_text.len() > MAX_NUMBER_ADJUSTMENT_JSON_BYTES {
            return err_json(
                "TextTooLarge",
                json!({ "maxBytes": MAX_NUMBER_ADJUSTMENT_JSON_BYTES }),
            );
        }
        let request: NumberAdjustmentInput = match serde_json::from_str(request_text) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        match adjust_number_under_caret(
            &request.text,
            request.caret_utf16,
            request.delta_milli,
            request.includes_line_start,
            request.includes_line_end,
        ) {
            Ok(plan) => to_c_ptr(json!({ "ok": true, "plan": plan }).to_string()),
            Err(NumberAdjustmentError::InvalidUtf16Offset { offset_utf16 }) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Err(NumberAdjustmentError::InvalidDelta { delta_milli }) => {
                err_json("InvalidArgument", json!({ "deltaMilli": delta_milli }))
            }
            Err(NumberAdjustmentError::WindowTooLarge { requested, max }) => err_json(
                "TextTooLarge",
                json!({ "requestedUtf16": requested, "maxUtf16": max }),
            ),
            Err(NumberAdjustmentError::TruncatedNumber) => err_json(
                "TruncatedNumber",
                json!("numeric token crosses the bounded line window"),
            ),
            Err(NumberAdjustmentError::PrecisionOutOfRange { requested, max }) => err_json(
                "PrecisionOutOfRange",
                json!({ "requested": requested, "max": max }),
            ),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_text_adjust_number")))
}

/// Sample system/cgroup memory pressure. On a transition to Critical, cancel pending
/// completions/definition requests and stop registered search processes; editing remains enabled.
#[no_mangle]
pub extern "C" fn alula_resource_status() -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let snapshot = match sample_resource_pressure() {
            Ok(snapshot) => snapshot,
            Err(error) => return err_json("ResourceUnavailable", json!(error)),
        };
        let mut stopped_searches = 0;
        let mut reclaim_error = None;
        if snapshot.transitioned_to_critical {
            cancel_all_completions();
            cancel_all_definitions();
            match ProcessSupervisor::global().stop_registered_kind(ProcessKind::Search) {
                Ok(stopped) => stopped_searches = stopped,
                Err(error) => reclaim_error = Some(error.to_string()),
            }
        }
        to_c_ptr(
            json!({
                "ok": true,
                "pressure": snapshot.pressure.as_str(),
                "totalBytes": snapshot.total_bytes,
                "availableBytes": snapshot.available_bytes,
                "source": snapshot.source.as_str(),
                "transitionedToCritical": snapshot.transitioned_to_critical,
                "stoppedSearchProcesses": stopped_searches,
                "reclaimError": reclaim_error,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_resource_status")))
}

/// Return an on-demand process-tree snapshot for processes registered by Rust or Dart.
#[no_mangle]
pub extern "C" fn alula_process_snapshot() -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let processes = match ProcessSupervisor::global().snapshot() {
            Ok(processes) => processes,
            Err(error) => return err_json("ProcessSnapshotFailed", json!(error.to_string())),
        };
        let processes: Vec<_> = processes
            .into_iter()
            .map(|process| {
                json!({
                    "rootPid": process.root_pid,
                    "pid": process.pid,
                    "parentPid": process.parent_pid,
                    "name": process.name,
                    "label": process.label,
                    "kind": process.kind.as_str(),
                    "workspace": process.workspace,
                    "residentBytes": process.resident_bytes,
                })
            })
            .collect();
        to_c_ptr(json!({ "ok": true, "processes": processes }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_process_snapshot")))
}

/// Register a host-layer child process (for example Dart `Process.start`) for ownership and
/// process-tree reporting. `workspace` may be NULL.
///
/// # Safety
/// `kind` and `label`, and non-null `workspace`, must point to valid NUL-terminated UTF-8 strings
/// that remain readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn alula_process_register(
    pid: u32,
    kind: *const c_char,
    label: *const c_char,
    workspace: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let kind = match read_c_str(kind) {
            Ok(value) => ProcessKind::from_tag(value),
            Err(error) => return error,
        };
        let label = match read_c_str(label) {
            Ok(value) => value.to_string(),
            Err(error) => return error,
        };
        let workspace = if workspace.is_null() {
            None
        } else {
            match read_c_str(workspace) {
                Ok(value) => Some(value.to_string()),
                Err(error) => return error,
            }
        };
        if pid == 0 {
            return err_json("InvalidArgument", json!("pid must be positive"));
        }
        match ProcessSupervisor::global().register_external(
            pid,
            ProcessMetadata {
                label,
                kind,
                workspace,
            },
        ) {
            Ok(()) => to_c_ptr(json!({ "ok": true }).to_string()),
            Err(error) => err_json("ProcessRegisterFailed", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_process_register")))
}

/// Remove a host-layer child registration after its exit future completes.
#[no_mangle]
pub extern "C" fn alula_process_unregister(pid: u32) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        match ProcessSupervisor::global().unregister_external(pid) {
            Ok(()) => to_c_ptr(json!({ "ok": true }).to_string()),
            Err(error) => err_json("ProcessUnregisterFailed", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_process_unregister")))
}

/// 打开文档（初始全量传输仅此一次）。返回 `{"ok":true,"version":1}`。
///
/// # Safety
/// `content` 必须是合法的 NUL 结尾 UTF-8 C 字符串。
#[no_mangle]
pub unsafe extern "C" fn alula_doc_open(id: u64, content: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let content = match read_c_str(content) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let version = registry_lock().open(id, content);
        to_c_ptr(json!({ "ok": true, "version": version }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_open")))
}

/// Set a document's disk/recovery savepoint without changing its text version.
///
/// # Safety
/// `content` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_set_savepoint(id: u64, content: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let content = match read_c_str(content) {
            Ok(content) => content,
            Err(error) => return error,
        };
        if registry_lock().set_savepoint_text(id, content) {
            to_c_ptr(json!({ "ok": true }).to_string())
        } else {
            err_json("UnknownDoc", json!({ "id": id }))
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_set_savepoint")))
}

/// Mark the current document text as its savepoint without changing its version.
#[no_mangle]
pub extern "C" fn alula_doc_mark_saved(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if registry_lock().mark_saved(id) {
            to_c_ptr(json!({ "ok": true }).to_string())
        } else {
            err_json("UnknownDoc", json!({ "id": id }))
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_mark_saved")))
}

/// Return exact dirty state compared with the Rust-owned savepoint.
#[no_mangle]
pub extern "C" fn alula_doc_is_dirty(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| match registry_lock().is_dirty(id) {
        Some(dirty) => to_c_ptr(json!({ "ok": true, "dirty": dirty }).to_string()),
        None => err_json("UnknownDoc", json!({ "id": id })),
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_is_dirty")))
}

/// Compare an external text snapshot with the Rust-owned savepoint.
///
/// # Safety
/// `content` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_savepoint_matches(
    id: u64,
    content: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let content = match read_c_str(content) {
            Ok(content) => content,
            Err(error) => return error,
        };
        match registry_lock().savepoint_matches_text(id, content) {
            Some(matches) => to_c_ptr(json!({ "ok": true, "matches": matches }).to_string()),
            None => err_json("UnknownDoc", json!({ "id": id })),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_savepoint_matches")))
}

/// 应用增量操作。`ops_json` 为 `TextOp` 数组的 JSON（格式见 editor-buffer）。
///
/// # Safety
/// `ops_json` 必须是合法的 NUL 结尾 UTF-8 C 字符串。
#[no_mangle]
pub unsafe extern "C" fn alula_doc_apply(
    id: u64,
    base_version: u64,
    ops_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let s = match read_c_str(ops_json) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let ops: Vec<TextOp> = match serde_json::from_str(s) {
            Ok(v) => v,
            Err(e) => return err_json("ParseError", json!(e.to_string())),
        };
        let result = { registry_lock().apply(id, base_version, &ops) };
        match result {
            Ok(version) => {
                cancel_completions_for_doc(id);
                cancel_semantic_tokens_for_doc(id);
                to_c_ptr(json!({ "ok": true, "version": version }).to_string())
            }
            Err(ApplyError::VersionMismatch { current }) => {
                err_json("VersionMismatch", json!({ "current": current }))
            }
            Err(ApplyError::UnknownDoc) => err_json("UnknownDoc", json!({ "id": id })),
            Err(ApplyError::Buffer(e)) => err_json("BufferError", json!(e.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_apply")))
}

/// Apply a multi-document transaction after validating every document version and range.
/// `edits_json` is an array of `{id, base_version, ops}` objects.
///
/// # Safety
/// `edits_json` must be a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_workspace_edit_transaction(
    edits_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let source = match read_c_str(edits_json) {
            Ok(source) => source,
            Err(error) => return error,
        };
        let inputs: Vec<WorkspaceEditDocumentInput> = match serde_json::from_str(source) {
            Ok(inputs) => inputs,
            Err(error) => return err_json("ParseError", json!(error.to_string())),
        };
        let edits: Vec<_> = inputs
            .into_iter()
            .map(|edit| (edit.id, edit.base_version, edit.ops))
            .collect();
        let result = { registry_lock().apply_workspace_edit(&edits) };
        match result {
            Ok(versions) => {
                for (id, _) in &versions {
                    cancel_completions_for_doc(*id);
                    cancel_semantic_tokens_for_doc(*id);
                }
                to_c_ptr(
                    json!({
                        "ok": true,
                        "versions": versions.iter().map(|(id, version)| json!({
                            "id": id,
                            "version": version,
                        })).collect::<Vec<_>>(),
                    })
                    .to_string(),
                )
            }
            Err(WorkspaceEditError::Empty) => {
                err_json("InvalidWorkspaceEdit", json!("empty transaction"))
            }
            Err(WorkspaceEditError::DuplicateDocument { id }) => {
                err_json("InvalidWorkspaceEdit", json!({ "duplicateDocument": id }))
            }
            Err(WorkspaceEditError::UnknownDocument { id }) => {
                err_json("UnknownDoc", json!({ "id": id }))
            }
            Err(WorkspaceEditError::VersionMismatch { id, current }) => {
                err_json("VersionMismatch", json!({ "id": id, "current": current }))
            }
            Err(WorkspaceEditError::Buffer { id, source }) => err_json(
                "BufferError",
                json!({ "id": id, "detail": source.to_string() }),
            ),
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_workspace_edit_transaction"),
        )
    })
}

/// 全量重同步：返回文档当前版本与全文，Dart 侧据此重建本地状态。
///
/// # Safety
/// 无。
#[no_mangle]
pub extern "C" fn alula_doc_resync(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| match registry_lock().content(id) {
        Some((version, content)) => {
            to_c_ptr(json!({ "ok": true, "version": version, "content": content }).to_string())
        }
        None => err_json("UnknownDoc", json!({ "id": id })),
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_resync")))
}

/// Read a bounded UTF-16 range from the Rust-authoritative document.
/// The returned JSON includes the snapshot version, document size, line count,
/// absolute range and its line/column origin.
#[no_mangle]
pub extern "C" fn alula_doc_read_range(
    id: u64,
    start_utf16: u64,
    max_len_utf16: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(start_utf16) = usize::try_from(start_utf16) else {
            return err_json(
                "InvalidArgument",
                json!("start offset is not representable"),
            );
        };
        let Ok(max_len_utf16) = usize::try_from(max_len_utf16) else {
            return err_json("InvalidArgument", json!("read length is not representable"));
        };
        match registry_lock().read_range(id, start_utf16, max_len_utf16) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(range)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": range.version,
                    "totalUtf16Length": range.total_utf16_length,
                    "lineCount": range.line_count,
                    "startUtf16": range.start_utf16,
                    "endUtf16": range.end_utf16,
                    "startLine": range.start_line,
                    "startCharacter": range.start_character,
                    "text": range.text,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::ReadRangeTooLarge { requested, max })) => err_json(
                "ReadRangeTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_read_range")))
}

/// Resolve a zero-based line to its absolute UTF-16 start offset.
#[no_mangle]
pub extern "C" fn alula_doc_line_offset(id: u64, line: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(line) = usize::try_from(line) else {
            return err_json("InvalidArgument", json!("line index is not representable"));
        };
        match registry_lock().line_offset_utf16(id, line) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(offset)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": offset.version,
                    "totalUtf16Length": offset.total_utf16_length,
                    "lineCount": offset.line_count,
                    "line": offset.line,
                    "offsetUtf16": offset.offset_utf16,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidLine { line, line_count })) => err_json(
                "InvalidLine",
                json!({ "line": line, "lineCount": line_count }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_line_offset")))
}

/// Resolve up to `max_selections` rows of a rectangular selection. Line and
/// column positions use zero-based UTF-16 coordinates; the active row is
/// returned first.
#[no_mangle]
pub extern "C" fn alula_doc_column_selections(
    id: u64,
    anchor_line: u64,
    anchor_column_utf16: u64,
    active_line: u64,
    active_column_utf16: u64,
    max_selections: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let values = (
            usize::try_from(anchor_line),
            usize::try_from(anchor_column_utf16),
            usize::try_from(active_line),
            usize::try_from(active_column_utf16),
            usize::try_from(max_selections),
        );
        let (
            Ok(anchor_line),
            Ok(anchor_column_utf16),
            Ok(active_line),
            Ok(active_column_utf16),
            Ok(max_selections),
        ) = values
        else {
            return err_json(
                "InvalidArgument",
                json!("column selection position is not representable"),
            );
        };

        let registry = registry_lock();
        let Some(version) = registry.version_of(id) else {
            return err_json("UnknownDoc", json!({ "id": id }));
        };
        match registry.column_selections_utf16(
            id,
            anchor_line,
            anchor_column_utf16,
            active_line,
            active_column_utf16,
            max_selections,
        ) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(selections)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": version,
                    "selections": selections,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidLine { line, line_count })) => err_json(
                "InvalidLine",
                json!({ "line": line, "lineCount": line_count }),
            ),
            Some(Err(BufferError::ReadLineCountTooLarge { requested, max })) => err_json(
                "ReadLineCountTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_column_selections")))
}

/// Resolve the line start, smart-Home indentation target and line end for an
/// absolute UTF-16 document offset.
#[no_mangle]
pub extern "C" fn alula_doc_line_boundary(id: u64, offset_utf16: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(offset_utf16) = usize::try_from(offset_utf16) else {
            return err_json("InvalidArgument", json!("offset is not representable"));
        };
        match registry_lock().line_boundary_utf16(id, offset_utf16) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(boundary)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": boundary.version,
                    "line": boundary.line,
                    "startUtf16": boundary.start_utf16,
                    "firstNonWhitespaceUtf16": boundary.first_non_whitespace_utf16,
                    "endUtf16": boundary.end_utf16,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_line_boundary")))
}

/// Read the editor link containing an absolute UTF-16 caret, if present.
#[no_mangle]
pub extern "C" fn alula_doc_link_at(id: u64, offset_utf16: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(offset_utf16) = usize::try_from(offset_utf16) else {
            return err_json("InvalidArgument", json!("offset is not representable"));
        };
        match link_at_utf16(&registry_lock(), id, offset_utf16) {
            Ok((version, link)) => {
                let link = link.map(|link| {
                    json!({
                        "uri": link.uri,
                        "isWeb": link.is_web,
                        "startUtf16": link.start_utf16,
                        "endUtf16": link.end_utf16,
                    })
                });
                to_c_ptr(json!({ "ok": true, "version": version, "link": link }).to_string())
            }
            Err(ApplyError::UnknownDoc) => err_json("UnknownDoc", json!({ "id": id })),
            Err(ApplyError::Buffer(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Err(error) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_link_at")))
}

/// Move a document cursor to the adjacent VS Code word-part boundary.
/// `direction` is 0 for left and 1 for right; offsets use UTF-16 code units.
#[no_mangle]
pub extern "C" fn alula_doc_word_part_offset(
    id: u64,
    offset_utf16: u64,
    direction: u32,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(offset_utf16) = usize::try_from(offset_utf16) else {
            return err_json("InvalidArgument", json!("offset is not representable"));
        };
        let direction = match direction {
            0 => WordPartDirection::Left,
            1 => WordPartDirection::Right,
            value => return err_json("InvalidArgument", json!({ "direction": value })),
        };
        let registry = registry_lock();
        match registry.word_part_offset_utf16(id, offset_utf16, direction) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(destination)) => {
                let Some(version) = registry.version_of(id) else {
                    return err_json("UnknownDoc", json!({ "id": id }));
                };
                to_c_ptr(
                    json!({
                        "ok": true,
                        "version": version,
                        "offsetUtf16": destination,
                    })
                    .to_string(),
                )
            }
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_word_part_offset")))
}

/// Resolve delete-word ranges for a JSON array of absolute UTF-16 caret offsets.
/// `direction` is 0 for left and 1 for right; at most 10,000 carets are accepted.
///
/// # Safety
/// `offsets_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_delete_word_ranges(
    id: u64,
    offsets_json: *const c_char,
    direction: u32,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let offsets_json = match read_c_str(offsets_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        let max_json_bytes = editor_buffer::MAX_WORD_DELETE_CARETS * 21 + 2;
        if offsets_json.len() > max_json_bytes {
            return err_json(
                "InvalidArgument",
                json!({ "message": "caret list JSON exceeds the bounded input size" }),
            );
        }
        let offsets: Vec<u64> = match serde_json::from_str(offsets_json) {
            Ok(offsets) => offsets,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let direction = match direction {
            0 => WordDeleteDirection::Left,
            1 => WordDeleteDirection::Right,
            value => return err_json("InvalidArgument", json!({ "direction": value })),
        };
        let offsets: Result<Vec<usize>, _> = offsets.into_iter().map(usize::try_from).collect();
        let offsets = match offsets {
            Ok(offsets) => offsets,
            Err(_) => return err_json("InvalidArgument", json!("offset is not representable")),
        };
        let registry = registry_lock();
        match registry.word_delete_ranges_utf16(id, &offsets, direction) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(ranges)) => {
                let Some(version) = registry.version_of(id) else {
                    return err_json("UnknownDoc", json!({ "id": id }));
                };
                to_c_ptr(json!({ "ok": true, "version": version, "ranges": ranges }).to_string())
            }
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::WordDeleteCountTooLarge { requested, max })) => err_json(
                "TooManyCarets",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_delete_word_ranges")))
}

/// Resolve line-boundary delete ranges for a JSON array of absolute UTF-16
/// selection pairs. `direction` is 0 for left and 1 for right; at most 10,000
/// selections are accepted.
///
/// # Safety
/// `selections_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_delete_line_ranges(
    id: u64,
    selections_json: *const c_char,
    direction: u32,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let selections_json = match read_c_str(selections_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        let max_json_bytes = editor_buffer::MAX_LINE_DELETE_RANGES * 44 + 2;
        if selections_json.len() > max_json_bytes {
            return err_json(
                "InvalidArgument",
                json!({ "message": "selection list JSON exceeds the bounded input size" }),
            );
        }
        let selections: Vec<[u64; 2]> = match serde_json::from_str(selections_json) {
            Ok(selections) => selections,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let direction = match direction {
            0 => LineDeleteDirection::Left,
            1 => LineDeleteDirection::Right,
            value => return err_json("InvalidArgument", json!({ "direction": value })),
        };
        let selections: Result<Vec<(usize, usize)>, _> = selections
            .into_iter()
            .map(|[start, end]| {
                usize::try_from(start)
                    .and_then(|start| usize::try_from(end).map(|end| (start, end)))
            })
            .collect();
        let selections = match selections {
            Ok(selections) => selections,
            Err(_) => return err_json("InvalidArgument", json!("offset is not representable")),
        };
        let registry = registry_lock();
        match registry.line_delete_ranges_utf16(id, &selections, direction) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(ranges)) => {
                let Some(version) = registry.version_of(id) else {
                    return err_json("UnknownDoc", json!({ "id": id }));
                };
                to_c_ptr(json!({ "ok": true, "version": version, "ranges": ranges }).to_string())
            }
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::LineDeleteCountTooLarge { requested, max })) => err_json(
                "TooManySelections",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidDeleteRange {
                start_utf16,
                end_utf16,
            })) => err_json(
                "InvalidRange",
                json!({ "startUtf16": start_utf16, "endUtf16": end_utf16 }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_delete_line_ranges")))
}

/// Resolve a bounded Code-OSS toggle-line-comment edit plan for absolute UTF-16
/// selections in one Rust document snapshot.
///
/// # Safety
/// `request_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_toggle_line_comment(request_json: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_json = match read_c_str(request_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        if request_json.len() > MAX_LINE_COMMENT_JSON_BYTES {
            return err_json(
                "InvalidArgument",
                json!({ "message": "line-comment request JSON exceeds the bounded input size" }),
            );
        }
        let input: LineCommentInput = match serde_json::from_str(request_json) {
            Ok(input) => input,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let selections: Result<Vec<(usize, usize)>, _> = input
            .selections
            .into_iter()
            .map(|[start, end]| {
                usize::try_from(start)
                    .and_then(|start| usize::try_from(end).map(|end| (start, end)))
            })
            .collect();
        let selections = match selections {
            Ok(selections) => selections,
            Err(_) => return err_json("InvalidArgument", json!("offset is not representable")),
        };

        let registry = registry_lock();
        let plan = if let Some(no_indent) = input.no_indent {
            registry.toggle_configured_line_comment_utf16(
                input.id,
                &selections,
                &input.line_comment,
                no_indent,
            )
        } else {
            registry.toggle_line_comment_utf16(input.id, &selections, &input.line_comment)
        };
        match plan {
            None => err_json("UnknownDoc", json!({ "id": input.id })),
            Some(Ok(plan)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": plan.version,
                    "edits": plan.edits,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::LineCommentCountTooLarge { requested, max })) => err_json(
                "TooManySelections",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidLineCommentToken)) => {
                err_json("InvalidToken", json!({ "lineComment": input.line_comment }))
            }
            Some(Err(BufferError::OverlappingLineCommentSelections)) => err_json(
                "OverlappingSelections",
                json!("selections cover shared lines"),
            ),
            Some(Err(BufferError::LineCommentIndentTooLarge { requested, max })) => err_json(
                "IndentTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidDeleteRange {
                start_utf16,
                end_utf16,
            })) => err_json(
                "InvalidRange",
                json!({ "startUtf16": start_utf16, "endUtf16": end_utf16 }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_toggle_line_comment")))
}

/// Inspect a bounded, UTF-16-aligned snapshot. Brackets can span read pages.
///
/// # Safety
/// request_json must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_inspect_editing(request_json: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request = match read_c_str(request_json) {
            Ok(request) if request.len() <= 512 * 1024 => request,
            Ok(_) => {
                return err_json(
                    "InvalidArgument",
                    json!("Editing inspection request is too large"),
                )
            }
            Err(error) => return error,
        };
        let input: EditingInspectionInput = match serde_json::from_str(request) {
            Ok(input) => input,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        if input.context_offsets.len() > editor_buffer::MAX_LINE_COMMENT_SELECTIONS
            || !input.rules.is_bounded()
        {
            return err_json(
                "InvalidArgument",
                json!("Editing inspection rules or offsets exceed limits"),
            );
        }
        let registry = registry_lock();
        let length = match registry.read_range(input.id, 0, 0) {
            Some(Ok(snapshot)) => snapshot.total_utf16_length,
            Some(Err(error)) => return err_json("InvalidRange", json!(error.to_string())),
            None => return err_json("UnknownDoc", json!({ "id": input.id })),
        };
        let page = editor_buffer::MAX_READ_RANGE_UTF16;
        let budget = if input.bracket_offset.is_some() {
            MAX_EDITING_UTF16
        } else {
            page
        };
        let origin = input
            .context_offsets
            .iter()
            .copied()
            .chain(input.bracket_offset)
            .filter(|&offset| offset <= length)
            .min()
            .unwrap_or(0)
            .saturating_sub(budget / 2)
            .min(length.saturating_sub(budget));
        let (origin, snapshot) = match registry.read_range(input.id, origin, page) {
            Some(Err(BufferError::InvalidUtf16Offset { .. })) if origin > 0 => {
                (origin - 1, registry.read_range(input.id, origin - 1, page))
            }
            result => (origin, result),
        };
        let mut snapshot = match snapshot {
            Some(Ok(snapshot)) => snapshot,
            Some(Err(error)) => return err_json("InvalidRange", json!(error.to_string())),
            None => return err_json("UnknownDoc", json!({ "id": input.id })),
        };
        // One registry guard keeps the pages on a single version. A split
        // surrogate rounds a page down, so continue from the returned end.
        let end = length.min(origin.saturating_add(budget));
        while snapshot.end_utf16 < end {
            let cursor = snapshot.end_utf16;
            match registry.read_range(input.id, cursor, page.min(end - cursor)) {
                Some(Ok(next)) if next.end_utf16 > cursor => {
                    snapshot.text.push_str(&next.text);
                    snapshot.end_utf16 = next.end_utf16;
                }
                Some(Ok(_)) => break,
                Some(Err(error)) => return err_json("InvalidRange", json!(error.to_string())),
                None => return err_json("UnknownDoc", json!({ "id": input.id })),
            }
        }
        drop(registry);
        let local_offsets = input
            .context_offsets
            .iter()
            .map(|&offset| offset.checked_sub(origin).unwrap_or(usize::MAX))
            .collect::<Vec<_>>();
        let inspection = inspect_editing(
            &snapshot.text,
            &input.rules,
            &local_offsets,
            input
                .bracket_offset
                .and_then(|offset| offset.checked_sub(origin)),
        )
        .map(|mut inspection| {
            if let Some(pair) = &mut inspection.matching_brackets {
                for offset in pair.open.iter_mut().chain(&mut pair.close) {
                    *offset += origin;
                }
            }
            inspection
        });
        to_c_ptr(json!({ "ok": true, "inspection": inspection }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_inspect_editing")))
}

/// Plan indentation changes or folding ranges from bounded line classifications.
///
/// # Safety
/// request_json must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_plan_configured_lines(request_json: *const c_char) -> *mut c_char {
    #[derive(Deserialize)]
    struct Request {
        operation: ConfiguredLinePlan,
        lines: Vec<(usize, u8)>,
    }

    catch_unwind(AssertUnwindSafe(|| {
        let request = match read_c_str(request_json) {
            Ok(request) if request.len() <= 128 * 1024 => request,
            Ok(_) => return err_json("InvalidArgument", json!("Line classification is too large")),
            Err(error) => return error,
        };
        let request: Request = match serde_json::from_str(request) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        match plan_configured_lines(&request.lines, request.operation) {
            Some(plan) => to_c_ptr(json!({ "ok": true, "plan": plan }).to_string()),
            None => err_json(
                "InvalidArgument",
                json!("Line plan exceeds supported limits"),
            ),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_plan_configured_lines")))
}

/// Resolve a bounded Code-OSS toggle-block-comment edit plan for absolute UTF-16
/// selections in one Rust document snapshot.
///
/// # Safety
/// request_json must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_toggle_block_comment(
    request_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let request_json = match read_c_str(request_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        if request_json.len() > MAX_BLOCK_COMMENT_JSON_BYTES {
            return err_json(
                "InvalidArgument",
                json!({ "message": "block-comment request JSON exceeds the bounded input size" }),
            );
        }
        let input: BlockCommentInput = match serde_json::from_str(request_json) {
            Ok(input) => input,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let selections: Result<Vec<(usize, usize)>, _> = input
            .selections
            .into_iter()
            .map(|[start, end]| {
                usize::try_from(start)
                    .and_then(|start| usize::try_from(end).map(|end| (start, end)))
            })
            .collect();
        let selections = match selections {
            Ok(selections) => selections,
            Err(_) => return err_json("InvalidArgument", json!("offset is not representable")),
        };

        let registry = registry_lock();
        match registry.toggle_block_comment_utf16(
            input.id,
            &selections,
            &input.start_token,
            &input.end_token,
            input.insert_space,
        ) {
            None => err_json("UnknownDoc", json!({ "id": input.id })),
            Some(Ok(plan)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": plan.version,
                    "edits": plan.edits,
                    "selections": plan.selections,
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::InvalidDeleteRange {
                start_utf16,
                end_utf16,
            })) => err_json(
                "InvalidRange",
                json!({ "startUtf16": start_utf16, "endUtf16": end_utf16 }),
            ),
            Some(Err(BufferError::BlockCommentCountTooLarge { requested, max })) => err_json(
                "TooManySelections",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidBlockCommentToken)) => err_json(
                "InvalidToken",
                json!({ "startToken": input.start_token, "endToken": input.end_token }),
            ),
            Some(Err(BufferError::BlockCommentScanTooLarge { requested, max }))
            | Some(Err(BufferError::BlockCommentLineTooLarge { requested, max })) => err_json(
                "TextTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::OverlappingBlockCommentSelections)) => err_json(
                "OverlappingSelections",
                json!("selections would produce overlapping block-comment edits"),
            ),
            Some(Err(error)) => err_json("InvalidArgument", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_toggle_block_comment")))
}

/// Resolve a bounded Code-OSS trim-trailing-whitespace plan for one document.
/// The returned deletion ranges use absolute UTF-16 offsets.
#[no_mangle]
pub extern "C" fn alula_doc_trim_trailing_whitespace(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let registry = registry_lock();
        match registry.trim_trailing_whitespace_utf16(id) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(plan)) => {
                let output = json!({
                    "ok": true,
                    "version": plan.version,
                    "edits": plan.edits,
                })
                .to_string();
                if output.len() > MAX_TRIM_TRAILING_WHITESPACE_OUTPUT_BYTES {
                    return err_json(
                        "TextTooLarge",
                        json!({
                            "requested": output.len(),
                            "max": MAX_TRIM_TRAILING_WHITESPACE_OUTPUT_BYTES,
                        }),
                    );
                }
                to_c_ptr(output)
            }
            Some(Err(BufferError::TrailingWhitespaceScanTooLarge { requested, max }))
            | Some(Err(BufferError::TrailingWhitespaceDeleteTooLarge { requested, max })) => {
                err_json(
                    "TextTooLarge",
                    json!({ "requested": requested, "max": max }),
                )
            }
            Some(Err(BufferError::TrailingWhitespaceEditCountTooLarge { requested, max })) => {
                err_json(
                    "TooManyEdits",
                    json!({ "requested": requested, "max": max }),
                )
            }
            Some(Err(error)) => err_json("InvalidArgument", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_doc_trim_trailing_whitespace"),
        )
    })
}

/// Resolve a bounded full-document indentation conversion plan. `insert_spaces`
/// must be 0 or 1; all edit coordinates are absolute UTF-16 offsets.
#[no_mangle]
pub extern "C" fn alula_doc_convert_indentation(
    id: u64,
    insert_spaces: u8,
    tab_size: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if insert_spaces > 1 {
            return err_json("InvalidArgument", json!({ "insertSpaces": insert_spaces }));
        }
        let Ok(tab_size) = usize::try_from(tab_size) else {
            return err_json("InvalidArgument", json!("tab size is not representable"));
        };
        let registry = registry_lock();
        match registry.convert_indentation_utf16(id, insert_spaces == 1, tab_size) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(plan)) => {
                let output = json!({ "ok": true, "plan": plan }).to_string();
                if output.len() > MAX_INDENTATION_CONVERSION_OUTPUT_BYTES {
                    return err_json(
                        "TextTooLarge",
                        json!({
                            "requested": output.len(),
                            "max": MAX_INDENTATION_CONVERSION_OUTPUT_BYTES,
                        }),
                    );
                }
                to_c_ptr(output)
            }
            Some(Err(BufferError::InvalidIndentationTabSize { requested, max })) => err_json(
                "InvalidArgument",
                json!({ "tabSize": requested, "max": max }),
            ),
            Some(Err(BufferError::IndentationConversionScanTooLarge { requested, max }))
            | Some(Err(BufferError::IndentationConversionPayloadTooLarge { requested, max })) => {
                err_json(
                    "TextTooLarge",
                    json!({ "requested": requested, "max": max }),
                )
            }
            Some(Err(BufferError::IndentationConversionEditCountTooLarge { requested, max })) => {
                err_json(
                    "TooManyEdits",
                    json!({ "requested": requested, "max": max }),
                )
            }
            Some(Err(error)) => err_json("InvalidArgument", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_convert_indentation")))
}

/// Resolve bounded Code-OSS transpose edit plans for a JSON array of absolute
/// UTF-16 caret offsets. At most 10,000 caret positions are accepted.
///
/// # Safety
/// `offsets_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_transpose_ranges(
    id: u64,
    offsets_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let offsets_json = match read_c_str(offsets_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        let max_json_bytes = editor_buffer::MAX_TRANSPOSE_CARETS * 21 + 2;
        if offsets_json.len() > max_json_bytes {
            return err_json(
                "InvalidArgument",
                json!({ "message": "caret list JSON exceeds the bounded input size" }),
            );
        }
        let offsets: Vec<u64> = match serde_json::from_str(offsets_json) {
            Ok(offsets) => offsets,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let offsets: Result<Vec<usize>, _> = offsets.into_iter().map(usize::try_from).collect();
        let offsets = match offsets {
            Ok(offsets) => offsets,
            Err(_) => return err_json("InvalidArgument", json!("offset is not representable")),
        };

        let registry = registry_lock();
        match registry.transpose_ranges_utf16(id, &offsets) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(plans)) => {
                let Some(version) = registry.version_of(id) else {
                    return err_json("UnknownDoc", json!({ "id": id }));
                };
                let result = json!({ "ok": true, "version": version, "plans": plans }).to_string();
                if result.len() > MAX_TRANSPOSE_OUTPUT_BYTES {
                    return err_json(
                        "OutputTooLarge",
                        json!({ "maxBytes": MAX_TRANSPOSE_OUTPUT_BYTES }),
                    );
                }
                to_c_ptr(result)
            }
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::TransposeCountTooLarge { requested, max })) => err_json(
                "TooManyCarets",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_transpose_ranges")))
}

/// Resolve bounded UTF-16 paste-overwrite ranges. Each input triple is
/// `[selectionStart, selectionEnd, insertedTextLength]`; the result is tied to
/// the current Rust document version.
///
/// # Safety
/// `ranges_json` must point to a valid NUL-terminated UTF-8 C string.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_overtype_paste_ranges(
    id: u64,
    ranges_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let ranges_json = match read_c_str(ranges_json) {
            Ok(json) => json,
            Err(error) => return error,
        };
        let max_json_bytes = editor_buffer::MAX_OVERTYPE_PASTE_RANGES * 66 + 2;
        if ranges_json.len() > max_json_bytes {
            return err_json(
                "InvalidArgument",
                json!({ "message": "overtype-paste range JSON exceeds the bounded input size" }),
            );
        }
        let ranges: Vec<[u64; 3]> = match serde_json::from_str(ranges_json) {
            Ok(ranges) => ranges,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let ranges: Result<Vec<(usize, usize, usize)>, _> = ranges
            .into_iter()
            .map(|[start, end, inserted]| {
                usize::try_from(start).and_then(|start| {
                    usize::try_from(end).and_then(|end| {
                        usize::try_from(inserted).map(|inserted| (start, end, inserted))
                    })
                })
            })
            .collect();
        let ranges = match ranges {
            Ok(ranges) => ranges,
            Err(_) => return err_json("InvalidArgument", json!("range is not representable")),
        };

        let registry = registry_lock();
        match registry.overtype_paste_ranges_utf16(id, &ranges) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(ranges)) => {
                let Some(version) = registry.version_of(id) else {
                    return err_json("UnknownDoc", json!({ "id": id }));
                };
                to_c_ptr(json!({ "ok": true, "version": version, "ranges": ranges }).to_string())
            }
            Some(Err(BufferError::InvalidUtf16Offset { offset_utf16 })) => {
                err_json("InvalidUtf16Offset", json!({ "offsetUtf16": offset_utf16 }))
            }
            Some(Err(BufferError::OvertypePasteCountTooLarge { requested, max })) => err_json(
                "TooManySelections",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidOvertypePasteRange {
                start_utf16,
                end_utf16,
            })) => err_json(
                "InvalidRange",
                json!({ "startUtf16": start_utf16, "endUtf16": end_utf16 }),
            ),
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_doc_overtype_paste_ranges"),
        )
    })
}

/// Convert an absolute Rust-document UTF-16 offset to an LSP UTF-16 position.
#[no_mangle]
pub extern "C" fn alula_doc_position(id: u64, offset_utf16: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(offset_utf16) = usize::try_from(offset_utf16) else {
            return err_json("InvalidArgument", json!("offset is not representable"));
        };
        let reg = registry_lock();
        let Some(version) = reg.version_of(id) else {
            return err_json("UnknownDoc", json!({ "id": id }));
        };
        let Some((line, character)) = reg.line_col(id, offset_utf16) else {
            return err_json(
                "InvalidUtf16Offset",
                json!({ "id": id, "offsetUtf16": offset_utf16 }),
            );
        };
        to_c_ptr(
            json!({
                "ok": true,
                "version": version,
                "line": line,
                "character": character,
                "offsetUtf16": offset_utf16,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_position")))
}

/// Convert a zero-based LSP UTF-16 line/character position to an absolute
/// Rust-document UTF-16 offset. Columns beyond line end are clamped; a column
/// inside a surrogate pair is moved back to its scalar boundary.
#[no_mangle]
pub extern "C" fn alula_doc_position_offset(id: u64, line: u64, character: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let (line, character) = match (usize::try_from(line), usize::try_from(character)) {
            (Ok(line), Ok(character)) => (line, character),
            _ => return err_json("InvalidArgument", json!("position is not representable")),
        };
        let reg = registry_lock();
        if reg.version_of(id).is_none() {
            return err_json("UnknownDoc", json!({ "id": id }));
        }
        let Some(Ok(line_start)) = reg.line_offset_utf16(id, line) else {
            return err_json("InvalidLine", json!({ "id": id, "line": line }));
        };
        let line_end = if line
            .checked_add(1)
            .is_some_and(|next| next < line_start.line_count)
        {
            let next_line = line + 1;
            match reg.line_offset_utf16(id, next_line) {
                Some(Ok(next)) if next.version == line_start.version => next.offset_utf16,
                _ => return err_json("InvalidLine", json!({ "id": id, "line": next_line })),
            }
        } else {
            line_start.total_utf16_length
        };

        let mut line_ending_len = 0usize;
        if line_end > line_start.offset_utf16 {
            if let Some(Ok(last)) = reg.read_range(id, line_end - 1, 1) {
                if last.text == "\n" {
                    line_ending_len = 1;
                    if line_end >= line_start.offset_utf16 + 2 {
                        if let Some(Ok(before_last)) = reg.read_range(id, line_end - 2, 1) {
                            if before_last.text == "\r" {
                                line_ending_len = 2;
                            }
                        }
                    }
                }
            }
        }

        let content_end = line_end.saturating_sub(line_ending_len);
        let content_len = content_end.saturating_sub(line_start.offset_utf16);
        let mut offset_utf16 = line_start.offset_utf16 + character.min(content_len);
        if offset_utf16 > line_start.offset_utf16
            && matches!(
                reg.read_range(id, offset_utf16, 1),
                Some(Err(BufferError::InvalidUtf16Offset { .. }))
            )
        {
            offset_utf16 -= 1;
        }
        to_c_ptr(
            json!({
                "ok": true,
                "version": line_start.version,
                "line": line,
                "character": offset_utf16 - line_start.offset_utf16,
                "offsetUtf16": offset_utf16,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_position_offset")))
}

/// Read a bounded batch of UTF-16 line windows from one Rust document snapshot.
#[no_mangle]
pub extern "C" fn alula_doc_read_lines(
    id: u64,
    first_line: u64,
    max_lines: u64,
    horizontal_start_utf16: u64,
    max_line_utf16: u64,
    max_total_utf16: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Ok(first_line) = usize::try_from(first_line) else {
            return err_json("InvalidArgument", json!("first line is not representable"));
        };
        let Ok(max_lines) = usize::try_from(max_lines) else {
            return err_json("InvalidArgument", json!("line count is not representable"));
        };
        let Ok(horizontal_start_utf16) = usize::try_from(horizontal_start_utf16) else {
            return err_json(
                "InvalidArgument",
                json!("horizontal offset is not representable"),
            );
        };
        let Ok(max_line_utf16) = usize::try_from(max_line_utf16) else {
            return err_json(
                "InvalidArgument",
                json!("per-line read length is not representable"),
            );
        };
        let Ok(max_total_utf16) = usize::try_from(max_total_utf16) else {
            return err_json(
                "InvalidArgument",
                json!("total read length is not representable"),
            );
        };

        match registry_lock().read_lines(
            id,
            first_line,
            max_lines,
            horizontal_start_utf16,
            max_line_utf16,
            max_total_utf16,
        ) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(Ok(page)) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": page.version,
                    "totalUtf16Length": page.total_utf16_length,
                    "lineCount": page.line_count,
                    "firstLine": page.first_line,
                    "lines": page.lines.into_iter().map(|line| json!({
                        "line": line.line,
                        "startUtf16": line.start_utf16,
                        "endUtf16": line.end_utf16,
                        "text": line.text,
                    })).collect::<Vec<_>>(),
                })
                .to_string(),
            ),
            Some(Err(BufferError::InvalidLine { line, line_count })) => err_json(
                "InvalidLine",
                json!({ "line": line, "lineCount": line_count }),
            ),
            Some(Err(BufferError::ReadRangeTooLarge { requested, max })) => err_json(
                "ReadRangeTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::ReadLineCountTooLarge { requested, max })) => err_json(
                "ReadLineCountTooLarge",
                json!({ "requested": requested, "max": max }),
            ),
            Some(Err(BufferError::InvalidLineWindow { .. })) => {
                err_json("InvalidLineWindow", json!("invalid line window limits"))
            }
            Some(Err(error)) => err_json("InvalidRange", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_read_lines")))
}

/// Read a bounded, evenly sampled minimap snapshot from one Rust document.
#[no_mangle]
pub extern "C" fn alula_doc_minimap_sample(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        match registry_lock().minimap_sample(id) {
            None => err_json("UnknownDoc", json!({ "id": id })),
            Some(sample) => to_c_ptr(
                json!({
                    "ok": true,
                    "version": sample.version,
                    "totalUtf16Length": sample.total_utf16_length,
                    "lineCount": sample.line_count,
                    "lines": sample.lines.into_iter().map(|line| json!({
                        "line": line.line,
                        "startUtf16": line.start_utf16,
                        "utf16Length": line.utf16_length,
                        "text": line.text,
                    })).collect::<Vec<_>>(),
                })
                .to_string(),
            ),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_minimap_sample")))
}

/// Retain another view of the same process-wide document and return its version.
#[no_mangle]
pub extern "C" fn alula_doc_retain_view(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| match registry_lock().retain_view(id) {
        Some(version) => to_c_ptr(json!({ "ok": true, "version": version }).to_string()),
        None => err_json("UnknownDoc", json!(id)),
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_retain_view")))
}

/// 关闭一个文档视图，最后一个视图退出时释放缓冲区。
#[no_mangle]
pub extern "C" fn alula_doc_close(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let removed = {
            let mut reg = registry_lock();
            if reg.release_additional_view(id) {
                return to_c_ptr(json!({ "ok": true, "removed": false }).to_string());
            }
            reg.close(id)
        };
        cancel_completions_for_doc(id);
        cancel_semantic_tokens_for_doc(id);
        cancel_definitions_for_doc(id);
        to_c_ptr(json!({ "ok": true, "removed": removed }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_close")))
}

// ---------- 导出函数：文档 URI ----------

/// # Safety
/// `uri` 必须是合法的 NUL 结尾 UTF-8 C 字符串。
#[no_mangle]
pub unsafe extern "C" fn alula_doc_set_uri(id: u64, uri: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let uri = match read_c_str(uri) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        cancel_completions_for_doc(id);
        cancel_semantic_tokens_for_doc(id);
        cancel_definitions_for_doc(id);
        let known = registry_lock().set_uri(id, uri);
        to_c_ptr(json!({ "ok": true, "known": known }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_set_uri")))
}

// ---------- 导出函数：LSP ----------

/// 启动语言服务器并挂接到文档。
/// `cmd_json` 为命令数组 JSON，如 `["rust-analyzer"]`。
///
/// # Safety
/// 两个字符串参数必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_start(
    id: u64,
    workspace_root: *const c_char,
    cmd_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let root = match read_c_str(workspace_root) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        let cmd_s = match read_c_str(cmd_json) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let cmd: Vec<String> = match serde_json::from_str(cmd_s) {
            Ok(v) => v,
            Err(e) => return err_json("ParseError", json!(e.to_string())),
        };
        if registry_lock().version_of(id).is_none() {
            return to_c_ptr(json!({"ok": true, "attached": false}).to_string());
        }
        let known = match crate::language_services::attach_lsp_for_workspace(
            id,
            &root,
            &cmd,
            crate::language_services::ServiceFamily::Default,
        ) {
            Ok(known) => known,
            Err(error) => return err_json("SpawnFailed", json!(error)),
        };
        to_c_ptr(json!({ "ok": true, "attached": known }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_start")))
}

/// 停止并回收文档的 LSP 进程。
#[no_mangle]
pub extern "C" fn alula_lsp_stop(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_completions_for_doc(id);
        cancel_semantic_tokens_for_doc(id);
        cancel_definitions_for_doc(id);
        let server = registry_lock().detach_lsp(id);
        // A detached document closes its server-side mirror. Other
        // documents may still use the workspace process.
        to_c_ptr(json!({ "ok": true, "detached": server }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_stop")))
}

/// 完成指定工作区的 LSP shutdown/exit 握手并回收服务进程。
///
/// # Safety
/// `workspace_root` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_shutdown_workspace(
    workspace_root: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let root = match read_c_str(workspace_root) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        match crate::lsp_shutdown_for_workspace(&root) {
            Ok(stopped) => to_c_ptr(json!({ "ok": true, "stopped": stopped }).to_string()),
            Err(e) => err_json("ShutdownFailed", json!(e)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_shutdown_workspace")))
}

/// Attach a document only if the requested workspace already has a live service.
///
/// # Safety
/// The root must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_attach_running(id: u64, root: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let root = match read_c_str(root) {
            Ok(root) => root,
            Err(error) => return error,
        };
        let attached = crate::language_services::attach_running_lsp_for_workspace(
            id,
            root,
            crate::language_services::ServiceFamily::Default,
        );
        to_c_ptr(json!({"ok": true, "attached": attached}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_attach_running")))
}

/// Observe a workspace's language process without launching one.
///
/// # Safety
/// The root must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_workspace_status(root: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let root = match read_c_str(root) {
            Ok(root) => root,
            Err(error) => return error,
        };
        let status = crate::language_services::lsp_workspace_status(
            root,
            crate::language_services::ServiceFamily::Default,
        );
        to_c_ptr(json!({"ok": true, "service": status}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_workspace_status")))
}

/// 以文档当前全文发送 didOpen（需已 set_uri）。版本取当前版本。
///
/// # Safety
/// `language_id` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_did_open(id: u64, language_id: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let lang = match read_c_str(language_id) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        let mut reg = registry_lock();
        let Some(uri) = reg.uri_of(id) else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let Some(server) = reg.lsp_of(id) else {
            return err_json("NoLsp", json!({ "id": id }));
        };
        let Some(buffer) = reg.text_buffer(id) else {
            return err_json("UnknownDoc", json!({ "id": id }));
        };
        match server.did_open_buffer(&uri, &lang, buffer) {
            Ok(()) => {
                reg.advance_language_generation(id);
                to_c_ptr(json!({ "ok": true }).to_string())
            }
            Err(e) => err_json("SendFailed", json!(e)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_did_open")))
}

/// 发送文档 didClose，但保留 Rust 文档缓冲区，供 URI 迁移后重新 didOpen。
#[no_mangle]
pub extern "C" fn alula_lsp_did_close(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_completions_for_doc(id);
        cancel_semantic_tokens_for_doc(id);
        cancel_definitions_for_doc(id);
        let mut reg = registry_lock();
        if reg.version_of(id).is_none() {
            return err_json("UnknownDoc", json!({ "id": id }));
        }
        let Some(uri) = reg.uri_of(id) else {
            return to_c_ptr(json!({ "ok": true, "closed": false }).to_string());
        };
        let Some(server) = reg.lsp_of(id) else {
            return to_c_ptr(json!({ "ok": true, "closed": false }).to_string());
        };
        reg.advance_language_generation(id);
        match server.did_close(&uri) {
            Ok(()) => to_c_ptr(json!({ "ok": true, "closed": true }).to_string()),
            Err(e) => err_json("SendFailed", json!(e)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_did_close")))
}

/// 该文档 URI 的最新诊断快照（轮询式；RA 在后台推送，这里只读缓存）。
#[no_mangle]
pub extern "C" fn alula_diagnostics(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let reg = registry_lock();
        let Some(uri) = reg.uri_of(id) else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let Some(server) = reg.lsp_of(id) else {
            return err_json("NoLsp", json!({ "id": id }));
        };
        let diags = server.diagnostics(&uri);
        to_c_ptr(
            json!({
                "ok": true,
                "count": diags.len(),
                "items": diags,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_diagnostics")))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UnopenedDiagnosticQuery {
    cursor_uri: Option<String>,
    open_uris: Vec<String>,
    forward: bool,
    sort_order: Option<String>,
    #[serde(default)]
    owner_document_ids: Vec<u64>,
}

fn diagnostic_servers(id: u64, owners: &[u64]) -> Vec<Arc<LspServer>> {
    let registry = registry_lock();
    std::iter::once(&id)
        .chain(owners.iter().take(64))
        .filter_map(|id| registry.lsp_of(*id))
        .collect()
}

fn typescript_marker_sources(
    id: u64,
    owners: &[u64],
) -> Vec<Arc<crate::typescript_services::TsWorkspace>> {
    let registry = registry_lock();
    std::iter::once(&id)
        .chain(owners.iter().take(64))
        .filter_map(|id| registry.typescript_document(*id))
        .filter(|document| document.workspace.server.is_alive())
        .map(|document| Arc::clone(&document.workspace))
        .collect()
}

/// Return one unopened file candidate from the language server attached to id.
///
/// # Safety
/// query_json must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_next_unopened_diagnostic(
    id: u64,
    query_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match read_c_str(query_json) {
            Ok(input) => input,
            Err(error) => return error,
        };
        let query: UnopenedDiagnosticQuery = match serde_json::from_str(input) {
            Ok(query) => query,
            Err(error) => return err_json("ParseError", json!(error.to_string())),
        };
        let servers = diagnostic_servers(id, &query.owner_document_ids);
        let sources = typescript_marker_sources(id, &query.owner_document_ids);
        let php = php_lint::marker_sources(id, &query.owner_document_ids);
        if servers.is_empty() && sources.is_empty() && php.is_empty() {
            return err_json("NoLsp", json!({ "id": id }));
        }
        let servers = servers.iter().map(Arc::as_ref).collect::<Vec<_>>();
        let markers = sources
            .iter()
            .map(|source| &source.markers)
            .chain(php.iter().map(Arc::as_ref))
            .collect::<Vec<_>>();
        let candidate = LspServer::next_workspace_marker(
            &servers,
            &markers,
            query.cursor_uri.as_deref(),
            &query.open_uris,
            query.forward,
            query.sort_order.as_deref() == Some("position"),
        );
        to_c_ptr(json!({ "ok": true, "candidate": candidate }).to_string())
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_lsp_next_unopened_diagnostic"),
        )
    })
}

/// Read a snapshot page of unopened diagnostics from the server attached to id.
///
/// # Safety
/// query_json must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_unopened_diagnostics_page(
    id: u64,
    query_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match read_c_str(query_json) {
            Ok(input) => input,
            Err(error) => return error,
        };
        #[derive(Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct ScopedProblemsRequest {
            #[serde(default)]
            owner_document_ids: Vec<u64>,
            #[serde(flatten)]
            page: editor_lsp::WorkspaceDiagnosticPageRequest,
        }
        let request: ScopedProblemsRequest = match serde_json::from_str(input) {
            Ok(request) => request,
            Err(error) => return err_json("ParseError", json!(error.to_string())),
        };
        let servers = diagnostic_servers(id, &request.owner_document_ids);
        let sources = typescript_marker_sources(id, &request.owner_document_ids);
        let php = php_lint::marker_sources(id, &request.owner_document_ids);
        if servers.is_empty() && sources.is_empty() && php.is_empty() {
            return err_json("NoLsp", json!({ "id": id }));
        }
        let servers = servers.iter().map(Arc::as_ref).collect::<Vec<_>>();
        let markers = sources
            .iter()
            .map(|source| &source.markers)
            .chain(php.iter().map(Arc::as_ref))
            .collect::<Vec<_>>();
        match LspServer::workspace_markers_page(&servers, &markers, request.page) {
            Ok(page) => to_c_ptr(json!({ "ok": true, "page": page }).to_string()),
            Err(error) => err_json("InvalidDiagnosticPage", json!(error)),
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_lsp_unopened_diagnostics_page"),
        )
    })
}

/// Subscribe to changes in the diagnostic cache for the workspace of id.
/// A null result means the workspace is unavailable or already subscribed.
///
/// # Safety
/// A provided callback must be valid until the subscription is closed and
/// must post a signal without reentering the diagnostics cache.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_diagnostics_subscribe(
    id: u64,
    callback: Option<extern "C" fn()>,
) -> *mut std::ffi::c_void {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(callback) = callback else {
            return std::ptr::null_mut();
        };
        let Some(server) = registry_lock().lsp_of(id) else {
            return std::ptr::null_mut();
        };
        server
            .subscribe_diagnostics(callback)
            .map_or(std::ptr::null_mut(), |subscription| {
                Box::into_raw(Box::new(subscription)).cast()
            })
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Allow another diagnostic signal before checking the current snapshot.
///
/// # Safety
/// handle must be null or a live subscription from this library.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_diagnostics_resume(handle: *mut std::ffi::c_void) {
    if let Some(subscription) =
        unsafe { handle.cast::<editor_lsp::DiagnosticSubscription>().as_ref() }
    {
        subscription.resume();
    }
}

/// Remove the subscription before closing the callback.
///
/// # Safety
/// handle must be null or a live subscription from this library. Each
/// non-null handle can be closed once with no concurrent use of that handle.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_diagnostics_unsubscribe(handle: *mut std::ffi::c_void) {
    if !handle.is_null() {
        drop(unsafe { Box::from_raw(handle.cast::<editor_lsp::DiagnosticSubscription>()) });
    }
}

/// Read semantic-token capabilities with the current document attachment.
#[no_mangle]
pub extern "C" fn alula_semantic_tokens_status(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let registry = registry_lock();
        let provider = registry.lsp_of(id).and_then(|server| {
            let source = server.semantic_token_capabilities()?;
            let generation = registry.language_generation(id)?;
            Some(json!({
                "full": source.full, "range": source.range, "delta": source.delta,
                "generation": generation, "revision": source.revision,
            }))
        });
        to_c_ptr(json!({"ok":true,"source":provider}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_semantic_tokens_status")))
}

#[no_mangle]
pub extern "C" fn alula_semantic_tokens_start(id: u64, timeout_ms: u64) -> *mut c_char {
    begin_semantic_tokens(id, timeout_ms, None, false)
}

#[no_mangle]
pub extern "C" fn alula_semantic_tokens_view_start(
    id: u64,
    start: u64,
    end: u64,
    prefer_range: u8,
    timeout_ms: u64,
) -> *mut c_char {
    let (Ok(start), Ok(end)) = (usize::try_from(start), usize::try_from(end)) else {
        return err_json("InvalidArgument", json!("semantic view is too large"));
    };
    if start > end {
        return err_json("InvalidArgument", json!("invalid semantic range"));
    }
    begin_semantic_tokens(id, timeout_ms, Some((start, end)), prefer_range != 0)
}

fn begin_semantic_tokens(
    id: u64,
    timeout_ms: u64,
    window: Option<(usize, usize)>,
    prefer_range: bool,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let (uri, server, version, language_generation) = {
            let reg = registry_lock();
            let Some(uri) = reg.uri_of(id) else {
                return err_json("UnknownDoc", json!({ "id": id }));
            };
            let Some(server) = reg.lsp_of(id) else {
                return err_json("NoLsp", json!({ "id": id }));
            };
            let Some(version) = reg.version_of(id) else {
                return err_json("UnknownDoc", json!({ "id": id }));
            };
            (
                uri,
                server,
                version,
                reg.language_generation(id).unwrap_or_default(),
            )
        };
        let (Some(source), Some(legend)) = (
            server.semantic_token_capabilities(),
            server.semantic_token_legend(),
        ) else {
            return to_c_ptr(json!({"ok":true,"supported":false}).to_string());
        };
        let deadline = language_deadline(timeout_ms);
        let mut pending = pending_semantic_tokens_lock();
        let now = Instant::now();
        pending.retain(|_, request| request.deadline > now && request.document_id != id);
        if pending.len() >= MAX_PENDING_SEMANTIC_TOKENS {
            return lsp_backpressure(MAX_PENDING_SEMANTIC_TOKENS);
        }
        let registry = registry_lock();
        if !language_request_is_current(&registry, id, version, language_generation) {
            return to_c_ptr(json!({"ok":true,"status":"stale"}).to_string());
        }
        let (query, request) = match server.semantic_tokens_view_async(&uri, window, prefer_range) {
            Ok(Some(request)) => request,
            Ok(None) => return to_c_ptr(json!({"ok":true,"supported":false}).to_string()),
            Err(error) => return lsp_issue_error("SemanticTokensFailed", error),
        };
        request.set_deadline(deadline);
        let request_id = NEXT_SEMANTIC_TOKENS_ID.fetch_add(1, Ordering::Relaxed);
        pending.insert(
            request_id,
            PendingSemanticTokens {
                document_id: id,
                document_version: version,
                language_generation,
                server,
                legend,
                uri,
                revision: source.revision,
                query,
                request,
                deadline,
            },
        );
        to_c_ptr(
            json!({"ok":true,"supported":true,"requestId":request_id,"version":version})
                .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in semantic token start")))
}

/// Poll a request and publish data only for its current document and provider.
#[no_mangle]
pub extern "C" fn alula_semantic_tokens_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let status =
            |name| to_c_ptr(json!({"ok":true,"status":name,"requestId":request_id}).to_string());
        let (pending, response) = {
            let mut requests = pending_semantic_tokens_lock();
            let Some(mut pending) = requests.remove(&request_id) else {
                return status("cancelled");
            };
            if Instant::now() >= pending.deadline {
                let _ = pending.request.cancel();
                return status("timeout");
            }
            let outcome = match pending.request.try_recv_outcome() {
                Ok(None) => {
                    requests.insert(request_id, pending);
                    return status("pending");
                }
                other => other,
            };
            (pending, outcome)
        };
        let reg = registry_lock();
        if !language_request_is_current(
            &reg,
            pending.document_id,
            pending.document_version,
            pending.language_generation,
        ) || !pending
            .server
            .semantic_token_capabilities()
            .is_some_and(|source| source.revision == pending.revision)
        {
            return status("stale");
        }
        let version = pending.document_version;
        let failure = |code, error: String| {
            if matches!(pending.query, SemanticTokenQuery::Delta(_)) {
                pending.server.forget_semantic_tokens(&pending.uri);
                status("retryFull")
            } else {
                err_json(code, json!(error))
            }
        };
        let payload = match response {
            Ok(Some(LspRequestOutcome::Result(value))) => value,
            Ok(Some(LspRequestOutcome::ContentModified)) => return status("stale"),
            Ok(Some(LspRequestOutcome::Cancelled)) => return status("cancelled"),
            Ok(None) => return status("pending"),
            Err(error) => return failure("SemanticTokensFailed", error),
        };
        let (words, result_id) = match semantic_token_payload(&payload, &pending.query) {
            Ok(result) => result,
            Err(error) => return failure("InvalidSemanticTokens", error),
        };
        let mut decoded = match decode_semantic_token_words(&words, &pending.legend) {
            Ok(decoded) => decoded,
            Err(error) => return failure("InvalidSemanticTokens", error),
        };
        let Some(buffer) = reg.text_buffer(pending.document_id) else {
            return status("stale");
        };
        let encoding = pending.server.position_encoding();
        for token in &mut decoded {
            if normalize_semantic_token(token, buffer, encoding).is_none() {
                return failure(
                    "InvalidSemanticTokens",
                    "invalid encoded token position".into(),
                );
            }
        }
        let mut tokens = match semantic_token_ranges(&decoded, version, |line| {
            reg.line_offset_utf16(pending.document_id, line)
        }) {
            Ok(tokens) => tokens,
            Err(error) => return failure("InvalidSemanticTokens", error),
        };
        let (source, range) = match pending.query {
            SemanticTokenQuery::Range { start, end } => {
                tokens.retain(|token| {
                    token["start_utf16"]
                        .as_u64()
                        .is_some_and(|offset| offset < end as u64)
                        && token["end_utf16"]
                            .as_u64()
                            .is_some_and(|offset| offset > start as u64)
                });
                ("range", json!([start, end]))
            }
            kind => {
                pending.server.remember_semantic_tokens(
                    &pending.uri,
                    pending.revision,
                    result_id,
                    words,
                );
                let source = if matches!(kind, SemanticTokenQuery::Delta(_))
                    && payload.get("edits").is_some()
                {
                    "delta"
                } else {
                    "full"
                };
                (source, serde_json::Value::Null)
            }
        };
        to_c_ptr(
            json!({
                "ok":true,"status":"completed","requestId":request_id,
                "version":version,"tokens":tokens,"source":source,"range":range,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_semantic_tokens_poll")))
}

#[no_mangle]
pub extern "C" fn alula_semantic_tokens_clear(id: u64) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        cancel_semantic_tokens_for_doc(id);
        let registry = registry_lock();
        if let (Some(uri), Some(server)) = (registry.uri_of(id), registry.lsp_of(id)) {
            server.forget_semantic_tokens(&uri);
        }
    }));
}

/// Cancel a pending semantic-token request.
#[no_mangle]
pub extern "C" fn alula_semantic_tokens_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(mut pending) = pending_semantic_tokens_lock().remove(&request_id) {
            let _ = pending.request.cancel();
        }
        to_c_ptr(json!({ "ok": true, "requestId": request_id }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_semantic_tokens_cancel")))
}

/// 发起非阻塞补全请求。offset 为文档 UTF-16 口径。
/// 成功返回 request_id 与服务端文档版本；最多允许 32 个待处理请求。
#[no_mangle]
pub extern "C" fn alula_completion_start(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_completion(id, offset_utf16, timeout_ms, None)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_start")))
}

/// Start completion with the LSP context that initiated the request.
///
/// # Safety
/// A trigger character must be a valid NUL-terminated UTF-8 string for kind 2.
/// For kinds 1 and 3, this pointer is unused and may be null.
#[no_mangle]
pub unsafe extern "C" fn alula_completion_start_context(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
    trigger_kind: u8,
    trigger_character: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let trigger = match trigger_kind {
            1 => CompletionTrigger::Invoked,
            2 => {
                let character = match read_c_str(trigger_character) {
                    Ok(character) => character,
                    Err(error) => return error,
                };
                if character.chars().count() != 1 {
                    return err_json("InvalidArgument", json!("expected one trigger character"));
                }
                CompletionTrigger::Character(character)
            }
            3 => CompletionTrigger::Incomplete,
            _ => return err_json("InvalidArgument", json!("invalid completion trigger kind")),
        };
        start_completion(id, offset_utf16, timeout_ms, Some(trigger))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_start_context")))
}

/// Get the completion capability and trigger characters of the document's server.
#[no_mangle]
pub extern "C" fn alula_completion_triggers(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let server = registry_lock().lsp_of(id);
        let provider = server.and_then(|server| server.completion_provider());
        to_c_ptr(
            json!({
                "ok": true,
                "supported": provider.is_some(),
                "characters": provider.unwrap_or_default(),
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_triggers")))
}

fn start_completion(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
    trigger: Option<CompletionTrigger<'_>>,
) -> *mut c_char {
    let position = {
        let reg = registry_lock();
        let Some((line, character)) = reg.line_col(id, offset_utf16 as usize) else {
            return err_json("UnknownDoc", json!({ "id": id }));
        };
        let Some(uri) = reg.uri_of(id) else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let Some(server) = reg.lsp_of(id) else {
            return err_json("NoLsp", json!({ "id": id }));
        };
        let Some(version) = reg.version_of(id) else {
            return err_json("UnknownDoc", json!({ "id": id }));
        };
        (
            uri,
            server,
            line,
            character,
            version,
            reg.language_generation(id).unwrap_or_default(),
        )
    };
    let (uri, server, line, character, version, language_generation) = position;
    let deadline = language_deadline(timeout_ms);
    let mut pending = pending_completions_lock();
    let now = Instant::now();
    pending.retain(|_, request| request.deadline > now);
    if pending.len() >= MAX_PENDING_COMPLETIONS {
        return lsp_backpressure(MAX_PENDING_COMPLETIONS);
    }
    let registry = registry_lock();
    if !language_request_is_current(&registry, id, version, language_generation) {
        return to_c_ptr(json!({"ok": true, "status": "stale"}).to_string());
    }
    let request = match server.completion_with_trigger(&uri, line, character, trigger) {
        Ok(request) => request,
        Err(error) => return lsp_issue_error("CompletionFailed", error),
    };
    request.set_deadline(deadline);
    let request_id = NEXT_COMPLETION_ID.fetch_add(1, Ordering::Relaxed);
    pending.insert(
        request_id,
        PendingCompletion {
            document_id: id,
            document_version: version,
            language_generation,
            server,
            request,
            deadline,
            kind: CompletionRequestKind::Candidates,
        },
    );
    to_c_ptr(json!({ "ok": true, "requestId": request_id, "version": version }).to_string())
}

/// Send an advertised command to the same language session as the accepted item.
///
/// # Safety
/// `command_json` must point to a valid null-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_completion_command_start(
    id: u64,
    version: u64,
    language_generation: u64,
    command_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match read_c_str(command_json) {
            Ok(raw) => raw,
            Err(error) => return error,
        };
        if raw.len() > 16 * 1024 {
            return err_json("InvalidArgument", json!("completion command is too large"));
        }
        let Ok(command) = serde_json::from_str::<CompletionCommand>(raw) else {
            return err_json("InvalidArgument", json!("invalid completion command"));
        };
        start_completion_followup(
            id,
            version,
            language_generation,
            CompletionRequestKind::Command,
            "CompletionCommandFailed",
            |server, _| server.execute_completion_command(&command.command, command.arguments),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_command_start")))
}

/// Resolve details of a candidate returned by the current language session.
///
/// # Safety
/// `item_json` must point to a valid null-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_completion_resolve_start(
    id: u64,
    version: u64,
    language_generation: u64,
    item_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match read_c_str(item_json) {
            Ok(raw) => raw,
            Err(error) => return error,
        };
        if raw.len() > 16 * 1024 {
            return err_json(
                "InvalidArgument",
                json!("completion resolve item is too large"),
            );
        }
        let Ok(item) = serde_json::from_str::<serde_json::Value>(raw) else {
            return err_json("InvalidArgument", json!("invalid completion resolve item"));
        };
        let Some(label) = item.get("label").and_then(serde_json::Value::as_str) else {
            return err_json(
                "InvalidArgument",
                json!("completion resolve item needs a label"),
            );
        };
        start_completion_followup(
            id,
            version,
            language_generation,
            CompletionRequestKind::Resolve(label.to_owned()),
            "CompletionResolveFailed",
            |server, document| server.resolve_completion_item(item, document),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_resolve_start")))
}

fn start_completion_followup(
    id: u64,
    version: u64,
    language_generation: u64,
    kind: CompletionRequestKind,
    error_code: &str,
    request: impl FnOnce(&LspServer, &editor_buffer::TextBuffer) -> Result<LspPendingRequest, String>,
) -> *mut c_char {
    let mut pending = pending_completions_lock();
    let now = Instant::now();
    pending.retain(|_, request| request.deadline > now);
    if pending.len() >= MAX_PENDING_COMPLETIONS {
        return lsp_backpressure(MAX_PENDING_COMPLETIONS);
    }
    let registry = registry_lock();
    if !language_request_is_current(&registry, id, version, language_generation) {
        return to_c_ptr(json!({"ok": true, "status": "stale"}).to_string());
    }
    let Some(server) = registry.lsp_of(id) else {
        return err_json("NoLsp", json!({ "id": id }));
    };
    let Some(document) = registry.text_buffer(id) else {
        return err_json("UnknownDoc", json!({ "id": id }));
    };
    let request = match request(&server, document) {
        Ok(request) => request,
        Err(error) => return lsp_issue_error(error_code, error),
    };
    let deadline = language_deadline(8000);
    request.set_deadline(deadline);
    let request_id = NEXT_COMPLETION_ID.fetch_add(1, Ordering::Relaxed);
    pending.insert(
        request_id,
        PendingCompletion {
            document_id: id,
            document_version: version,
            language_generation,
            server,
            request,
            deadline,
            kind,
        },
    );
    to_c_ptr(json!({"ok": true, "requestId": request_id}).to_string())
}

fn resolved_completion_text(value: &serde_json::Value, maximum: usize) -> Option<&str> {
    let text = value.as_str()?;
    if text.len() <= maximum {
        return Some(text);
    }
    let mut end = maximum;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    Some(&text[..end])
}

fn resolved_completion_details(
    response: &serde_json::Value,
    expected_label: &str,
    request_id: u64,
) -> *mut c_char {
    if response["label"].as_str() != Some(expected_label) {
        return err_json(
            "CompletionResolveFailed",
            json!("completion resolve label changed"),
        );
    }
    let doc = &response["documentation"];
    let markdown = doc["kind"].as_str() == Some("markdown");
    let doc_text = resolved_completion_text(doc, 32 * 1024)
        .or_else(|| resolved_completion_text(&doc["value"], 32 * 1024));
    to_c_ptr(
        json!({
            "ok": true,
            "status": "completed",
            "requestId": request_id,
            "detail": resolved_completion_text(&response["detail"], 8 * 1024),
            "documentation": doc_text,
            "markdown": markdown,
        })
        .to_string(),
    )
}

/// 立即查询请求；状态为 pending/completed/stale/timeout/cancelled。
#[no_mangle]
pub extern "C" fn alula_completion_poll(request_id: u64) -> *mut c_char {
    enum PollResult {
        Pending,
        Timeout(PendingCompletion),
        Complete(PendingCompletion, serde_json::Value),
        Failed(PendingCompletion, String),
    }

    catch_unwind(AssertUnwindSafe(|| {
        let result = {
            let mut requests = pending_completions_lock();
            let Some(mut pending) = requests.remove(&request_id) else {
                return to_c_ptr(
                    json!({ "ok": true, "status": "cancelled", "requestId": request_id })
                        .to_string(),
                );
            };
            if Instant::now() >= pending.deadline {
                PollResult::Timeout(pending)
            } else {
                match pending.request.try_recv() {
                    Ok(Some(response)) => PollResult::Complete(pending, response),
                    Ok(None) => {
                        requests.insert(request_id, pending);
                        PollResult::Pending
                    }
                    Err(error) => PollResult::Failed(pending, error),
                }
            }
        };

        match result {
            PollResult::Pending => to_c_ptr(
                json!({ "ok": true, "status": "pending", "requestId": request_id }).to_string(),
            ),
            PollResult::Timeout(mut pending) => {
                let _ = pending.request.cancel();
                to_c_ptr(
                    json!({ "ok": true, "status": "timeout", "requestId": request_id }).to_string(),
                )
            }
            PollResult::Complete(pending, response) => {
                let status_stale = || {
                    to_c_ptr(
                        json!({ "ok": true, "status": "stale", "requestId": request_id })
                            .to_string(),
                    )
                };
                let snapshot = {
                    let registry = registry_lock();
                    if !language_request_is_current(
                        &registry,
                        pending.document_id,
                        pending.document_version,
                        pending.language_generation,
                    ) {
                        return status_stale();
                    }
                    match &pending.kind {
                        CompletionRequestKind::Command => {
                            return to_c_ptr(
                                json!({
                                    "ok": true,
                                    "status": "completed",
                                    "requestId": request_id,
                                })
                                .to_string(),
                            );
                        }
                        CompletionRequestKind::Resolve(label) => {
                            return resolved_completion_details(&response, label, request_id);
                        }
                        CompletionRequestKind::Candidates => {}
                    }
                    registry.text_buffer(pending.document_id).cloned()
                };
                let Some(snapshot) = snapshot else {
                    return status_stale();
                };
                let completion =
                    completion_candidates(&response, &snapshot, pending.server.position_encoding());
                if !language_request_is_current(
                    &registry_lock(),
                    pending.document_id,
                    pending.document_version,
                    pending.language_generation,
                ) {
                    return status_stale();
                }
                to_c_ptr(
                    json!({
                        "ok": true,
                        "status": "completed",
                        "requestId": request_id,
                        "version": pending.document_version,
                        "languageGeneration": pending.language_generation,
                        "items": extract_completion_labels(&response),
                        "candidates": completion.candidates,
                        "isIncomplete": completion.is_incomplete,
                        "canResolve": pending.server.can_resolve_completion(),
                    })
                    .to_string(),
                )
            }
            PollResult::Failed(mut pending, error) => {
                let _ = pending.request.cancel();
                err_json("CompletionFailed", json!(error))
            }
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_poll")))
}

/// 显式取消请求；重复取消是安全的。
#[no_mangle]
pub extern "C" fn alula_completion_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(mut pending) = pending_completions_lock().remove(&request_id) {
            let _ = pending.request.cancel();
        }
        to_c_ptr(json!({ "ok": true, "status": "cancelled", "requestId": request_id }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion_cancel")))
}

fn start_location_query(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
    kind: LocationRequest<'_>,
) -> *mut c_char {
    let query = match kind {
        LocationRequest::Rename(None) => LocationQuery::RenamePrepare,
        LocationRequest::Rename(Some(_)) => LocationQuery::RenameApply,
        LocationRequest::References { .. } | LocationRequest::FileReferences => {
            LocationQuery::References
        }
        LocationRequest::Hierarchy(_) => LocationQuery::Hierarchy,
        LocationRequest::SignatureHelp(_) => LocationQuery::SignatureHelp,
        LocationRequest::DocumentHighlights => LocationQuery::DocumentHighlights,
        LocationRequest::Hover => LocationQuery::Hover,
        LocationRequest::Definition | LocationRequest::Symbol(_) => LocationQuery::Definition,
    };
    let supports_unavailable = !matches!(kind, LocationRequest::Definition);
    let (uri, server, line, character, version, language_generation) = {
        let reg = registry_lock();
        let Ok(offset_utf16) = usize::try_from(offset_utf16) else {
            return err_json("InvalidArgument", json!("offset is not representable"));
        };
        let Some(version) = reg.version_of(id) else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let uri = reg.uri_of(id);
        let server = reg.lsp_of(id);
        if supports_unavailable && (uri.is_none() || server.is_none()) {
            return to_c_ptr(json!({ "ok": true, "supported": false }).to_string());
        }
        let Some(uri) = uri else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let Some(server) = server else {
            return err_json("NoLsp", json!({ "id": id }));
        };
        let Some((line, character)) = reg.line_col(id, offset_utf16) else {
            return err_json(
                "InvalidUtf16Offset",
                json!({ "id": id, "offsetUtf16": offset_utf16 }),
            );
        };
        (
            uri,
            server,
            line,
            character,
            version,
            reg.language_generation(id).unwrap_or_default(),
        )
    };

    if matches!(kind, LocationRequest::Rename(None)) && server.rename_provider() == Some(false) {
        return to_c_ptr(
            json!({"ok": true, "supported": true, "status": "completed",
            "version": version, "prepare": {"identifier": true}})
            .to_string(),
        );
    }

    // Definitions already supersede a workspace symbol request on this doc.
    if query == LocationQuery::Definition {
        cancel_workspace_symbols(|request| request.document_id == id);
    }
    let request_id = match queue_location_request(
        query,
        (id, version, language_generation),
        timeout_ms,
        None,
        &server,
        || match kind {
            LocationRequest::Definition => server.definition_async(&uri, line, character).map(Some),
            LocationRequest::Symbol(kind) => {
                server.symbol_location_async(kind, &uri, line, character)
            }
            LocationRequest::References {
                include_declaration,
            } => server.references_async(&uri, line, character, include_declaration),
            LocationRequest::FileReferences => server.markdown_file_references_async(&uri),
            LocationRequest::Hierarchy(kind) => {
                server.prepare_hierarchy_async(kind, &uri, line, character)
            }
            LocationRequest::SignatureHelp(context) => {
                server.signature_help_async(&uri, line, character, context)
            }
            LocationRequest::DocumentHighlights => {
                server.document_highlights_async(&uri, line, character)
            }
            LocationRequest::Hover => server.hover_async(&uri, line, character),
            LocationRequest::Rename(name) => server.rename_async(&uri, line, character, name),
        },
    ) {
        Ok(id) => id,
        Err(reply) => return reply,
    };
    let mut response = json!({ "ok": true, "requestId": request_id, "version": version });
    if supports_unavailable {
        response["supported"] = json!(true);
    }
    to_c_ptr(response.to_string())
}

fn location_request_is_current(pending: &PendingDefinition) -> bool {
    language_request_is_current(
        &registry_lock(),
        pending.document_id,
        pending.document_version,
        pending.language_generation,
    )
}

fn queue_location_request(
    query: LocationQuery,
    scope: (u64, u64, u64),
    timeout_ms: u64,
    options: Option<LocationOptions>,
    server: &Arc<LspServer>,
    issue: impl FnOnce() -> Result<Option<LspPendingRequest>, String>,
) -> Result<u64, *mut c_char> {
    let (id, version, language_generation) = scope;
    let deadline = language_deadline(timeout_ms);
    let mut requests = query.pending();
    let now = Instant::now();
    requests.retain(|_, request| {
        let shares_document = matches!(
            query,
            LocationQuery::Hierarchy
                | LocationQuery::CodeLensList
                | LocationQuery::CodeLensResolve
                | LocationQuery::InlayHintList
                | LocationQuery::InlayHintResolve
                | LocationQuery::DocumentColorList
                | LocationQuery::ColorPresentation
        );
        let superseded = request.document_id == id && !shares_document;
        request.deadline > now && !superseded
    });
    if requests.len() >= MAX_PENDING_DEFINITIONS {
        return Err(lsp_backpressure(MAX_PENDING_DEFINITIONS));
    }
    let registry = registry_lock();
    if !language_request_is_current(&registry, id, version, language_generation) {
        return Err(to_c_ptr(
            json!({"ok": true, "supported": true, "status": "stale"}).to_string(),
        ));
    }
    let request = match issue() {
        Ok(Some(request)) => request,
        Ok(None) => {
            return Err(to_c_ptr(
                json!({"ok": true, "supported": false}).to_string(),
            ))
        }
        Err(error) => return Err(lsp_issue_error(query.error_code(), error)),
    };
    request.set_deadline(deadline);
    let request_id = NEXT_DEFINITION_ID.fetch_add(1, Ordering::Relaxed);
    requests.insert(
        request_id,
        PendingDefinition {
            document_id: id,
            document_version: version,
            language_generation,
            server: Arc::clone(server),
            request,
            deadline,
            options,
            resolving_workspace_symbol: false,
        },
    );
    Ok(request_id)
}

fn poll_location_query(request_id: u64, query: LocationQuery) -> *mut c_char {
    enum PollResult {
        Pending,
        Timeout(PendingDefinition),
        Stale(PendingDefinition),
        Complete(PendingDefinition, serde_json::Value),
        Failed(PendingDefinition, String),
    }

    let status = |status| {
        to_c_ptr(json!({ "ok": true, "status": status, "requestId": request_id }).to_string())
    };
    let result = {
        let mut requests = query.pending();
        let Some(mut pending) = requests.remove(&request_id) else {
            return status("cancelled");
        };
        if Instant::now() >= pending.deadline {
            PollResult::Timeout(pending)
        } else if !location_request_is_current(&pending) {
            PollResult::Stale(pending)
        } else {
            match pending.request.try_recv_outcome() {
                Ok(Some(LspRequestOutcome::Result(response))) => {
                    PollResult::Complete(pending, response)
                }
                Ok(Some(LspRequestOutcome::ContentModified)) => PollResult::Stale(pending),
                Ok(Some(LspRequestOutcome::Cancelled)) => return status("cancelled"),
                Ok(None) => {
                    requests.insert(request_id, pending);
                    PollResult::Pending
                }
                Err(error) => PollResult::Failed(pending, error),
            }
        }
    };

    match result {
        PollResult::Pending => status("pending"),
        PollResult::Timeout(mut pending) => {
            let _ = pending.request.cancel();
            status("timeout")
        }
        PollResult::Stale(mut pending) => {
            let _ = pending.request.cancel();
            status("stale")
        }
        PollResult::Complete(pending, response) => {
            if !location_request_is_current(&pending) {
                return status("stale");
            }
            let mut reply = json!({
                "ok": true,
                "status": "completed",
                "requestId": request_id,
                "version": pending.document_version,
            });
            match query {
                LocationQuery::Definition => {
                    let mut targets = match extract_definition_targets(&response) {
                        Ok(targets) => targets,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                    pending.server.definition_targets_utf16(&mut targets);
                    reply["definition"] = json!(targets.first().map(|target| {
                        json!({ "uri": target.uri, "line": target.line, "character": target.character })
                    }));
                    reply["definitions"] = json!(targets);
                }
                LocationQuery::References => {
                    let mut targets = match extract_reference_targets(&response) {
                        Ok(targets) => targets,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                    let received = response.as_array().map_or(0, Vec::len);
                    pending.server.reference_targets_utf16(&mut targets);
                    reply["unavailableCount"] = json!(received - targets.len());
                    reply["references"] = json!(targets);
                }
                LocationQuery::CodeLensList | LocationQuery::CodeLensResolve => {
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    let (key, result) = if query == LocationQuery::CodeLensList {
                        ("lenses", pending.server.code_lenses_utf16(&uri, response))
                    } else {
                        (
                            "lens",
                            pending.server.resolved_code_lens_utf16(&uri, response),
                        )
                    };
                    match result {
                        Ok(value) => reply[key] = value,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    }
                }
                LocationQuery::CodeLensExecute => {}
                LocationQuery::InlayHintList | LocationQuery::InlayHintResolve => {
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    let (key, result) = if query == LocationQuery::InlayHintList {
                        ("hints", pending.server.inlay_hints_utf16(&uri, response))
                    } else {
                        (
                            "hint",
                            pending.server.resolved_inlay_hint_utf16(&uri, response),
                        )
                    };
                    match result {
                        Ok(value) => reply[key] = value,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    }
                }
                LocationQuery::InlayHintExecute => {}
                LocationQuery::DocumentColorList | LocationQuery::ColorPresentation => {
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    let (key, result) = if query == LocationQuery::DocumentColorList {
                        (
                            "colors",
                            pending.server.document_colors_utf16(&uri, response),
                        )
                    } else {
                        (
                            "presentations",
                            pending.server.color_presentations_utf16(&uri, response),
                        )
                    };
                    match result {
                        Ok(value) => reply[key] = value,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    }
                }
                LocationQuery::Formatting => {
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    reply["edits"] = match pending.server.formatting_edits_utf16(uri, response) {
                        Ok(edits) => edits,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                    reply["languageGeneration"] = json!(pending.language_generation);
                }
                LocationQuery::CodeActionList => {
                    reply["actions"] = match pending.server.code_action_list(response) {
                        Ok(actions) => actions,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                    reply["languageGeneration"] = json!(pending.language_generation);
                }
                LocationQuery::CodeActionPrepare => {
                    reply["action"] = match pending.server.code_action_result(response) {
                        Ok(action) => action,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                }
                LocationQuery::CodeActionExecute => {}
                LocationQuery::RenamePrepare => {
                    if response.is_null() {
                        reply["prepare"] = serde_json::Value::Null;
                    } else if response["defaultBehavior"].as_bool() == Some(true) {
                        reply["prepare"] = json!({"identifier": true});
                    } else {
                        let range = response.get("range").unwrap_or(&response);
                        let registry = registry_lock();
                        if !language_request_is_current(
                            &registry,
                            pending.document_id,
                            pending.document_version,
                            pending.language_generation,
                        ) {
                            return status("stale");
                        }
                        let Some(buffer) = registry.text_buffer(pending.document_id) else {
                            return status("stale");
                        };
                        let encoding = pending.server.position_encoding();
                        let offset = |endpoint: &str| {
                            let point = range.get(endpoint)?;
                            strict_encoded_offset(
                                buffer,
                                point["line"].as_u64()?,
                                point["character"].as_u64()?,
                                encoding,
                            )
                        };
                        let (Some(start), Some(end)) = (offset("start"), offset("end")) else {
                            return err_json(
                                query.error_code(),
                                json!("invalid prepareRename range"),
                            );
                        };
                        if end <= start {
                            return err_json(
                                query.error_code(),
                                json!("empty prepareRename range"),
                            );
                        }
                        reply["prepare"] = json!({"start": start, "end": end,
                            "placeholder": response["placeholder"].as_str().filter(|s| s.len() <= 4096)});
                    }
                }
                LocationQuery::RenameApply => {
                    reply["edit"] = match pending.server.rename_edit_utf16(response) {
                        Ok(edit) => edit,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                }
                LocationQuery::DocumentSymbols => {
                    let reg = registry_lock();
                    if !language_request_is_current(
                        &reg,
                        pending.document_id,
                        pending.document_version,
                        pending.language_generation,
                    ) {
                        return status("stale");
                    }
                    let Some(uri) = reg.uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    let Some(buffer) = reg.text_buffer(pending.document_id) else {
                        return status("stale");
                    };
                    let encoding = pending.server.position_encoding();
                    let symbols = extract_document_symbols(&response, &uri, |line, character| {
                        strict_encoded_offset(buffer, line, character, encoding)
                    });
                    reply["symbols"] = match symbols {
                        Ok(symbols) => json!(symbols),
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                }
                LocationQuery::SignatureHelp => {
                    reply["signatureHelp"] = json!(editor_lsp::extract_signature_help(&response));
                }
                LocationQuery::SelectionRanges => {
                    let Some(LocationOptions::SelectionOffsets(offsets)) = &pending.options else {
                        return err_json(query.error_code(), json!("missing selection offsets"));
                    };
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    reply["chains"] = match pending
                        .server
                        .selection_ranges_utf16(&uri, &response, offsets)
                    {
                        Ok(chains) => chains,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                }
                LocationQuery::FoldingRanges => {
                    let Some(LocationOptions::FoldingLimit(limit)) = pending.options else {
                        return err_json(query.error_code(), json!("missing folding limit"));
                    };
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    reply["ranges"] =
                        match pending.server.folding_ranges_utf16(&uri, &response, limit) {
                            Ok(ranges) => ranges,
                            Err(error) => return err_json(query.error_code(), json!(error)),
                        };
                }
                LocationQuery::DocumentHighlights => {
                    let Some(uri) = registry_lock().uri_of(pending.document_id) else {
                        return status("stale");
                    };
                    reply["highlights"] =
                        match pending.server.document_highlights_utf16(&uri, &response) {
                            Ok(highlights) => highlights,
                            Err(error) => return err_json(query.error_code(), json!(error)),
                        };
                }
                LocationQuery::Hover => {
                    let registry = registry_lock();
                    if !language_request_is_current(
                        &registry,
                        pending.document_id,
                        pending.document_version,
                        pending.language_generation,
                    ) {
                        return status("stale");
                    }
                    let Some(buffer) = registry.text_buffer(pending.document_id) else {
                        return status("stale");
                    };
                    let encoding = pending.server.position_encoding();
                    reply["hover"] =
                        json!(editor_lsp::extract_hover(&response, |line, character| {
                            strict_encoded_offset(buffer, line, character, encoding)
                        },));
                }
                LocationQuery::Hierarchy => {
                    let (direction, parent_uri) = match &pending.options {
                        Some(LocationOptions::Hierarchy(direction, uri)) => {
                            (Some(*direction), uri.as_deref())
                        }
                        _ => (None, None),
                    };
                    let mut entries = match extract_hierarchy_entries(response, direction) {
                        Ok(entries) => entries,
                        Err(error) => return err_json(query.error_code(), json!(error)),
                    };
                    pending
                        .server
                        .hierarchy_entries_utf16(&mut entries, direction, parent_uri);
                    reply["entries"] = json!(entries);
                }
            }
            if !location_request_is_current(&pending) {
                return status("stale");
            }
            to_c_ptr(reply.to_string())
        }
        PollResult::Failed(mut pending, error) => {
            let _ = pending.request.cancel();
            err_json(query.error_code(), json!(error))
        }
    }
}

#[no_mangle]
pub extern "C" fn alula_rename_has_provider(id: u64) -> u8 {
    catch_unwind(AssertUnwindSafe(|| {
        u8::from(
            registry_lock()
                .lsp_of(id)
                .is_some_and(|server| server.rename_provider().is_some()),
        )
    }))
    .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn alula_rename_prepare_start(id: u64, offset: u64, timeout: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_location_query(id, offset, timeout, LocationRequest::Rename(None))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_rename_prepare_start")))
}

/// # Safety
/// `name` must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_rename_apply_start(
    id: u64,
    offset: u64,
    name: *const c_char,
    timeout: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let name = match unsafe { read_c_str(name) } {
            Ok(value)
                if !value.is_empty() && value.len() <= 4096 && !value.contains(['\r', '\n']) =>
            {
                value
            }
            Ok(_) => return err_json("InvalidArgument", json!("invalid symbol name")),
            Err(error) => return error,
        };
        start_location_query(id, offset, timeout, LocationRequest::Rename(Some(name)))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_rename_apply_start")))
}

/// Start a versioned link edit request on the Markdown workspace lease.
///
/// # Safety
/// The request must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_markdown_move_start(
    id: u64,
    request: *const c_char,
    timeout: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match read_c_str(request) {
            Ok(value) if value.len() <= 64 * 1024 => value,
            Ok(_) => return err_json("InvalidArgument", json!("Markdown moves are too large")),
            Err(error) => return error,
        };
        let Ok(input @ Value::Object(_)) = serde_json::from_str::<Value>(input) else {
            return err_json("InvalidArgument", json!("Invalid Markdown moves"));
        };
        let (server, version, generation) = {
            let registry = registry_lock();
            let (Some(server), Some(version), Some(generation)) = (
                registry.lsp_of(id),
                registry.version_of(id),
                registry.language_generation(id),
            ) else {
                return to_c_ptr(json!({"ok": true, "supported": false}).to_string());
            };
            (server, version, generation)
        };
        match queue_location_request(
            LocationQuery::RenameApply,
            (id, version, generation),
            timeout.min(60_000),
            None,
            &server,
            || server.markdown_file_move_async(input),
        ) {
            Ok(request_id) => to_c_ptr(json!({"ok": true, "requestId": request_id}).to_string()),
            Err(reply) => reply,
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_markdown_move_start")))
}

#[no_mangle]
pub extern "C" fn alula_rename_poll(id: u64, prepare: u8) -> *mut c_char {
    let query = if prepare == 0 {
        LocationQuery::RenameApply
    } else {
        LocationQuery::RenamePrepare
    };
    catch_unwind(AssertUnwindSafe(|| poll_location_query(id, query)))
        .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_rename_poll")))
}

#[no_mangle]
pub extern "C" fn alula_rename_cancel(id: u64, prepare: u8) -> *mut c_char {
    let query = if prepare == 0 {
        LocationQuery::RenameApply
    } else {
        LocationQuery::RenamePrepare
    };
    catch_unwind(AssertUnwindSafe(|| cancel_location_query(id, query)))
        .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_rename_cancel")))
}

fn cancel_location_query(request_id: u64, query: LocationQuery) -> *mut c_char {
    let pending = query.pending().remove(&request_id);
    if let Some(mut pending) = pending {
        let _ = pending.request.cancel();
    }
    to_c_ptr(json!({ "ok": true, "requestId": request_id }).to_string())
}

/// Start a versioned query for the attached document-symbol provider.
#[no_mangle]
pub extern "C" fn alula_document_symbols_start(id: u64, timeout_ms: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_document_query(id, timeout_ms, DocumentQuery::Symbols)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_symbols_start")))
}

#[no_mangle]
pub extern "C" fn alula_folding_ranges_start(id: u64, limit: u64, timeout_ms: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if !(1..=editor_lsp::MAX_FOLDING_RANGES as u64).contains(&limit) {
            return err_json("InvalidArgument", json!("invalid folding limit"));
        }
        start_document_query(id, timeout_ms, DocumentQuery::Folds(limit as usize))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_folding_ranges_start")))
}

#[no_mangle]
pub extern "C" fn alula_folding_ranges_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::FoldingRanges)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_folding_ranges_poll")))
}

#[no_mangle]
pub extern "C" fn alula_folding_ranges_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::FoldingRanges)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_folding_ranges_cancel")))
}

/// Start one selectionRange request for a bounded list of UTF-16 offsets.
///
/// # Safety
/// The offsets pointer must be a valid NUL-terminated UTF-8 JSON string.
#[no_mangle]
pub unsafe extern "C" fn alula_selection_ranges_start(
    id: u64,
    offsets_json: *const c_char,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let raw = match unsafe { read_c_str(offsets_json) } {
            Ok(text) if text.len() <= editor_lsp::MAX_SELECTION_POSITIONS * 24 => text,
            Ok(_) => return err_json("InvalidArgument", json!("selection request is too large")),
            Err(error) => return error,
        };
        let Ok(offsets) = serde_json::from_str::<Vec<usize>>(raw) else {
            return err_json("InvalidArgument", json!("invalid selection offsets"));
        };
        if offsets.is_empty() || offsets.len() > editor_lsp::MAX_SELECTION_POSITIONS {
            return err_json("InvalidArgument", json!("invalid selection count"));
        }
        start_document_query(id, timeout_ms, DocumentQuery::Selections(&offsets))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_selection_ranges_start")))
}

#[no_mangle]
pub extern "C" fn alula_selection_ranges_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::SelectionRanges)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_selection_ranges_poll")))
}

#[no_mangle]
pub extern "C" fn alula_selection_ranges_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::SelectionRanges)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_selection_ranges_cancel")))
}

enum DocumentQuery<'a> {
    Symbols,
    Folds(usize),
    Selections(&'a [usize]),
}

fn start_document_query(id: u64, timeout_ms: u64, request: DocumentQuery<'_>) -> *mut c_char {
    let (uri, server, version, language_generation) = {
        let reg = registry_lock();
        let (Some(uri), Some(server), Some(version)) =
            (reg.uri_of(id), reg.lsp_of(id), reg.version_of(id))
        else {
            return to_c_ptr(json!({"ok": true, "supported": false}).to_string());
        };
        (
            uri,
            server,
            version,
            reg.language_generation(id).unwrap_or_default(),
        )
    };
    let (query, options) = match request {
        DocumentQuery::Symbols => (LocationQuery::DocumentSymbols, None),
        DocumentQuery::Folds(limit) => (
            LocationQuery::FoldingRanges,
            Some(LocationOptions::FoldingLimit(limit)),
        ),
        DocumentQuery::Selections(offsets) => (
            LocationQuery::SelectionRanges,
            Some(LocationOptions::SelectionOffsets(offsets.to_vec())),
        ),
    };
    match queue_location_request(
        query,
        (id, version, language_generation),
        timeout_ms,
        options,
        &server,
        || match request {
            DocumentQuery::Folds(_) => server.folding_ranges_async(&uri),
            DocumentQuery::Selections(offsets) => server.selection_ranges_async(&uri, offsets),
            DocumentQuery::Symbols => server.document_symbols_async(&uri),
        },
    ) {
        Ok(request_id) => to_c_ptr(
            json!({
                "ok": true, "supported": true, "requestId": request_id, "version": version
            })
            .to_string(),
        ),
        Err(reply) => reply,
    }
}

#[no_mangle]
pub extern "C" fn alula_document_symbols_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::DocumentSymbols)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_symbols_poll")))
}

#[no_mangle]
pub extern "C" fn alula_document_symbols_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::DocumentSymbols)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_symbols_cancel")))
}

/// Start a bounded, cancellable LSP definition request. `offset_utf16` is an
/// absolute document offset in UTF-16 code units.
#[no_mangle]
pub extern "C" fn alula_definition_start(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_location_query(id, offset_utf16, timeout_ms, LocationRequest::Definition)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_definition_start")))
}

/// Start a declaration (1), implementation (2), or type-definition (3) query.
/// Results and lifecycle use alula_definition_poll / alula_definition_cancel.
#[no_mangle]
pub extern "C" fn alula_symbol_location_start(
    id: u64,
    offset_utf16: u64,
    kind: u8,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let kind = match kind {
            1 => SymbolLocationKind::Declaration,
            2 => SymbolLocationKind::Implementation,
            3 => SymbolLocationKind::TypeDefinition,
            _ => return err_json("InvalidArgument", json!({"kind": kind})),
        };
        start_location_query(
            id,
            offset_utf16,
            timeout_ms.min(60_000),
            LocationRequest::Symbol(kind),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_symbol_location_start")))
}

/// Poll a definition request while its source document version remains current.
#[no_mangle]
pub extern "C" fn alula_definition_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::Definition)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_definition_poll")))
}

/// Cancel a pending definition request. Repeated cancellation is safe.
#[no_mangle]
pub extern "C" fn alula_definition_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::Definition)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_definition_cancel")))
}

/// Return the active signature-help capability and its trigger characters.
#[no_mangle]
pub extern "C" fn alula_signature_help_provider(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let server = registry_lock().lsp_of(id);
        let provider = server.and_then(|server| server.signature_provider());
        let supported = provider.is_some();
        let (triggers, retriggers) = provider.unwrap_or_default();
        to_c_ptr(
            json!({
                "ok": true, "supported": supported, "triggers": triggers, "retriggers": retriggers,
            })
            .to_string(),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_signature_help_provider")))
}

/// Start a cancellable signature-help request at a UTF-16 document offset.
///
/// # Safety
/// `context_json` must point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_signature_help_start(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
    context_json: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if context_json.is_null() {
            return err_json("InvalidArgument", json!("signature context required"));
        }
        let bytes = unsafe { CStr::from_ptr(context_json) }.to_bytes();
        let context = (bytes.len() <= 512 * 1024)
            .then(|| serde_json::from_slice::<serde_json::Value>(bytes).ok())
            .flatten()
            .and_then(|value| editor_lsp::signature_help_context(&value));
        let Some(context) = context else {
            return err_json("InvalidArgument", json!("invalid signature context"));
        };
        start_location_query(
            id,
            offset_utf16,
            timeout_ms,
            LocationRequest::SignatureHelp(&context),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_signature_help_start")))
}

#[no_mangle]
pub extern "C" fn alula_signature_help_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::SignatureHelp)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_signature_help_poll")))
}

#[no_mangle]
pub extern "C" fn alula_signature_help_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::SignatureHelp)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_signature_help_cancel")))
}

/// Start a bounded semantic occurrence query for the current document version.
#[no_mangle]
pub extern "C" fn alula_document_highlights_start(
    id: u64,
    offset_utf16: u64,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_location_query(
            id,
            offset_utf16,
            timeout_ms,
            LocationRequest::DocumentHighlights,
        )
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_document_highlights_start"),
        )
    })
}

#[no_mangle]
pub extern "C" fn alula_document_highlights_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::DocumentHighlights)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_document_highlights_poll")))
}

#[no_mangle]
pub extern "C" fn alula_document_highlights_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::DocumentHighlights)
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_document_highlights_cancel"),
        )
    })
}

/// Start a bounded Hover request at a UTF-16 position if the server supports it.
#[no_mangle]
pub extern "C" fn alula_hover_start(id: u64, offset_utf16: u64, timeout_ms: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_location_query(id, offset_utf16, timeout_ms, LocationRequest::Hover)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hover_start")))
}

#[no_mangle]
pub extern "C" fn alula_hover_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::Hover)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hover_poll")))
}

#[no_mangle]
pub extern "C" fn alula_hover_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::Hover)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hover_cancel")))
}

/// Start a versioned reference query. `include_declaration` is 0 or 1.
#[no_mangle]
pub extern "C" fn alula_references_start(
    id: u64,
    offset_utf16: u64,
    include_declaration: u8,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if include_declaration > 1 {
            return err_json(
                "InvalidArgument",
                json!("includeDeclaration must be 0 or 1"),
            );
        }
        start_location_query(
            id,
            offset_utf16,
            timeout_ms.min(60_000),
            LocationRequest::References {
                include_declaration: include_declaration != 0,
            },
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_references_start")))
}

/// Start the Markdown file reference query using the normal reference queue.
#[no_mangle]
pub extern "C" fn alula_markdown_file_references_start(id: u64, timeout_ms: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        start_location_query(
            id,
            0,
            timeout_ms.min(60_000),
            LocationRequest::FileReferences,
        )
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_markdown_file_references_start"),
        )
    })
}

#[no_mangle]
pub extern "C" fn alula_references_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::References)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_references_poll")))
}

#[no_mangle]
pub extern "C" fn alula_references_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::References)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_references_cancel")))
}

fn hierarchy_kind(kind: u8) -> Option<HierarchyKind> {
    match kind {
        1 => Some(HierarchyKind::Call),
        2 => Some(HierarchyKind::Type),
        _ => None,
    }
}

/// Inspect the attached provider's advertised call (1) or type (2) capability.
#[no_mangle]
pub extern "C" fn alula_hierarchy_has_provider(id: u64, kind: u8) -> u8 {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(kind) = hierarchy_kind(kind) else {
            return 0;
        };
        let server = {
            let reg = registry_lock();
            if reg.uri_of(id).is_none() {
                return 0;
            }
            reg.lsp_of(id)
        };
        u8::from(server.is_some_and(|server| server.supports_hierarchy(kind).unwrap_or(false)))
    }))
    .unwrap_or(0)
}

/// Prepare a call (1) or type (2) hierarchy using a UTF-16 document offset.
#[no_mangle]
pub extern "C" fn alula_hierarchy_prepare_start(
    id: u64,
    offset_utf16: u64,
    kind: u8,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(kind) = hierarchy_kind(kind) else {
            return err_json("InvalidArgument", json!("unknown hierarchy kind"));
        };
        start_location_query(
            id,
            offset_utf16,
            timeout_ms.min(60_000),
            LocationRequest::Hierarchy(kind),
        )
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hierarchy_prepare_start")))
}

/// Expand a versioned hierarchy item using incoming (1), outgoing (2),
/// supertypes (3), or subtypes (4).
///
/// # Safety
/// item_json must point to a valid, NUL-terminated UTF-8 string for this call.
#[no_mangle]
pub unsafe extern "C" fn alula_hierarchy_expand_start(
    id: u64,
    expected_version: u64,
    direction: u8,
    item_json: *const c_char,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let direction = match direction {
            1 => HierarchyDirection::Incoming,
            2 => HierarchyDirection::Outgoing,
            3 => HierarchyDirection::Supertypes,
            4 => HierarchyDirection::Subtypes,
            _ => return err_json("InvalidArgument", json!("unknown hierarchy direction")),
        };
        let (server, language_generation) = {
            let reg = registry_lock();
            let Some(version) = reg.version_of(id) else {
                return err_json("UnknownDoc", json!({"id": id}));
            };
            if version != expected_version {
                return to_c_ptr(json!({"ok": true, "supported": true, "status": "stale"}).to_string());
            }
            let Some(server) = reg.lsp_of(id) else {
                return to_c_ptr(json!({"ok": true, "supported": false}).to_string());
            };
            (server, reg.language_generation(id).unwrap_or_default())
        };
        let item_text = match unsafe { read_c_str(item_json) } {
            Ok(item) => item,
            Err(error) => return error,
        };
        if item_text.len() > MAX_HIERARCHY_ITEM_JSON_BYTES {
            return err_json("InvalidArgument", json!({"maxItemBytes": MAX_HIERARCHY_ITEM_JSON_BYTES}));
        }
        let item: serde_json::Value = match serde_json::from_str(item_text) {
            Ok(item) => item,
            Err(error) => return err_json("ParseError", json!(error.to_string())),
        };
        let parent_uri = item.get("uri").and_then(|uri| uri.as_str()).map(str::to_owned);
        let query = LocationQuery::Hierarchy;
        let request_id = match queue_location_request(
            query, (id, expected_version, language_generation), timeout_ms,
            Some(LocationOptions::Hierarchy(direction, parent_uri)), &server,
            || server.hierarchy_children_async(direction, item),
        ) {
            Ok(id) => id,
            Err(reply) => return reply,
        };
        to_c_ptr(json!({"ok": true, "supported": true, "requestId": request_id, "version": expected_version}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hierarchy_expand_start")))
}

#[no_mangle]
pub extern "C" fn alula_hierarchy_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        poll_location_query(request_id, LocationQuery::Hierarchy)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hierarchy_poll")))
}

#[no_mangle]
pub extern "C" fn alula_hierarchy_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        cancel_location_query(request_id, LocationQuery::Hierarchy)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_hierarchy_cancel")))
}

/// Start a workspace-scoped symbol query using the server attached to `id`.
/// Query bytes and in-flight requests are bounded; unsupported servers are explicit.
///
/// # Safety
/// `query_ptr` must point to a valid, NUL-terminated UTF-8 string for this call.
#[no_mangle]
pub unsafe extern "C" fn alula_workspace_symbols_start(
    id: u64,
    query_ptr: *const c_char,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let query = match unsafe { read_c_str(query_ptr) } {
            Ok(query) => query,
            Err(error) => return error,
        };
        if query.len() > 1024 {
            return err_json("InvalidArgument", json!({"maxQueryBytes": 1024}));
        }
        start_workspace_symbols(id, timeout_ms, WorkspaceSymbolRequest::Search(query))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_workspace_symbols_start")))
}

enum WorkspaceSymbolRequest<'a> {
    Search(&'a str),
    Resolve {
        generation: u64,
        item: serde_json::Value,
    },
}

/// Resolve a URI-only candidate using the same provider generation that listed it.
///
/// # Safety
/// `item_ptr` must point to a valid, NUL-terminated UTF-8 string for this call.
#[no_mangle]
pub unsafe extern "C" fn alula_workspace_symbol_resolve_start(
    id: u64,
    generation: u64,
    item_ptr: *const c_char,
    timeout_ms: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let source = match unsafe { read_c_str(item_ptr) } {
            Ok(source) => source,
            Err(error) => return error,
        };
        let limit = editor_lsp::MAX_WORKSPACE_SYMBOL_ITEM_BYTES;
        if source.len() > limit {
            return err_json("InvalidArgument", json!({"maxItemBytes": limit}));
        }
        let Ok(item) = serde_json::from_str::<serde_json::Value>(source) else {
            return err_json("InvalidArgument", json!("invalid workspace symbol"));
        };
        if item
            .pointer("/location/uri")
            .and_then(serde_json::Value::as_str)
            .is_none()
            || item.pointer("/location/range").is_some()
        {
            return err_json(
                "InvalidArgument",
                json!("expected a workspace symbol without a range"),
            );
        }
        start_workspace_symbols(
            id,
            timeout_ms,
            WorkspaceSymbolRequest::Resolve { generation, item },
        )
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_workspace_symbol_resolve_start"),
        )
    })
}

fn start_workspace_symbols(
    id: u64,
    timeout_ms: u64,
    request: WorkspaceSymbolRequest<'_>,
) -> *mut c_char {
    let (server, version, language_generation) = {
        let reg = registry_lock();
        let Some(server) = reg.lsp_of(id) else {
            return err_json("NoLsp", json!({"id": id}));
        };
        let Some(version) = reg.version_of(id) else {
            return err_json("UnknownDoc", json!({"id": id}));
        };
        (
            server,
            version,
            reg.language_generation(id).unwrap_or_default(),
        )
    };
    let resolving = matches!(request, WorkspaceSymbolRequest::Resolve { .. });
    if let WorkspaceSymbolRequest::Resolve { generation, .. } = &request {
        if *generation != language_generation {
            return to_c_ptr(json!({"ok": true, "supported": true, "status": "stale"}).to_string());
        }
    }
    let deadline = language_deadline(timeout_ms);
    let mut requests = pending_workspace_symbols_lock();
    let now = Instant::now();
    requests.retain(|_, request| request.deadline > now && request.document_id != id);
    if requests.len() >= MAX_PENDING_DEFINITIONS {
        return lsp_backpressure(MAX_PENDING_DEFINITIONS);
    }
    let registry = registry_lock();
    if !language_request_is_current(&registry, id, version, language_generation) {
        return to_c_ptr(json!({"ok": true, "supported": true, "status": "stale"}).to_string());
    }
    let request = match match request {
        WorkspaceSymbolRequest::Search(query) => server.workspace_symbols_async(query),
        WorkspaceSymbolRequest::Resolve { item, .. } => server.workspace_symbol_resolve_async(item),
    } {
        Ok(Some(request)) => request,
        Ok(None) => return to_c_ptr(json!({"ok": true, "supported": false}).to_string()),
        Err(error) => return lsp_issue_error("WorkspaceSymbolsFailed", error),
    };
    request.set_deadline(deadline);
    let request_id = NEXT_WORKSPACE_SYMBOL_ID.fetch_add(1, Ordering::Relaxed);
    requests.insert(
        request_id,
        PendingDefinition {
            document_id: id,
            document_version: version,
            language_generation,
            server,
            request,
            deadline,
            options: None,
            resolving_workspace_symbol: resolving,
        },
    );
    to_c_ptr(
        json!({"ok": true, "supported": true, "requestId": request_id, "version": version})
            .to_string(),
    )
}

#[no_mangle]
pub extern "C" fn alula_workspace_symbols_poll(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        enum Poll { Pending, Timeout(PendingDefinition), Stale(PendingDefinition), Complete(PendingDefinition, serde_json::Value), Failed(PendingDefinition, String) }
        let result = {
            let mut requests = pending_workspace_symbols_lock();
            let Some(pending) = requests.get_mut(&request_id) else {
                return to_c_ptr(json!({"ok": true, "status": "cancelled"}).to_string());
            };
            if Instant::now() >= pending.deadline {
                Poll::Timeout(requests.remove(&request_id).unwrap())
            } else if !location_request_is_current(pending) {
                Poll::Stale(requests.remove(&request_id).unwrap())
            } else {
                match pending.request.try_recv() {
                    Ok(None) => Poll::Pending,
                    Ok(Some(response)) => Poll::Complete(requests.remove(&request_id).unwrap(), response),
                    Err(error) => Poll::Failed(requests.remove(&request_id).unwrap(), error),
                }
            }
        };
        match result {
            Poll::Pending => to_c_ptr(json!({"ok": true, "status": "pending"}).to_string()),
            Poll::Timeout(mut pending) => {
                let _ = pending.request.cancel();
                to_c_ptr(json!({"ok": true, "status": "timeout"}).to_string())
            }
            Poll::Stale(mut pending) => {
                let _ = pending.request.cancel();
                to_c_ptr(json!({"ok": true, "status": "stale"}).to_string())
            }
            Poll::Complete(pending, response) => {
                let resolve = pending.resolving_workspace_symbol;
                let response = if resolve && response.is_object() {
                    json!([response])
                } else if !resolve || response.is_null() {
                    response
                } else {
                    return err_json("WorkspaceSymbolsFailed", json!("invalid symbol resolve response"));
                };
                let mut symbols = match extract_workspace_symbols(
                    &response,
                    !resolve && pending.server.workspace_symbol_resolve_supported(),
                ) {
                    Ok(symbols) => symbols,
                    Err(error) => return err_json("WorkspaceSymbolsFailed", json!(error)),
                };
                pending.server.workspace_symbols_utf16(&mut symbols);
                let items: Vec<_> = symbols.into_iter().map(|symbol| {
                    let mut item = json!({
                        "name": symbol.name, "kind": symbol.kind, "uri": symbol.uri,
                        "containerName": symbol.container_name,
                    });
                    if let Some(range) = symbol.range {
                        item["line"] = json!(range.line);
                        item["character"] = json!(range.character);
                        item["endLine"] = json!(range.end_line);
                        item["endCharacter"] = json!(range.end_character);
                    }
                    if let Some(resolve_item) = symbol.resolve_item {
                        item["resolveItem"] = json!(resolve_item);
                        item["providerGeneration"] = json!(pending.language_generation);
                    }
                    item
                }).collect();
                if !location_request_is_current(&pending) {
                    return to_c_ptr(json!({"ok": true, "status": "stale", "requestId": request_id}).to_string());
                }
                to_c_ptr(json!({"ok": true, "status": "completed", "version": pending.document_version, "symbols": items}).to_string())
            }
            Poll::Failed(mut pending, error) => {
                let _ = pending.request.cancel();
                err_json("WorkspaceSymbolsFailed", json!(error))
            }
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_workspace_symbols_poll")))
}

#[no_mangle]
pub extern "C" fn alula_workspace_symbols_cancel(request_id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(mut pending) = pending_workspace_symbols_lock().remove(&request_id) {
            let _ = pending.request.cancel();
        }
        to_c_ptr(json!({"ok": true, "requestId": request_id}).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_workspace_symbols_cancel")))
}

/// 同步兼容补全请求（阻塞至响应或超时）。offset 为文档 UTF-16 口径。
#[no_mangle]
pub extern "C" fn alula_completion(id: u64, offset_utf16: u64, timeout_ms: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let position = {
            let reg = registry_lock();
            let Some((line, character)) = reg.line_col(id, offset_utf16 as usize) else {
                return err_json("UnknownDoc", json!({ "id": id }));
            };
            let Some(uri) = reg.uri_of(id) else {
                return err_json("UnknownDoc", json!("doc 未设置 uri"));
            };
            let Some(server) = reg.lsp_of(id) else {
                return err_json("NoLsp", json!({ "id": id }));
            };
            (uri, server, line, character)
        };
        let (uri, server, line, character) = position;
        match server.completion(&uri, line, character, timeout_ms) {
            Ok(items) => to_c_ptr(json!({ "ok": true, "items": items }).to_string()),
            Err(e) => err_json("CompletionFailed", json!(e)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_completion")))
}

// ---------- 导出函数：Tree-sitter 语法 ----------

/// 当前文档的语法高亮 token（UTF-16 区间 + 捕获类别）。
#[no_mangle]
pub extern "C" fn alula_symbols(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| match crate::doc_symbols(id) {
        Some((version, symbols)) => {
            to_c_ptr(json!({ "ok": true, "version": version, "symbols": symbols }).to_string())
        }
        None => err_json("UnknownDoc", json!({ "id": id })),
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_symbols")))
}

/// Syntax tokens with document-absolute UTF-16 offsets and ordered theme scopes.
#[no_mangle]
pub extern "C" fn alula_syntax(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| match crate::syntax_tokens(id) {
        Some((version, tokens)) => {
            to_c_ptr(json!({ "ok": true, "version": version, "tokens": tokens }).to_string())
        }
        None => err_json("UnknownDoc", json!({ "id": id })),
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_syntax")))
}

/// Syntax tokens for a committed UTF-16 range and explicit editor language.
///
/// # Safety
/// The language must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_syntax_for_view(
    id: u64,
    version: u64,
    language: *const c_char,
    start_utf16: u32,
    end_utf16: u32,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let language = match read_c_str(language) {
            Ok(language) => language,
            Err(error) => return error,
        };
        match crate::syntax_tokens_for_view(
            id,
            version,
            language,
            start_utf16 as usize..end_utf16 as usize,
        ) {
            Some(tokens) => {
                to_c_ptr(json!({ "ok": true, "version": version, "tokens": tokens }).to_string())
            }
            None => err_json("StaleSyntaxView", json!({ "id": id, "version": version })),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_syntax_for_view")))
}

/// Resolve the language at a committed UTF-16 caret.
///
/// # Safety
/// The language must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn alula_syntax_language_at(
    id: u64,
    version: u64,
    language: *const c_char,
    caret_utf16: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let language = match read_c_str(language) {
            Ok(language) if !language.is_empty() && language.len() <= 128 => language,
            Ok(_) => return err_json("InvalidArgument", json!("Invalid language ID length")),
            Err(error) => return error,
        };
        let Ok(caret_utf16) = usize::try_from(caret_utf16) else {
            return err_json("InvalidArgument", json!("Invalid UTF-16 caret"));
        };
        match crate::syntax_language_at(id, version, language, caret_utf16) {
            Some(language) => to_c_ptr(
                json!({ "ok": true, "version": version, "language": language }).to_string(),
            ),
            None => err_json("StaleSyntaxView", json!({ "id": id, "version": version })),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_syntax_language_at")))
}

/// Classify a bounded UTF-8 sample with the pinned offline weights.
///
/// # Safety
/// The pointers must each refer to a readable buffer of the specified size.
#[no_mangle]
pub unsafe extern "C" fn alula_detect_local_languages(
    sample: *const u8,
    sample_bytes: usize,
    weights: *const u8,
    weights_bytes: usize,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        if sample.is_null()
            || sample_bytes > editor_lang::DETECTION_SAMPLE_UTF16 * 3
            || weights.is_null()
            || weights_bytes != editor_lang::DETECTION_WEIGHTS_BYTES
        {
            return err_json("InvalidArgument", json!("Invalid detection buffer"));
        }
        let sample = unsafe { std::slice::from_raw_parts(sample, sample_bytes) };
        let Ok(sample) = std::str::from_utf8(sample) else {
            return err_json("InvalidArgument", json!("Invalid UTF-8 detection sample"));
        };
        let weights = unsafe { std::slice::from_raw_parts(weights, weights_bytes) };
        let candidates = editor_lang::detect_local_languages(sample, weights);
        to_c_ptr(json!({ "ok": true, "candidates": candidates }).to_string())
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_detect_local_languages")))
}

// ---------- 导出函数：工作区文件系统 / 原子保存 ----------

/// 读取本地文件或目录的元数据。
///
/// # Safety
/// `path` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_ws_stat(path: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s,
            Err(e) => return e,
        };
        match editor_workspace::stat(path) {
            Ok(stat) => to_c_ptr(json!({ "ok": true, "stat": stat }).to_string()),
            Err(e) => err_json(e_code(&e), json!(e.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_stat")))
}

static RESOURCE_EDIT_TRANSACTIONS: OnceLock<
    Mutex<HashMap<u64, editor_workspace::ResourceEditTransaction>>,
> = OnceLock::new();
static NEXT_RESOURCE_EDIT: AtomicU64 = AtomicU64::new(1);
const MAX_RESOURCE_EDIT_TRANSACTIONS: usize = 16;
const MAX_RESOURCE_EDIT_JSON_BYTES: usize = 64 * 1024;

fn resource_edits() -> MutexGuard<'static, HashMap<u64, editor_workspace::ResourceEditTransaction>>
{
    RESOURCE_EDIT_TRANSACTIONS
        .get_or_init(|| Mutex::new(HashMap::new()))
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// # Safety
/// `roots_ptr` must be a valid, NUL-terminated UTF-8 JSON string.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_resource_edit_begin(roots_ptr: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let roots = match unsafe { read_c_str(roots_ptr) } {
            Ok(value) if value.len() <= MAX_RESOURCE_EDIT_JSON_BYTES => value,
            Ok(_) => {
                return err_json(
                    "InvalidArgument",
                    json!("resource edit JSON exceeds the byte budget"),
                )
            }
            Err(error) => return error,
        };
        let Ok(roots) = serde_json::from_str(roots) else {
            return err_json(
                "InvalidArgument",
                json!("expected a list of workspace roots"),
            );
        };
        let mut transactions = resource_edits();
        if transactions.len() >= MAX_RESOURCE_EDIT_TRANSACTIONS {
            return err_json(
                "ResourceEditCapacity",
                json!("resource edit history is full"),
            );
        }
        match editor_workspace::ResourceEditTransaction::new(roots) {
            Ok(transaction) => {
                let id = NEXT_RESOURCE_EDIT.fetch_add(1, Ordering::Relaxed);
                transactions.insert(id, transaction);
                to_c_ptr(json!({"ok": true, "transactionId": id}).to_string())
            }
            Err(error) => err_json("ResourceEditFailed", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_resource_edit_begin")))
}

/// # Safety
/// `edit_ptr` must be a valid, NUL-terminated UTF-8 JSON string.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_resource_edit_step(
    id: u64,
    edit_ptr: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let edit = match unsafe { read_c_str(edit_ptr) } {
            Ok(value) if value.len() <= MAX_RESOURCE_EDIT_JSON_BYTES => value,
            Ok(_) => {
                return err_json(
                    "InvalidArgument",
                    json!("resource edit JSON exceeds the byte budget"),
                )
            }
            Err(error) => return error,
        };
        let Ok(edit) = serde_json::from_str(edit) else {
            return err_json("InvalidArgument", json!("invalid workspace resource edit"));
        };
        let mut transactions = resource_edits();
        let Some(transaction) = transactions.get_mut(&id) else {
            return err_json("UnknownResourceEdit", json!({"transactionId": id}));
        };
        match transaction.step(edit) {
            Ok(changed) => to_c_ptr(json!({"ok": true, "changed": changed}).to_string()),
            Err(error) => err_json("ResourceEditFailed", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_resource_edit_step")))
}

#[no_mangle]
pub extern "C" fn alula_ws_resource_edit_action(id: u64, action: u8) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let mut transactions = resource_edits();
        if action == 4 {
            transactions.remove(&id);
            return to_c_ptr(json!({"ok": true}).to_string());
        }
        let Some(transaction) = transactions.get_mut(&id) else {
            return err_json("UnknownResourceEdit", json!({"transactionId": id}));
        };
        let result = match action {
            0 => transaction.commit(),
            1 => transaction.rollback(),
            2 => transaction.replay_committed(false),
            3 => transaction.replay_committed(true),
            _ => return err_json("InvalidArgument", json!({"action": action})),
        };
        match result {
            Ok(()) => {
                if action == 1 {
                    transactions.remove(&id);
                }
                to_c_ptr(json!({"ok": true}).to_string())
            }
            Err(error) => err_json("ResourceEditFailed", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_resource_edit_action")))
}

/// Create an empty local file or directory relative to an existing parent.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_create_entry(
    parent: *const c_char,
    relative: *const c_char,
    directory: bool,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let parent = match read_c_str(parent) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let relative = match read_c_str(relative) {
            Ok(s) => s,
            Err(e) => return e,
        };
        workspace_mutation_json(editor_workspace::create_entry(parent, relative, directory))
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_create_entry")))
}

/// Rename an existing entry within its parent without replacing a destination.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_rename_entry(
    source: *const c_char,
    name: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let source = match read_c_str(source) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let name = match read_c_str(name) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let result = editor_workspace::rename_entry(source, name);
        if result.is_ok()
            && std::path::Path::new(source).file_name() != Some(std::ffi::OsStr::new(name))
        {
            crate::language_services::retire_path_diagnostics(source);
        }
        workspace_mutation_json(result)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_rename_entry")))
}

/// Move a local resource to a destination without replacing an entry.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_move_entry(
    source: *const c_char,
    destination: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let source = match read_c_str(source) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let destination = match read_c_str(destination) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let result = editor_workspace::move_entry(source, destination);
        if result.is_ok() && source != destination {
            crate::language_services::retire_path_diagnostics(source);
        }
        workspace_mutation_json(result)
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_move_entry")))
}

/// Copy a local resource into an existing directory.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_copy_entry(
    source: *const c_char,
    parent: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let source = match read_c_str(source) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let parent = match read_c_str(parent) {
            Ok(s) => s,
            Err(e) => return e,
        };
        match editor_workspace::copy_entry(source, parent) {
            Ok((name, directory)) => {
                to_c_ptr(json!({ "ok": true, "name": name, "directory": directory }).to_string())
            }
            Err(error) => workspace_mutation_json(Err(error)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_copy_entry")))
}

#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "camelCase")]
enum WorkspaceDeleteRequest {
    Delete {
        root: String,
        path: String,
        trash: bool,
        undo_budget: usize,
    },
    Restore {
        root: String,
        path: String,
        contents: String,
    },
}

/// Delete a local workspace entry or restore a bounded byte snapshot.
///
/// # Safety
/// `request` must point to valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_ws_delete_operation(request: *const c_char) -> *mut c_char {
    use base64::{engine::general_purpose::STANDARD, Engine as _};
    catch_unwind(AssertUnwindSafe(|| {
        let request = match read_c_str(request) {
            Ok(request) => request,
            Err(error) => return error,
        };
        match serde_json::from_str(request) {
            Ok(WorkspaceDeleteRequest::Delete {
                root,
                path,
                trash,
                undo_budget,
            }) => match editor_workspace::remove_entry(&root, &path, trash, undo_budget) {
                Ok(contents) => to_c_ptr(
                    json!({
                        "ok": true,
                        "contents": contents.map(|bytes| STANDARD.encode(bytes)),
                    })
                    .to_string(),
                ),
                Err(error) => workspace_mutation_json(Err(error)),
            },
            Ok(WorkspaceDeleteRequest::Restore {
                root,
                path,
                contents,
            }) => {
                if contents.len() > editor_workspace::DELETE_UNDO_LIMIT.div_ceil(3) * 4 {
                    return err_json("InvalidPath", json!("Delete snapshot is too large"));
                }
                match STANDARD.decode(contents) {
                    Ok(bytes) => workspace_mutation_json(editor_workspace::restore_entry(
                        &root, &path, &bytes,
                    )),
                    Err(error) => err_json("InvalidArgument", json!(error.to_string())),
                }
            }
            Err(error) => err_json("InvalidArgument", json!(error.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_delete_operation")))
}

fn workspace_mutation_json(result: std::io::Result<()>) -> *mut c_char {
    match result {
        Ok(()) => to_c_ptr(json!({ "ok": true }).to_string()),
        Err(error) => {
            use std::io::ErrorKind;
            let code = match error.kind() {
                ErrorKind::AlreadyExists => "AlreadyExists",
                ErrorKind::NotFound => "NotFound",
                ErrorKind::NotADirectory => "NotADirectory",
                ErrorKind::PermissionDenied | ErrorKind::ReadOnlyFilesystem => "PermissionDenied",
                ErrorKind::InvalidInput => "InvalidPath",
                _ => "IoError",
            };
            err_json(code, json!(error.to_string()))
        }
    }
}

/// 枚举目录。
///
/// # Safety
/// `path` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_ws_list_dir(path: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s,
            Err(e) => return e,
        };
        match editor_workspace::list_dir(path) {
            Ok(entries) => to_c_ptr(json!({ "ok": true, "entries": entries }).to_string()),
            Err(e) => err_json(e_code(&e), json!(e.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_list_dir")))
}

/// 读取 UTF-8 文本文件。
///
/// # Safety
/// `path` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_ws_read_file(path: *const c_char) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s,
            Err(e) => return e,
        };
        match editor_workspace::read_file(path) {
            Ok(content) => to_c_ptr(json!({ "ok": true, "content": content }).to_string()),
            Err(e) => err_json(e_code(&e), json!(e.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_read_file")))
}

/// 读取文本文件并返回规范 LF 内容及编码/BOM/EOL 元数据；可选指定重开编码。
///
/// # Safety
/// `path` 必须是合法的 NUL 结尾 UTF-8；`encoding_override` 为 NULL 或合法 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_ws_read_file_document(
    path: *const c_char,
    encoding_override: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let encoding = if encoding_override.is_null() {
            None
        } else {
            let id = match read_c_str(encoding_override) {
                Ok(s) => s,
                Err(e) => return e,
            };
            let Some(encoding) = TextEncoding::from_id(id) else {
                return err_json("InvalidArgument", json!({ "encoding": id }));
            };
            Some(encoding)
        };
        match editor_workspace::read_file_document(path, encoding) {
            Ok(document) => to_c_ptr(
                json!({
                    "ok": true,
                    "content": document.text,
                    "encoding": document.options.encoding.id(),
                    "bom": document.options.bom,
                    "lineEnding": document.options.line_ending.id(),
                })
                .to_string(),
            ),
            Err(e) => err_json(e_code(&e), json!(e.to_string())),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_ws_read_file_document")))
}

/// Atomically restore a local history snapshot. Null `expected` with length
/// zero requires an absent target; a non-null buffer identifies an existing file.
///
/// # Safety
/// Paths must be valid NUL-terminated UTF-8. A non-null `expected` must point to
/// `expected_len` readable bytes for the duration of the call.
#[no_mangle]
pub unsafe extern "C" fn alula_doc_restore_snapshot(
    path: *const c_char,
    snapshot: *const c_char,
    expected: *const u8,
    expected_len: usize,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(path) => path,
            Err(error) => return error,
        };
        let snapshot = match read_c_str(snapshot) {
            Ok(snapshot) => snapshot,
            Err(error) => return error,
        };
        if (expected.is_null() && expected_len != 0)
            || expected_len > editor_doc::LOCAL_HISTORY_RESTORE_LIMIT
        {
            return err_json("InvalidArgument", json!("invalid expected snapshot bytes"));
        }
        let result = if expected.is_null() {
            editor_doc::restore_missing_snapshot(path, snapshot)
        } else {
            let expected = unsafe { std::slice::from_raw_parts(expected, expected_len) };
            editor_doc::restore_snapshot(path, snapshot, expected)
        };
        match result {
            Ok(()) => to_c_ptr(json!({ "ok": true }).to_string()),
            Err(error) => save_error_json(error),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_restore_snapshot")))
}

/// 将文档当前全文原子保存到指定路径（校验 base_version；docs/02 §6.3）。
///
/// # Safety
/// `path` 必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_doc_save_file(
    id: u64,
    path: *const c_char,
    base_version: u64,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        let (version, text) = {
            let reg = registry_lock();
            match reg.content(id) {
                Some(vt) => vt,
                None => return err_json("UnknownDoc", json!({ "id": id })),
            }
        };
        if version != base_version {
            return err_json("VersionMismatch", json!({ "current": version }));
        }
        match editor_doc::atomic_save(&path, &text) {
            Ok(()) => to_c_ptr(json!({ "ok": true, "version": version, "path": path }).to_string()),
            Err(e) => save_error_json(e),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_doc_save_file")))
}

/// 按指定编码/BOM/EOL 原子保存文档当前全文，并校验版本。
///
/// # Safety
/// 所有字符串参数必须是合法的 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn alula_doc_save_file_with_options(
    id: u64,
    path: *const c_char,
    base_version: u64,
    encoding: *const c_char,
    bom: u8,
    line_ending: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let path = match read_c_str(path) {
            Ok(s) => s.to_string(),
            Err(e) => return e,
        };
        let encoding_id = match read_c_str(encoding) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let Some(encoding) = TextEncoding::from_id(encoding_id) else {
            return err_json("InvalidArgument", json!({ "encoding": encoding_id }));
        };
        if bom > 1 {
            return err_json("InvalidArgument", json!({ "bom": bom }));
        }
        let line_ending_id = match read_c_str(line_ending) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let Some(line_ending) = LineEnding::from_id(line_ending_id) else {
            return err_json("InvalidArgument", json!({ "lineEnding": line_ending_id }));
        };
        let (version, text) = {
            let reg = registry_lock();
            match reg.content(id) {
                Some(vt) => vt,
                None => return err_json("UnknownDoc", json!({ "id": id })),
            }
        };
        if version != base_version {
            return err_json("VersionMismatch", json!({ "current": version }));
        }
        let options = TextFileOptions {
            encoding,
            bom: bom != 0,
            line_ending,
        };
        match editor_doc::atomic_save_with_options(&path, &text, options) {
            Ok(()) => to_c_ptr(json!({ "ok": true, "version": version, "path": path }).to_string()),
            Err(e) => save_error_json(e),
        }
    }))
    .unwrap_or_else(|_| {
        err_json(
            "Internal",
            json!("panic in alula_doc_save_file_with_options"),
        )
    })
}

/// didSave（触发 flycheck 等）。
#[no_mangle]
pub extern "C" fn alula_lsp_did_save(id: u64) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let reg = registry_lock();
        let Some(uri) = reg.uri_of(id) else {
            return err_json("UnknownDoc", json!("doc 未设置 uri"));
        };
        let Some(server) = reg.lsp_of(id) else {
            return err_json("NoLsp", json!({ "id": id }));
        };
        match server.did_save(&uri) {
            Ok(()) => to_c_ptr(json!({ "ok": true }).to_string()),
            Err(e) => err_json("SendFailed", json!(e)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_did_save")))
}

fn save_error_json(error: editor_doc::SaveError) -> *mut c_char {
    use editor_doc::SaveError;
    use std::io::ErrorKind;

    let io_error = match &error {
        SaveError::ReadOnlyTarget(path) => {
            return err_json("ReadOnlyFile", json!({ "path": path }))
        }
        SaveError::TargetChanged(path) => {
            return err_json("TargetChanged", json!({ "path": path }))
        }
        SaveError::UnrepresentableCharacters(encoding) => {
            return err_json("UnrepresentableCharacter", json!({ "encoding": encoding }));
        }
        // MoveFileEx can report ACCESS_DENIED for a destination held without
        // delete sharing. At replacement time that code alone cannot identify
        // an ACL denial, so report the failed atomic save.
        SaveError::RenameFailed(_, source)
            if cfg!(windows) && source.kind() == ErrorKind::PermissionDenied =>
        {
            None
        }
        SaveError::InspectTargetFailed(_, source)
        | SaveError::CreateTempFailed(_, source)
        | SaveError::WriteFailed(_, source)
        | SaveError::SyncFailed(_, source)
        | SaveError::RenameFailed(_, source) => Some(source),
        _ => None,
    };
    let code = match io_error.map(std::io::Error::kind) {
        Some(ErrorKind::NotFound) => "NotFound",
        Some(ErrorKind::NotADirectory) => "NotADirectory",
        Some(ErrorKind::IsADirectory) => "IsADirectory",
        Some(ErrorKind::PermissionDenied | ErrorKind::ReadOnlyFilesystem) => "PermissionDenied",
        _ => "SaveFailed",
    };
    err_json(code, json!(error.to_string()))
}

fn e_code(e: &editor_workspace::WorkspaceError) -> &'static str {
    use editor_workspace::WorkspaceError as E;
    match e {
        E::NotFound(_) => "NotFound",
        E::NotADirectory(_) => "NotADirectory",
        E::IsADirectory(_) => "IsADirectory",
        E::PermissionDenied(_) => "PermissionDenied",
        E::BinaryFile(_) => "BinaryFile",
        E::UnsupportedEncoding(_, _) => "UnsupportedEncoding",
        E::Io(_) => "IoError",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    fn take(ptr: *mut c_char) -> serde_json::Value {
        assert!(!ptr.is_null());
        let s = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_string();
        unsafe { alula_string_free(ptr) };
        serde_json::from_str(&s).unwrap()
    }

    fn c(s: &str) -> CString {
        CString::new(s).unwrap()
    }

    #[cfg(windows)]
    #[test]
    fn atomic_save_failure_keeps_bytes_when_replacement_is_blocked() {
        use std::os::windows::fs::OpenOptionsExt;

        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("文档 #.txt");
        let original = "\u{feff}😀\r\noriginal".as_bytes();
        std::fs::write(&path, original).unwrap();

        // Allow read and write handles, but deny the delete access needed to
        // rename over the destination.
        let held = std::fs::OpenOptions::new()
            .read(true)
            .share_mode(0x1 | 0x2)
            .open(&path)
            .unwrap();
        let id = 73014;
        let opened = take(unsafe { alula_doc_open(id, c("replacement").as_ptr()) });
        let version = opened["version"].as_u64().unwrap();
        let wire_path = c(path.to_str().unwrap());
        let saved = take(unsafe { alula_doc_save_file(id, wire_path.as_ptr(), version) });
        assert_eq!(saved["error"]["code"], "SaveFailed", "{saved}");
        assert_eq!(std::fs::read(&path).unwrap(), original);
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
        drop(held);
        let saved = take(unsafe { alula_doc_save_file(id, wire_path.as_ptr(), version) });
        assert_eq!(saved["ok"], true, "{saved}");
        assert_eq!(std::fs::read(&path).unwrap(), b"replacement");
        take(alula_doc_close(id));
    }

    #[test]
    fn abi_version_is_exposed() {
        assert_eq!(alula_abi_version(), ALULA_ABI_VERSION);
        assert_eq!(alula_abi_version(), 139);
    }

    #[test]
    fn file_link_ffi_preserves_version_and_absolute_utf16_range() {
        let id = 5_356_001;
        let prefix = "\u{feff}🦊\r\n中🦊 (";
        let uri = "file:///tmp/%E4%B8%AD%20(a).rs";
        let content = c(&format!("{prefix}{uri}).\r\n"));
        let opened = take(unsafe { alula_doc_open(id, content.as_ptr()) });
        let start = prefix.encode_utf16().count();
        let end = start + uri.encode_utf16().count();
        let link = take(alula_doc_link_at(id, (start + 9) as u64));
        assert_eq!(
            link,
            json!({
                "ok": true,
                "version": opened["version"],
                "link": { "uri": uri, "isWeb": false, "startUtf16": start, "endUtf16": end }
            })
        );
        assert_eq!(
            take(alula_doc_link_at(id, (end + 1) as u64)),
            json!({ "ok": true, "version": opened["version"], "link": null })
        );
        assert_eq!(
            take(alula_doc_link_at(id, u64::from(u32::MAX)))["error"]["code"],
            "InvalidUtf16Offset"
        );
        assert_eq!(take(alula_doc_close(id))["ok"], true);
        assert_eq!(
            take(alula_doc_link_at(id, 0))["error"]["code"],
            "UnknownDoc"
        );
    }

    #[test]
    fn web_link_ffi_preserves_the_original_token_and_utf16_range() {
        let id = 5_511_001;
        let prefix = "\u{feff}开头🦊\r\n查看「";
        let uri = "HTTPS://example.invalid/雪😀%20x?q=%23#ref";
        let content = c(&format!("{prefix}{uri}」，\r\n"));
        let opened = take(unsafe { alula_doc_open(id, content.as_ptr()) });
        let start = prefix.encode_utf16().count();
        let end = start + uri.encode_utf16().count();
        assert_eq!(
            take(alula_doc_link_at(id, (start + 10) as u64)),
            json!({
                "ok": true,
                "version": opened["version"],
                "link": { "uri": uri, "isWeb": true, "startUtf16": start, "endUtf16": end }
            })
        );
        assert!(take(alula_doc_link_at(id, (end + 1) as u64))["link"].is_null());
        assert_eq!(take(alula_doc_close(id))["ok"], true);
    }

    fn merge_call(request_json: &str) -> serde_json::Value {
        let request = c(request_json);
        take(unsafe { alula_merge_project_json(request.as_ptr()) })
    }

    fn merge_combination_candidate_call(request_json: &str) -> serde_json::Value {
        let request = c(request_json);
        take(unsafe { alula_merge_combination_candidate_json(request.as_ptr()) })
    }

    #[test]
    fn merge_combination_candidate_ffi_returns_complete_candidate_or_null() {
        let candidate = merge_combination_candidate_call(
            &json!({
                "base": "left=0\nright=0\n",
                "input1": "left=1\nright=0\n",
                "input2": "left=0\nright=2\n"
            })
            .to_string(),
        );
        assert_eq!(candidate["ok"], true);
        assert_eq!(candidate["candidateText"], "left=1\nright=2\n");
        assert!(candidate.get("error").is_none());

        let overlapping = merge_combination_candidate_call(
            &json!({
                "base": "value=0\n",
                "input1": "value=1\n",
                "input2": "value=2\n"
            })
            .to_string(),
        );
        assert_eq!(overlapping, json!({ "ok": true, "candidateText": null }));

        let unchanged = merge_combination_candidate_call(
            &json!({
                "base": "base",
                "input1": "changed",
                "input2": "base"
            })
            .to_string(),
        );
        assert_eq!(unchanged, json!({ "ok": true, "candidateText": null }));
    }

    #[test]
    fn merge_combination_candidate_ffi_preserves_utf8_bom_and_mixed_line_endings() {
        let response = merge_combination_candidate_call(
            &json!({
                "base": "\u{feff}🦊\r\nleft=0\rright=0\nend=0",
                "input1": "\u{feff}🦊\r\nleft=1\rright=0\nend=0",
                "input2": "\u{feff}🦊\r\nleft=0\rright=2\nend=0"
            })
            .to_string(),
        );
        assert_eq!(response["ok"], true);
        assert_eq!(
            response["candidateText"],
            "\u{feff}🦊\r\nleft=1\rright=2\nend=0"
        );
    }

    #[test]
    fn merge_combination_candidate_ffi_rejects_invalid_and_over_limit_requests() {
        assert_eq!(
            merge_combination_candidate_call("{")["error"]["code"],
            "InvalidArgument"
        );
        assert_eq!(
            merge_combination_candidate_call(
                r#"{"base":"a","input1":"b","input2":"c","unexpected":true}"#
            )["error"]["code"],
            "InvalidArgument"
        );

        let oversized_request = " ".repeat(MAX_MERGE_REQUEST_JSON_BYTES + 1);
        let request = c(&oversized_request);
        assert_eq!(
            take(unsafe { alula_merge_combination_candidate_json(request.as_ptr()) })["error"]
                ["code"],
            "RequestTooLarge"
        );

        let oversized_input = json!({
            "base": "x".repeat(2 * 1024 * 1024 + 1),
            "input1": "",
            "input2": ""
        })
        .to_string();
        let response = merge_combination_candidate_call(&oversized_input);
        assert_eq!(response["error"]["code"], "MergeCombinationLimit");
        assert_eq!(response["error"]["detail"]["limit"], "totalInputBytes");
        assert!(response.get("candidateText").is_none());
    }

    #[test]
    fn merge_combination_candidate_ffi_errors_are_bounded_and_never_partial() {
        let trace_error = take(merge_combination_error_response(
            CombinationError::TraceLimit,
        ));
        assert_eq!(trace_error["error"]["code"], "MergeCombinationLimit");
        assert_eq!(trace_error["error"]["detail"]["limit"], "traceCells");
        assert!(trace_error.get("candidateText").is_none());

        let response_too_large = take(merge_combination_candidate_response_with_limit(
            Some("complete candidate".to_owned()),
            1,
        ));
        assert_eq!(response_too_large["error"]["code"], "ResponseTooLarge");
        assert_eq!(response_too_large["error"]["detail"]["maxBytes"], 1);
        assert!(response_too_large.get("candidateText").is_none());
    }

    #[test]
    fn merge_projection_ffi_preserves_bom_unicode_and_mixed_line_endings() {
        let response = merge_call(
            &json!({
                "base": "\u{feff}🦊\r\nbase\rend\n",
                "input1": "\u{feff}🦊\r\nours\rend\n",
                "input2": "\u{feff}🦊\r\nbase\rtheirs\n"
            })
            .to_string(),
        );
        assert_eq!(response["ok"], true);
        assert_eq!(response["result"], "\u{feff}🦊\r\nours\rtheirs\n");
        assert_eq!(response["conflictCount"], 0);
        assert_eq!(response["unresolvedConflictCount"], 0);

        let no_final_newline = merge_call(
            &json!({
                "base": "base",
                "input1": "left",
                "input2": "right",
                "resolutions": [{ "conflictId": 0, "side": "input2" }]
            })
            .to_string(),
        );
        assert_eq!(no_final_newline["result"], "right");
        assert_eq!(no_final_newline["conflicts"][0]["resolution"], "input2");
        assert_eq!(no_final_newline["conflicts"][0]["resultStartUtf16"], 0);
        assert_eq!(no_final_newline["conflicts"][0]["resultEndUtf16"], 5);
    }

    #[test]
    fn merge_projection_ffi_applies_accept_all_before_per_conflict_overrides() {
        let response = merge_call(
            &json!({
                "base": "a\nm\nz\n",
                "input1": "A\nm\nUP1\n",
                "input2": "B\nm\nDOWN2\n",
                "acceptAll": "input1",
                "resolutions": [{ "conflictId": 1, "side": "input2" }]
            })
            .to_string(),
        );
        assert_eq!(response["ok"], true);
        assert_eq!(response["result"], "A\nm\nDOWN2\n");
        assert_eq!(response["conflictCount"], 2);
        assert_eq!(response["unresolvedConflictCount"], 0);
        assert_eq!(response["conflicts"][0]["id"], 0);
        assert_eq!(response["conflicts"][0]["baseStartLine"], 0);
        assert_eq!(response["conflicts"][0]["baseEndLineExclusive"], 1);
        assert_eq!(response["conflicts"][0]["resultStartUtf16"], 0);
        assert_eq!(response["conflicts"][0]["resultEndUtf16"], 2);
        assert_eq!(response["conflicts"][0]["resolution"], "input1");
        assert_eq!(response["conflicts"][1]["resultStartUtf16"], 4);
        assert_eq!(response["conflicts"][1]["resultEndUtf16"], 10);
        assert_eq!(response["conflicts"][1]["resolution"], "input2");

        let unresolved = merge_call(
            &json!({
                "base": "base",
                "input1": "left",
                "input2": "right"
            })
            .to_string(),
        );
        assert_eq!(unresolved["result"], "base");
        assert_eq!(unresolved["unresolvedConflictCount"], 1);
        assert_eq!(unresolved["conflicts"][0]["baseText"], "base");
        assert_eq!(unresolved["conflicts"][0]["resultStartUtf16"], 0);
        assert_eq!(unresolved["conflicts"][0]["resultEndUtf16"], 4);
    }

    #[test]
    fn merge_projection_ffi_ranges_follow_unicode_choices_and_empty_deletions() {
        let base = "\u{feff}😀\r\nold\r\nmiddle\rold2\n";
        let input1 = "\u{feff}😀\r\nlonger 🦊\r\nmiddle\rours2\n";
        let input2 = "\u{feff}😀\r\nincoming\r\nmiddle\rother2";
        let unresolved =
            merge_call(&json!({"base":base,"input1":input1,"input2":input2}).to_string());
        assert_eq!(unresolved["conflicts"][0]["resultStartUtf16"], 5);
        assert_eq!(unresolved["conflicts"][0]["resultEndUtf16"], 10);
        assert_eq!(unresolved["conflicts"][1]["resultStartUtf16"], 17);
        assert_eq!(unresolved["conflicts"][1]["resultEndUtf16"], 22);

        let first_resolved = merge_call(
            &json!({
                "base":base,
                "input1":input1,
                "input2":input2,
                "resolutions":[{"conflictId":0,"side":"input1"}]
            })
            .to_string(),
        );
        assert_eq!(first_resolved["conflicts"][1]["resultStartUtf16"], 23);
        assert_eq!(first_resolved["conflicts"][1]["resultEndUtf16"], 28);

        let both_resolved = merge_call(
            &json!({
                "base":base,
                "input1":input1,
                "input2":input2,
                "resolutions":[
                    {"conflictId":0,"side":"input1"},
                    {"conflictId":1,"side":"input2"}
                ]
            })
            .to_string(),
        );
        assert_eq!(
            both_resolved["result"],
            "\u{feff}😀\r\nlonger 🦊\r\nmiddle\rother2"
        );
        assert_eq!(both_resolved["conflicts"][1]["resultStartUtf16"], 23);
        assert_eq!(both_resolved["conflicts"][1]["resultEndUtf16"], 29);

        let deletion = merge_call(
            &json!({
                "base":"prefix\nremoved\nsuffix\n",
                "input1":"prefix\nsuffix\n",
                "input2":"prefix\nchanged\nsuffix\n",
                "resolutions":[{"conflictId":0,"side":"input1"}]
            })
            .to_string(),
        );
        assert_eq!(deletion["result"], "prefix\nsuffix\n");
        assert_eq!(deletion["conflicts"][0]["resultStartUtf16"], 7);
        assert_eq!(deletion["conflicts"][0]["resultEndUtf16"], 7);

        let insertion = merge_call(
            &json!({
                "base":"before\nafter\n",
                "input1":"before\nours\nafter\n",
                "input2":"before\ntheirs\nafter\n"
            })
            .to_string(),
        );
        assert_eq!(insertion["conflicts"][0]["baseStartLine"], 1);
        assert_eq!(insertion["conflicts"][0]["baseEndLineExclusive"], 1);
        assert_eq!(insertion["conflicts"][0]["resultStartUtf16"], 7);
        assert_eq!(insertion["conflicts"][0]["resultEndUtf16"], 7);

        let accepted_insertion = merge_call(
            &json!({
                "base":"before\nafter\n",
                "input1":"before\nours\nafter\n",
                "input2":"before\ntheirs\nafter\n",
                "resolutions":[{"conflictId":0,"side":"input2"}]
            })
            .to_string(),
        );
        assert_eq!(accepted_insertion["result"], "before\ntheirs\nafter\n");
        assert_eq!(accepted_insertion["conflicts"][0]["resultStartUtf16"], 7);
        assert_eq!(accepted_insertion["conflicts"][0]["resultEndUtf16"], 14);
    }

    #[test]
    fn merge_projection_ffi_rejects_invalid_and_oversized_requests() {
        assert_eq!(merge_call("{")["error"]["code"], "InvalidArgument");
        assert_eq!(
            merge_call(
                r#"{"base":"base","input1":"left","input2":"right","resolutions":[{"conflictId":9,"side":"input1"}]}"#
            )["error"]["code"],
            "UnknownConflict"
        );
        assert_eq!(
            merge_call(
                r#"{"base":"base","input1":"left","input2":"right","resolutions":[{"conflictId":0,"side":"input1"},{"conflictId":0,"side":"input2"}]}"#
            )["error"]["code"],
            "InvalidArgument"
        );

        let oversized = " ".repeat(MAX_MERGE_REQUEST_JSON_BYTES + 1);
        let request = c(&oversized);
        assert_eq!(
            take(unsafe { alula_merge_project_json(request.as_ptr()) })["error"]["code"],
            "RequestTooLarge"
        );

        let model_limited = json!({
            "base": "x".repeat(8 * 1024 * 1024 + 1),
            "input1": "",
            "input2": ""
        })
        .to_string();
        assert_eq!(merge_call(&model_limited)["error"]["code"], "TextTooLarge");
    }

    #[test]
    fn case_transform_ffi_uses_full_unicode_mapping_and_preserves_nul() {
        let upper = c(r#"{"text":"straße\u0000ﬃ","uppercase":true}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_case(upper.as_ptr()) })["text"],
            "STRASSE\0FFI"
        );
        let lower = c(r#"{"text":"İ","uppercase":false}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_case(lower.as_ptr()) })["text"],
            "i\u{307}"
        );
    }

    #[test]
    fn title_case_ffi_uses_unicode_boundaries_and_preserves_nul() {
        let request = c(r#"{"text":"ßETA\u0000eCLAIR"}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_title_case(request.as_ptr()) })["text"],
            "SSeta\0Eclair"
        );
    }

    #[test]
    fn camel_case_ffi_uses_unicode_boundaries_and_preserves_nul() {
        let request = c(r#"{"text":"linux-save-ok\u0000Foo-bar"}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_camel_case(request.as_ptr()) })["text"],
            "linuxSaveOk\0FooBar"
        );
    }

    #[test]
    fn snake_case_ffi_uses_unicode_boundaries_and_preserves_nul() {
        let request = c(r#"{"text":"XMLHttpRequest\u0000fooBARBaz"}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_snake_case(request.as_ptr()) })["text"],
            "xml_http_request\0foo_bar_baz"
        );
    }

    #[test]
    fn pascal_case_ffi_uses_unicode_boundaries_and_preserves_nul() {
        let request = c(r#"{"text":"foo.bar-baz\u0000HTTP"}"#);
        assert_eq!(
            take(unsafe { alula_text_transform_pascal_case(request.as_ptr()) })["text"],
            "Foo.BarBaz\0HTTP"
        );
    }

    #[test]
    fn number_adjustment_ffi_is_utf16_bounded_and_nul_safe() {
        let request = c(
            r#"{"text":"🦊 x=12.3\u0000","caretUtf16":9,"deltaMilli":100,"includesLineStart":true,"includesLineEnd":true}"#,
        );
        let result = take(unsafe { alula_text_adjust_number(request.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(
            result["plan"],
            json!({
                "startUtf16": 5,
                "endUtf16": 9,
                "removedText": "12.3",
                "insertedText": "12.4",
            })
        );

        let split_surrogate = c(
            r#"{"text":"🦊1","caretUtf16":1,"deltaMilli":100,"includesLineStart":true,"includesLineEnd":true}"#,
        );
        assert_eq!(
            take(unsafe { alula_text_adjust_number(split_surrogate.as_ptr()) })["error"]["code"],
            "InvalidUtf16Offset"
        );

        let truncated = c(
            r#"{"text":"12","caretUtf16":2,"deltaMilli":100,"includesLineStart":false,"includesLineEnd":false}"#,
        );
        assert_eq!(
            take(unsafe { alula_text_adjust_number(truncated.as_ptr()) })["error"]["code"],
            "TruncatedNumber"
        );
    }

    #[test]
    fn semantic_token_ffi_requires_a_registered_lsp_document() {
        assert_eq!(
            take(alula_semantic_tokens_start(91_000, 1_000))["error"]["code"],
            "UnknownDoc"
        );
        assert_eq!(
            take(alula_semantic_tokens_poll(91_000))["status"],
            "cancelled"
        );
        assert_eq!(take(alula_semantic_tokens_cancel(91_000))["ok"], true);
    }

    #[test]
    fn semantic_token_ranges_map_utf16_lines_to_absolute_offsets() {
        let buffer = editor_buffer::TextBuffer::open("🦊x\r\nz");
        let version = buffer.version();
        let tokens = vec![
            SemanticToken {
                line: 0,
                start_character: 2,
                length: 1,
                kind: "variable".into(),
            },
            SemanticToken {
                line: 1,
                start_character: 0,
                length: 1,
                kind: "function".into(),
            },
        ];
        let ranges = semantic_token_ranges(&tokens, version, |line| {
            Some(buffer.line_offset_utf16(line))
        })
        .unwrap();
        assert_eq!(ranges[0]["start_utf16"], 2);
        assert_eq!(ranges[0]["end_utf16"], 3);
        assert_eq!(ranges[1]["start_utf16"], 5);
        assert_eq!(ranges[1]["end_utf16"], 6);
        assert!(semantic_token_ranges(&tokens, version + 1, |line| {
            Some(buffer.line_offset_utf16(line))
        })
        .is_err());
    }

    #[test]
    fn lsp_did_close_without_server_keeps_document_open() {
        let id = 209;
        take(unsafe { alula_doc_open(id, c("still open").as_ptr()) });
        take(unsafe { alula_doc_set_uri(id, c("file:///still-open.txt").as_ptr()) });

        let closed = take(alula_lsp_did_close(id));
        assert_eq!(closed["ok"], true);
        assert_eq!(closed["closed"], false);
        assert_eq!(take(alula_doc_resync(id))["content"], "still open");
    }

    #[test]
    fn open_apply_resync_roundtrip_over_ffi() {
        let id = 201;
        let r = take(unsafe { alula_doc_open(id, c("print('hi')\n").as_ptr()) });
        assert_eq!(r["ok"], true);
        assert_eq!(r["version"], 1);

        let ops = c(r#"[{"type":"insert","offset_utf16":10,"text":"!"}]"#);
        let r = take(unsafe { alula_doc_apply(id, 1, ops.as_ptr()) });
        assert_eq!(r["ok"], true);
        assert_eq!(r["version"], 2);

        let r = take(alula_doc_resync(id));
        assert_eq!(r["ok"], true);
        assert_eq!(r["version"], 2);
        // offset 10 位于 ' 与 ) 之间
        assert_eq!(r["content"], "print('hi'!)\n");
    }

    #[test]
    fn rust_owned_savepoint_roundtrip_over_ffi_keeps_document_version() {
        let id = 92_850;
        let opened = take(unsafe { alula_doc_open(id, c("甲🦊\r\n").as_ptr()) });
        assert_eq!(opened["version"], 1);
        assert_eq!(take(alula_doc_is_dirty(id))["dirty"], false);

        let insert = c(r#"[{"type":"insert","offset_utf16":5,"text":"x"}]"#);
        let changed = take(unsafe { alula_doc_apply(id, 1, insert.as_ptr()) });
        assert_eq!(changed["version"], 2);
        assert_eq!(take(alula_doc_is_dirty(id))["dirty"], true);
        assert_eq!(
            take(unsafe { alula_doc_savepoint_matches(id, c("甲🦊\r\n").as_ptr()) })["matches"],
            true
        );

        let baseline = c("disk 🦊\r\n");
        assert_eq!(
            take(unsafe { alula_doc_set_savepoint(id, baseline.as_ptr()) })["ok"],
            true
        );
        assert_eq!(take(alula_doc_resync(id))["version"], 2);
        assert_eq!(take(alula_doc_is_dirty(id))["dirty"], true);
        assert_eq!(
            take(unsafe { alula_doc_savepoint_matches(id, baseline.as_ptr()) })["matches"],
            true
        );

        assert_eq!(take(alula_doc_mark_saved(id))["ok"], true);
        assert_eq!(take(alula_doc_is_dirty(id))["dirty"], false);
        assert_eq!(take(alula_doc_resync(id))["version"], 2);
        take(alula_doc_close(id));
    }

    #[test]
    fn savepoint_ffi_reports_unknown_document() {
        let id = 92_815;
        assert_eq!(take(alula_doc_is_dirty(id))["error"]["code"], "UnknownDoc");
        assert_eq!(
            take(alula_doc_mark_saved(id))["error"]["code"],
            "UnknownDoc"
        );
        assert_eq!(
            take(unsafe { alula_doc_set_savepoint(id, c("baseline").as_ptr()) })["error"]["code"],
            "UnknownDoc"
        );
        assert_eq!(
            take(unsafe { alula_doc_savepoint_matches(id, c("baseline").as_ptr()) })["error"]
                ["code"],
            "UnknownDoc"
        );
    }

    #[test]
    fn bounded_utf16_range_read_over_ffi_reports_snapshot_and_line_origin() {
        let id = 92_811;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}甲🦊\r\nsecond").as_ptr()) });

        let first = take(alula_doc_read_range(id, 0, 3));
        assert_eq!(first["ok"], true);
        assert_eq!(first["version"], 1);
        assert_eq!(first["totalUtf16Length"], 12);
        assert_eq!(first["lineCount"], 2);
        assert_eq!(first["startUtf16"], 0);
        assert_eq!(first["endUtf16"], 2);
        assert_eq!(first["startLine"], 0);
        assert_eq!(first["startCharacter"], 0);
        assert_eq!(first["text"], "\u{FEFF}甲");

        let emoji = take(alula_doc_read_range(id, 2, 1));
        assert_eq!(emoji["text"], "🦊");
        assert_eq!(emoji["endUtf16"], 4);

        let split_surrogate = take(alula_doc_read_range(id, 3, 1));
        assert_eq!(split_surrogate["ok"], false);
        assert_eq!(split_surrogate["error"]["code"], "InvalidUtf16Offset");

        let oversized = take(alula_doc_read_range(id, 0, 65_537));
        assert_eq!(oversized["ok"], false);
        assert_eq!(oversized["error"]["code"], "ReadRangeTooLarge");

        take(alula_doc_close(id));
    }

    #[test]
    fn line_offset_over_ffi_uses_utf16_and_reports_invalid_line() {
        let id = 92_812;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}a🦊\r\nb\n").as_ptr()) });

        let first = take(alula_doc_line_offset(id, 0));
        assert_eq!(first["offsetUtf16"], 0);
        assert_eq!(first["totalUtf16Length"], 8);
        assert_eq!(first["lineCount"], 3);

        let second = take(alula_doc_line_offset(id, 1));
        assert_eq!(second["offsetUtf16"], 6);
        assert_eq!(second["version"], 1);

        let after_emoji = take(alula_doc_position(id, 4));
        assert_eq!(after_emoji["line"], 0);
        assert_eq!(after_emoji["character"], 4);
        let after_crlf = take(alula_doc_position(id, 6));
        assert_eq!(after_crlf["line"], 1);
        assert_eq!(after_crlf["character"], 0);
        let split_surrogate = take(alula_doc_position(id, 3));
        assert_eq!(split_surrogate["error"]["code"], "InvalidUtf16Offset");

        let third = take(alula_doc_line_offset(id, 2));
        assert_eq!(third["offsetUtf16"], 8);

        let invalid = take(alula_doc_line_offset(id, 3));
        assert_eq!(invalid["ok"], false);
        assert_eq!(invalid["error"]["code"], "InvalidLine");

        take(alula_doc_close(id));
    }

    #[test]
    fn rectangular_selection_over_ffi_returns_bounded_scalar_safe_offsets() {
        let id = 92_819;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}a\n🦊xy\r\nz").as_ptr()) });

        let result = take(alula_doc_column_selections(id, 0, 0, 2, 1, 10));
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(
            result["selections"],
            json!([
                { "line": 2, "baseOffsetUtf16": 9, "extentOffsetUtf16": 10 },
                { "line": 0, "baseOffsetUtf16": 0, "extentOffsetUtf16": 1 },
                { "line": 1, "baseOffsetUtf16": 3, "extentOffsetUtf16": 5 },
            ])
        );

        let too_many = take(alula_doc_column_selections(id, 0, 0, 2, 1, 2));
        assert_eq!(too_many["error"]["code"], "ReadLineCountTooLarge");
        let invalid = take(alula_doc_column_selections(id, 0, 0, 3, 1, 10));
        assert_eq!(invalid["error"]["code"], "InvalidLine");

        take(alula_doc_close(id));
    }

    #[test]
    fn lsp_position_offset_uses_utf16_and_clamps_crlf_and_surrogates() {
        let id = 92_818;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}a🦊\r\nb\n").as_ptr()) });

        let split_pair = take(alula_doc_position_offset(id, 0, 3));
        assert_eq!(split_pair["version"], 1);
        assert_eq!(split_pair["offsetUtf16"], 2);
        assert_eq!(split_pair["character"], 2);

        let end_of_line = take(alula_doc_position_offset(id, 0, 99));
        assert_eq!(end_of_line["offsetUtf16"], 4);
        let second_line = take(alula_doc_position_offset(id, 1, 1));
        assert_eq!(second_line["offsetUtf16"], 7);
        let empty_line = take(alula_doc_position_offset(id, 2, 0));
        assert_eq!(empty_line["offsetUtf16"], 8);

        let invalid = take(alula_doc_position_offset(id, 3, 0));
        assert_eq!(invalid["ok"], false);
        assert_eq!(invalid["error"]["code"], "InvalidLine");
        take(alula_doc_close(id));
    }

    #[test]
    fn word_part_offset_over_ffi_uses_utf16_and_keeps_document_version() {
        let id = 93_041;
        take(unsafe { alula_doc_open(id, c("go🦊ToValue\r\nsnake_case").as_ptr()) });

        let right = take(alula_doc_word_part_offset(id, 0, 1));
        assert_eq!(right["ok"], true);
        assert_eq!(right["version"], 1);
        assert_eq!(right["offsetUtf16"], 6);

        let left = take(alula_doc_word_part_offset(id, 11, 0));
        assert_eq!(left["offsetUtf16"], 6);
        let previous_line = take(alula_doc_word_part_offset(id, 13, 0));
        assert_eq!(previous_line["offsetUtf16"], 11);

        let split_surrogate = take(alula_doc_word_part_offset(id, 3, 0));
        assert_eq!(split_surrogate["error"]["code"], "InvalidUtf16Offset");
        let invalid_direction = take(alula_doc_word_part_offset(id, 0, 2));
        assert_eq!(invalid_direction["error"]["code"], "InvalidArgument");
        assert_eq!(take(alula_doc_resync(id))["version"], 1);
        take(alula_doc_close(id));
    }

    #[test]
    fn word_delete_ranges_over_ffi_are_batched_versioned_and_utf16_safe() {
        let id = 93_043;
        take(unsafe { alula_doc_open(id, c("🦊aa   bb\r\ncc").as_ptr()) });

        let left_offsets = c("[7,11]");
        let left = take(unsafe { alula_doc_delete_word_ranges(id, left_offsets.as_ptr(), 0) });
        assert_eq!(left["ok"], true);
        assert_eq!(left["version"], 1);
        assert_eq!(
            left["ranges"],
            json!([
                { "startUtf16": 4, "endUtf16": 7 },
                { "startUtf16": 9, "endUtf16": 11 },
            ])
        );

        let right_offsets = c("[4]");
        let right = take(unsafe { alula_doc_delete_word_ranges(id, right_offsets.as_ptr(), 1) });
        assert_eq!(right["ranges"][0]["startUtf16"], 4);
        assert_eq!(right["ranges"][0]["endUtf16"], 7);

        let split_surrogate = c("[1]");
        assert_eq!(
            take(unsafe { alula_doc_delete_word_ranges(id, split_surrogate.as_ptr(), 0) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        assert_eq!(
            take(unsafe { alula_doc_delete_word_ranges(id, left_offsets.as_ptr(), 2) })["error"]
                ["code"],
            "InvalidArgument"
        );
        let too_many = c(&json!(vec![0u64; editor_buffer::MAX_WORD_DELETE_CARETS + 1]).to_string());
        assert_eq!(
            take(unsafe { alula_doc_delete_word_ranges(id, too_many.as_ptr(), 0) })["error"]
                ["code"],
            "TooManyCarets"
        );

        take(alula_doc_close(id));
    }

    #[test]
    fn line_delete_ranges_over_ffi_are_batched_versioned_and_utf16_safe() {
        let id = 93_044;
        take(unsafe { alula_doc_open(id, c("🦊a\r\nb").as_ptr()) });

        let right_at_line_end = c("[[3,3]]");
        let right =
            take(unsafe { alula_doc_delete_line_ranges(id, right_at_line_end.as_ptr(), 1) });
        assert_eq!(right["ok"], true);
        assert_eq!(right["version"], 1);
        assert_eq!(right["ranges"], json!([{ "startUtf16": 3, "endUtf16": 5 }]));

        let left_at_next_line = c("[[5,5]]");
        let left = take(unsafe { alula_doc_delete_line_ranges(id, left_at_next_line.as_ptr(), 0) });
        assert_eq!(left["ranges"][0]["startUtf16"], 3);
        assert_eq!(left["ranges"][0]["endUtf16"], 5);

        let split_surrogate = c("[[1,1]]");
        assert_eq!(
            take(unsafe { alula_doc_delete_line_ranges(id, split_surrogate.as_ptr(), 0) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        let reversed = c("[[2,1]]");
        assert_eq!(
            take(unsafe { alula_doc_delete_line_ranges(id, reversed.as_ptr(), 0) })["error"]
                ["code"],
            "InvalidRange"
        );
        assert_eq!(
            take(unsafe { alula_doc_delete_line_ranges(id, right_at_line_end.as_ptr(), 2) })
                ["error"]["code"],
            "InvalidArgument"
        );
        let too_many = c(&json!(vec![
            [0u64, 0u64];
            editor_buffer::MAX_LINE_DELETE_RANGES + 1
        ])
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_delete_line_ranges(id, too_many.as_ptr(), 0) })["error"]
                ["code"],
            "TooManySelections"
        );

        take(alula_doc_close(id));
    }

    #[test]
    fn toggle_line_comment_over_ffi_returns_versioned_utf16_edits() {
        let id = 93_048;
        take(unsafe { alula_doc_open(id, c("🦊a\r\nb").as_ptr()) });

        let request = c(&json!({
            "id": id,
            "selections": [[0, 6]],
            "lineComment": "//",
        })
        .to_string());
        let result = take(unsafe { alula_doc_toggle_line_comment(request.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(result["edits"][0]["startUtf16"], 0);
        assert_eq!(result["edits"][0]["insertedText"], "// ");
        assert_eq!(result["edits"][1]["startUtf16"], 5);

        let split_surrogate =
            c(&json!({ "id": id, "selections": [[1, 1]], "lineComment": "//" }).to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_line_comment(split_surrogate.as_ptr()) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        let invalid_token =
            c(&json!({ "id": id, "selections": [[0, 0]], "lineComment": "// " }).to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_line_comment(invalid_token.as_ptr()) })["error"]["code"],
            "InvalidToken"
        );
        let too_many = c(&json!({
            "id": id,
            "selections": vec![[0u64, 0u64]; editor_buffer::MAX_LINE_COMMENT_SELECTIONS + 1],
            "lineComment": "//",
        })
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_line_comment(too_many.as_ptr()) })["error"]["code"],
            "TooManySelections"
        );
        take(alula_doc_close(id));
    }

    #[test]
    fn toggle_block_comment_over_ffi_returns_versioned_edits_and_selection_mapping() {
        let id = 93_049;
        take(unsafe { alula_doc_open(id, c("let value = 42;").as_ptr()) });
        let request = c(&json!({
            "id": id,
            "selections": [[4, 9]],
            "startToken": "/*",
            "endToken": "*/",
            "insertSpace": true,
        })
        .to_string());
        let result = take(unsafe { alula_doc_toggle_block_comment(request.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(result["edits"].as_array().unwrap().len(), 2);
        assert_eq!(result["edits"][0]["insertedText"], "/* ");
        assert_eq!(result["edits"][1]["insertedText"], " */");
        assert_eq!(result["selections"][0]["startUtf16"], 7);
        assert_eq!(result["selections"][0]["endUtf16"], 12);

        let emoji_id = 93_050;
        take(unsafe { alula_doc_open(emoji_id, c("🦊a").as_ptr()) });
        let split_surrogate = c(&json!({
            "id": emoji_id,
            "selections": [[1, 1]],
            "startToken": "/*",
            "endToken": "*/",
            "insertSpace": true,
        })
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_block_comment(split_surrogate.as_ptr()) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        let invalid_token = c(&json!({
            "id": id,
            "selections": [[0, 0]],
            "startToken": "/* ",
            "endToken": "*/",
            "insertSpace": true,
        })
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_block_comment(invalid_token.as_ptr()) })["error"]
                ["code"],
            "InvalidToken"
        );
        let too_many = c(&json!({
            "id": id,
            "selections": vec![
                [0u64, 0u64];
                editor_buffer::MAX_BLOCK_COMMENT_SELECTIONS + 1
            ],
            "startToken": "/*",
            "endToken": "*/",
            "insertSpace": true,
        })
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_toggle_block_comment(too_many.as_ptr()) })["error"]["code"],
            "TooManySelections"
        );
        take(alula_doc_close(emoji_id));
        take(alula_doc_close(id));
    }

    #[test]
    fn trim_trailing_whitespace_over_ffi_returns_versioned_utf16_ranges() {
        let id = 93_051;
        take(unsafe { alula_doc_open(id, c("🦊x \t\r\n\t").as_ptr()) });

        let result = take(alula_doc_trim_trailing_whitespace(id));
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(
            result["edits"],
            json!([
                { "startUtf16": 3, "endUtf16": 5 },
                { "startUtf16": 7, "endUtf16": 8 },
            ])
        );
        assert_eq!(
            take(alula_doc_trim_trailing_whitespace(id + 1))["error"]["code"],
            "UnknownDoc"
        );

        take(alula_doc_close(id));
    }

    #[test]
    fn indentation_conversion_over_ffi_returns_versioned_utf16_edits() {
        let id = 93_053;
        take(unsafe { alula_doc_open(id, c("😀\r\n    value").as_ptr()) });

        let result = take(alula_doc_convert_indentation(id, 0, 4));
        assert_eq!(result["ok"], true);
        assert_eq!(result["plan"]["version"], 1);
        assert_eq!(result["plan"]["insertSpaces"], false);
        assert_eq!(result["plan"]["tabSize"], 4);
        assert_eq!(
            result["plan"]["edits"],
            json!([{
                "startUtf16": 4,
                "endUtf16": 8,
                "removedText": "    ",
                "insertedText": "\t"
            }])
        );
        assert_eq!(
            take(alula_doc_convert_indentation(id + 1, 1, 4))["error"]["code"],
            "UnknownDoc"
        );
        assert_eq!(
            take(alula_doc_convert_indentation(id, 2, 4))["error"]["code"],
            "InvalidArgument"
        );
        let wide = take(alula_doc_convert_indentation(id, 1, 100));
        assert_eq!(wide["ok"], true);
        assert_eq!(wide["plan"]["tabSize"], 100);
        assert_eq!(wide["plan"]["edits"], json!([]));
        assert_eq!(
            take(alula_doc_convert_indentation(id, 1, 101))["error"]["code"],
            "InvalidArgument"
        );

        take(alula_doc_close(id));
    }

    #[test]
    fn transpose_ranges_over_ffi_are_versioned_and_utf16_safe() {
        let id = 93_046;
        take(unsafe { alula_doc_open(id, c("🦊a").as_ptr()) });

        let offsets = c("[2,0]");
        let result = take(unsafe { alula_doc_transpose_ranges(id, offsets.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(result["plans"][0]["startUtf16"], 0);
        assert_eq!(result["plans"][0]["endUtf16"], 3);
        assert_eq!(result["plans"][0]["removedText"], "🦊a");
        assert_eq!(result["plans"][0]["insertedText"], "a🦊");
        assert_eq!(result["plans"][1], serde_json::Value::Null);

        let split_surrogate = c("[1]");
        assert_eq!(
            take(unsafe { alula_doc_transpose_ranges(id, split_surrogate.as_ptr()) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        let too_many = c(&json!(vec![0u64; editor_buffer::MAX_TRANSPOSE_CARETS + 1]).to_string());
        assert_eq!(
            take(unsafe { alula_doc_transpose_ranges(id, too_many.as_ptr()) })["error"]["code"],
            "TooManyCarets"
        );

        take(alula_doc_close(id));

        let nul_id = 93_047;
        take(unsafe { alula_doc_open(nul_id, c("a").as_ptr()) });
        let insert_nul = c(r#"[{"type":"insert","offset_utf16":0,"text":"\u0000"}]"#);
        take(unsafe { alula_doc_apply(nul_id, 1, insert_nul.as_ptr()) });
        let after_nul = c("[1]");
        let nul_result = take(unsafe { alula_doc_transpose_ranges(nul_id, after_nul.as_ptr()) });
        assert_eq!(nul_result["plans"][0]["removedText"], "\0a");
        assert_eq!(nul_result["plans"][0]["insertedText"], "a\0");
        take(alula_doc_close(nul_id));
    }

    #[test]
    fn overtype_paste_ranges_over_ffi_are_batched_versioned_and_utf16_safe() {
        let id = 93_045;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}a🦊z\r\nq").as_ptr()) });

        let requests = c("[[2,2,3],[2,4,1],[7,7,2]]");
        let result = take(unsafe { alula_doc_overtype_paste_ranges(id, requests.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(result["version"], 1);
        assert_eq!(
            result["ranges"],
            json!([
                { "startUtf16": 2, "endUtf16": 5 },
                { "startUtf16": 2, "endUtf16": 4 },
                { "startUtf16": 7, "endUtf16": 8 },
            ])
        );

        let split_surrogate = c("[[3,3,1]]");
        assert_eq!(
            take(unsafe { alula_doc_overtype_paste_ranges(id, split_surrogate.as_ptr()) })["error"]
                ["code"],
            "InvalidUtf16Offset"
        );
        let reversed = c("[[2,1,1]]");
        assert_eq!(
            take(unsafe { alula_doc_overtype_paste_ranges(id, reversed.as_ptr()) })["error"]
                ["code"],
            "InvalidRange"
        );
        let too_many = c(&json!(vec![
            [0u64, 0u64, 1u64];
            editor_buffer::MAX_OVERTYPE_PASTE_RANGES + 1
        ])
        .to_string());
        assert_eq!(
            take(unsafe { alula_doc_overtype_paste_ranges(id, too_many.as_ptr()) })["error"]
                ["code"],
            "TooManySelections"
        );

        take(alula_doc_close(id));
    }

    #[test]
    fn line_boundary_over_ffi_reports_smart_home_and_line_end_targets() {
        let id = 93_042;
        take(unsafe { alula_doc_open(id, c("\t 🦊value\r\nnext").as_ptr()) });

        let boundary = take(alula_doc_line_boundary(id, 5));
        assert_eq!(boundary["ok"], true);
        assert_eq!(boundary["version"], 1);
        assert_eq!(boundary["line"], 0);
        assert_eq!(boundary["startUtf16"], 0);
        assert_eq!(boundary["firstNonWhitespaceUtf16"], 2);
        assert_eq!(boundary["endUtf16"], 9);

        let next_line = take(alula_doc_line_boundary(id, 12));
        assert_eq!(next_line["line"], 1);
        assert_eq!(next_line["startUtf16"], 11);
        assert_eq!(next_line["endUtf16"], 15);

        let split_surrogate = take(alula_doc_line_boundary(id, 3));
        assert_eq!(split_surrogate["ok"], false);
        assert_eq!(split_surrogate["error"]["code"], "InvalidUtf16Offset");
        take(alula_doc_close(id));
    }

    #[test]
    fn bounded_line_windows_over_ffi_share_a_rust_snapshot() {
        let id = 92_813;
        take(unsafe { alula_doc_open(id, c("\u{FEFF}a🦊\r\nsecond\n").as_ptr()) });

        let page = take(alula_doc_read_lines(id, 0, 3, 0, 8, 24));
        assert_eq!(page["ok"], true);
        assert_eq!(page["version"], 1);
        assert_eq!(page["totalUtf16Length"], 13);
        assert_eq!(page["lineCount"], 3);
        assert_eq!(page["firstLine"], 0);
        assert_eq!(page["lines"][0]["text"], "\u{FEFF}a🦊");
        assert_eq!(page["lines"][0]["startUtf16"], 0);
        assert_eq!(page["lines"][0]["endUtf16"], 4);
        assert_eq!(page["lines"][1]["text"], "second");
        assert_eq!(page["lines"][1]["startUtf16"], 6);
        assert_eq!(page["lines"][1]["endUtf16"], 12);
        assert_eq!(page["lines"][2]["text"], "");

        let long_line_id = id + 1;
        take(unsafe {
            alula_doc_open(
                long_line_id,
                c(&format!("{}🦊tail", "x".repeat(90_000))).as_ptr(),
            )
        });
        let horizontal = take(alula_doc_read_lines(
            long_line_id,
            0,
            1,
            90_000,
            2_048,
            2_048,
        ));
        assert_eq!(horizontal["lines"][0]["text"], "🦊tail");
        assert_eq!(horizontal["lines"][0]["startUtf16"], 90_000);

        let invalid_window = take(alula_doc_read_lines(id, 0, 2, 0, 8, 15));
        assert_eq!(invalid_window["ok"], false);
        assert_eq!(invalid_window["error"]["code"], "InvalidLineWindow");
        let invalid_count = take(alula_doc_read_lines(id, 0, 257, 0, 2, 514));
        assert_eq!(invalid_count["ok"], false);
        assert_eq!(invalid_count["error"]["code"], "ReadLineCountTooLarge");

        take(alula_doc_close(id));
        take(alula_doc_close(long_line_id));
    }

    #[test]
    fn minimap_sample_over_ffi_is_versioned_and_bounded() {
        let id = 92_840;
        let content = (0..1_000)
            .map(|line| format!("line-{line}-{}", "x".repeat(100)))
            .collect::<Vec<_>>()
            .join("\n");
        take(unsafe { alula_doc_open(id, c(&content).as_ptr()) });

        let sample = take(alula_doc_minimap_sample(id));
        assert_eq!(sample["ok"], true);
        assert_eq!(sample["version"], 1);
        assert_eq!(sample["lineCount"], 1_000);
        assert_eq!(sample["lines"].as_array().unwrap().len(), 512);
        assert_eq!(sample["lines"][0]["line"], 0);
        assert_eq!(sample["lines"][511]["line"], 999);
        assert_eq!(sample["lines"][0]["startUtf16"], 0);
        assert_eq!(
            sample["lines"][511]["startUtf16"],
            content[..content.rfind('\n').unwrap() + 1]
                .encode_utf16()
                .count()
        );
        assert!(sample["lines"]
            .as_array()
            .unwrap()
            .iter()
            .all(|line| { line["text"].as_str().unwrap().encode_utf16().count() <= 48 }));

        let unknown = take(alula_doc_minimap_sample(id + 1));
        assert_eq!(unknown["error"]["code"], "UnknownDoc");
        take(alula_doc_close(id));
    }

    #[test]
    fn version_mismatch_over_ffi() {
        let id = 202;
        take(unsafe { alula_doc_open(id, c("x").as_ptr()) });
        let ops = c("[]");
        let r = take(unsafe { alula_doc_apply(id, 42, ops.as_ptr()) });
        assert_eq!(r["ok"], false);
        assert_eq!(r["error"]["code"], "VersionMismatch");
        assert_eq!(r["error"]["detail"]["current"], 1);
    }

    #[test]
    fn workspace_edit_transaction_over_ffi_is_atomic() {
        let first = 92_001;
        let second = 92_002;
        take(unsafe { alula_doc_open(first, c("alpha").as_ptr()) });
        take(unsafe { alula_doc_open(second, c("beta").as_ptr()) });

        let success = c(r#"[
                {"id":92001,"base_version":1,"ops":[{"type":"insert","offset_utf16":5,"text":"!"}]},
                {"id":92002,"base_version":1,"ops":[{"type":"insert","offset_utf16":0,"text":"new "}]}
            ]"#);
        let result = take(unsafe { alula_workspace_edit_transaction(success.as_ptr()) });
        assert_eq!(result["ok"], true);
        assert_eq!(
            result["versions"],
            json!([
                {"id": first, "version": 2},
                {"id": second, "version": 2},
            ])
        );
        assert_eq!(take(alula_doc_resync(first))["content"], "alpha!");
        assert_eq!(take(alula_doc_resync(second))["content"], "new beta");

        let stale = c(r#"[
                {"id":92001,"base_version":2,"ops":[{"type":"insert","offset_utf16":0,"text":"changed "}]},
                {"id":92002,"base_version":1,"ops":[{"type":"insert","offset_utf16":0,"text":"changed "}]}
            ]"#);
        let result = take(unsafe { alula_workspace_edit_transaction(stale.as_ptr()) });
        assert_eq!(result["ok"], false);
        assert_eq!(result["error"]["code"], "VersionMismatch");
        assert_eq!(take(alula_doc_resync(first))["content"], "alpha!");
        assert_eq!(take(alula_doc_resync(second))["content"], "new beta");

        take(alula_doc_close(first));
        take(alula_doc_close(second));
    }

    #[test]
    fn syntax_view_matches_the_same_scopes_past_the_full_document_budget() {
        let small_id = 3986;
        let large_id = 3987;
        let comment = "/* 🦀👩‍💻 e\u{301}\r\n";
        let body = "comment body\r\n*/\r\n{\"answer\": true}\r\n";
        let small = format!("\u{feff}{comment}{body}");
        let padding = "long comment continuation line\r\n".repeat(2_500);
        let large = format!("\u{feff}{comment}{padding}{body}{padding}");
        take(unsafe { alula_doc_open(small_id, c(&small).as_ptr()) });
        take(unsafe { alula_doc_open(large_id, c(&large).as_ptr()) });
        let start = "\u{feff}".encode_utf16().count() + comment.encode_utf16().count();
        let len = body.encode_utf16().count();
        let request = |id, version, language: &str, start: usize, end: usize| {
            take(unsafe {
                alula_syntax_for_view(id, version, c(language).as_ptr(), start as u32, end as u32)
            })
        };
        let expected = request(small_id, 1, "jsonc", start, start + len);
        let delta = padding.encode_utf16().count();
        assert!(delta > editor_lang::MAX_TEXTMATE_UTF16);
        let offset = start + delta;
        let mut actual = request(large_id, 1, "jsonc", offset, offset + len);
        let reference: serde_json::Value =
            serde_json::from_str(include_str!("../tests/fixtures/parity-lng-02-paint.json"))
                .unwrap();
        assert_eq!(reference["start"], offset);
        assert_eq!(reference["end"], offset + len);
        let tokens = actual["tokens"].as_array_mut().unwrap();
        let full_scopes: Vec<_> = tokens
            .iter()
            .map(|token| json!([token["start_utf16"], token["end_utf16"], token["scopes"]]))
            .collect();
        assert_eq!(json!(full_scopes), reference["tokens"]);
        assert!(tokens.len() > 5);
        for token in tokens {
            for key in ["start_utf16", "end_utf16"] {
                token[key] = json!(token[key].as_u64().unwrap() - delta as u64);
            }
        }
        assert_eq!(actual, expected);
        assert_eq!(
            expected["tokens"][0]["scopes"][1],
            "comment.block.json.comments"
        );
        assert_eq!(
            request(large_id, 1, "plaintext", offset, offset + len)["tokens"],
            json!([])
        );
        assert_eq!(
            request(large_id, 0, "jsonc", offset, offset + len)["error"]["code"],
            "StaleSyntaxView"
        );
        take(alula_doc_close(large_id));
        take(alula_doc_close(small_id));
    }

    #[test]
    fn syntax_tokens_over_ffi() {
        let id = 203;
        let source = "\u{feff}// 🦀\r\nfn main() { let s = \"😀\"; }\r\n";
        take(unsafe { alula_doc_open(id, c(source).as_ptr()) });
        take(unsafe { alula_doc_set_uri(id, c("file:///m.rs").as_ptr()) });
        let result = take(alula_syntax(id));
        let snapshot = take(alula_doc_resync(id));
        assert_eq!(result["version"], snapshot["version"]);
        assert_eq!(snapshot["content"], source);
        let tokens = result["tokens"].as_array().unwrap();
        for (term, scopes) in [
            (
                "main",
                json!([
                    "source.rust",
                    "meta.function.definition.rust",
                    "entity.name.function.rust"
                ]),
            ),
            (
                "let",
                json!(["source.rust", "keyword.other.rust", "storage.type.rust"]),
            ),
            ("😀", json!(["source.rust", "string.quoted.double.rust"])),
        ] {
            let byte = source.find(term).unwrap();
            let start = source[..byte].encode_utf16().count();
            let end = start + term.encode_utf16().count();
            let token = tokens
                .iter()
                .find(|token| token["start_utf16"] == start)
                .unwrap();
            assert_eq!(token["end_utf16"], end);
            assert_eq!(token["kind"], "textmate");
            assert_eq!(token["scopes"], scopes);
        }
        assert_eq!(take(alula_symbols(id))["symbols"][0]["name"], "main");
        take(alula_doc_close(id));
    }

    #[test]
    fn textmate_degradation_allows_edit_save_and_switching_documents() {
        let jsonc = 92045;
        let rust = 92046;
        let long_line = "x".repeat(20_001);
        let source = format!("\u{feff}/*\r\n{long_line}\r\n*/\r\n{{\"key\":true}}\r\n");
        take(unsafe { alula_doc_open(jsonc, c(&source).as_ptr()) });
        take(unsafe { alula_doc_set_uri(jsonc, c("file:///m.jsonc").as_ptr()) });
        let first = take(alula_syntax(jsonc));
        let tokens = first["tokens"].as_array().unwrap();
        assert!(!tokens.is_empty());
        assert!(tokens.iter().all(|token| {
            let start = token["start_utf16"].as_u64().unwrap() as usize;
            !(5..5 + long_line.len()).contains(&start)
        }));

        take(unsafe { alula_doc_open(rust, c("fn sibling() {}").as_ptr()) });
        take(unsafe { alula_doc_set_uri(rust, c("file:///n.rs").as_ptr()) });
        assert_eq!(
            take(alula_syntax(rust))["tokens"][0]["scopes"][0],
            "source.rust"
        );
        assert_eq!(take(alula_syntax(jsonc)), first);

        let edit = c(r#"[{"type":"insert","offset_utf16":1,"text":"// 🦀\r\n"}]"#);
        assert_eq!(
            take(unsafe { alula_doc_apply(jsonc, 1, edit.as_ptr()) })["version"],
            2
        );
        let document = take(alula_syntax(jsonc));
        assert_eq!(document["version"], 2);
        assert_eq!(document["tokens"][0]["scopes"][0], "source.json.comments");

        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("m.jsonc");
        let ffi_path = c(path.to_str().unwrap());
        assert_eq!(
            take(unsafe { alula_doc_save_file(jsonc, ffi_path.as_ptr(), 2) })["ok"],
            true
        );
        let expected = source.replacen('\u{feff}', "\u{feff}// 🦀\r\n", 1);
        assert_eq!(std::fs::read(path).unwrap(), expected.as_bytes());
        take(alula_doc_close(jsonc));
        take(alula_doc_close(rust));

        take(unsafe { alula_doc_open(jsonc, c("false").as_ptr()) });
        take(unsafe { alula_doc_set_uri(jsonc, c("file:///m.jsonc").as_ptr()) });
        let reopened = take(alula_syntax(jsonc));
        assert_eq!(reopened["version"], 1);
        assert_eq!(reopened["tokens"][0]["end_utf16"], 5);
        take(alula_doc_close(jsonc));
    }

    #[test]
    fn lsp_gated_ffi_returns_no_lsp_without_start() {
        let id = 204;
        take(unsafe { alula_doc_open(id, c("fn x() {}\n").as_ptr()) });
        take(unsafe { alula_doc_set_uri(id, c("file:///n.rs").as_ptr()) });
        let r = take(alula_diagnostics(id));
        assert_eq!(r["error"]["code"], "NoLsp");
        let r = take(alula_completion(id, 0, 1000));
        assert_eq!(r["error"]["code"], "NoLsp");
    }

    #[test]
    fn null_pointer_yields_invalid_argument() {
        let r = take(unsafe { alula_doc_open(205, std::ptr::null()) });
        assert_eq!(r["ok"], false);
        assert_eq!(r["error"]["code"], "InvalidArgument");
    }

    #[test]
    fn close_and_resync_unknown_doc() {
        let r = take(alula_doc_close(206));
        assert_eq!(r["ok"], true);
        assert_eq!(r["removed"], false);

        let r = take(alula_doc_resync(206));
        assert_eq!(r["ok"], false);
        assert_eq!(r["error"]["code"], "UnknownDoc");
    }
}
