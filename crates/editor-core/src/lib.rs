//! Alula Code 的核心组装层：文档注册表 + 增量同步协议（见 docs/02-关键技术设计 §2）。
//!
//! 协议要点：
//! - 每个文档带单调递增版本号；Dart 侧提交操作时必须携带其基于的版本号；
//! - 版本不符即拒绝（VersionMismatch），Dart 侧应 resync 重建；
//! - 所有 offset 为 UTF-16 口径（换算见 editor-buffer）。

use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex, OnceLock};

use editor_buffer::{
    BufferError, LineDeleteDirection, TextBlockCommentPlan, TextBuffer, TextColumnSelection,
    TextDeleteRange, TextLineBoundary, TextLineCommentPlan, TextLineOffset, TextLinesRead,
    TextMinimapSample, TextOp, TextRangeRead, TextTransposePlan, TextTrimTrailingWhitespacePlan,
    WordDeleteDirection, WordPartDirection,
};
use editor_lang::{SyntaxEngine, TextMateDocument, TextMateStop};
use editor_lsp::{normalize_uri, LspServer};

pub mod ffi;
mod file_links;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ApplyError {
    UnknownDoc,
    VersionMismatch { current: u64 },
    Buffer(BufferError),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WorkspaceEditError {
    Empty,
    DuplicateDocument { id: u64 },
    UnknownDocument { id: u64 },
    VersionMismatch { id: u64, current: u64 },
    Buffer { id: u64, source: BufferError },
}

impl std::fmt::Display for WorkspaceEditError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            WorkspaceEditError::Empty => write!(f, "workspace edit has no documents"),
            WorkspaceEditError::DuplicateDocument { id } => {
                write!(f, "workspace edit repeats document {id}")
            }
            WorkspaceEditError::UnknownDocument { id } => {
                write!(f, "workspace edit references unknown document {id}")
            }
            WorkspaceEditError::VersionMismatch { id, current } => {
                write!(
                    f,
                    "document {id} version mismatch; current version is {current}"
                )
            }
            WorkspaceEditError::Buffer { id, source } => {
                write!(f, "document {id} has an invalid edit range: {source}")
            }
        }
    }
}

impl std::error::Error for WorkspaceEditError {}

impl std::fmt::Display for ApplyError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ApplyError::UnknownDoc => write!(f, "unknown doc id"),
            ApplyError::VersionMismatch { current } => {
                write!(f, "version mismatch, current version is {current}")
            }
            ApplyError::Buffer(e) => write!(f, "buffer error: {e}"),
        }
    }
}

impl std::error::Error for ApplyError {}

impl From<BufferError> for ApplyError {
    fn from(e: BufferError) -> Self {
        ApplyError::Buffer(e)
    }
}

/// 文档注册表：MVP 阶段内存态；journal/原子保存由后续的 editor-doc 承接。
pub struct DocRegistry {
    docs: HashMap<u64, TextBuffer>,
    additional_views: HashMap<u64, usize>,
    textmate: TextMateCache,
    uris: HashMap<u64, String>,
    lsp: HashMap<u64, Arc<LspServer>>,
    language_generations: HashMap<u64, u64>,
    next_language_generation: u64,
}

impl DocRegistry {
    pub fn new() -> Self {
        DocRegistry {
            docs: HashMap::new(),
            additional_views: HashMap::new(),
            textmate: TextMateCache::default(),
            uris: HashMap::new(),
            lsp: HashMap::new(),
            language_generations: HashMap::new(),
            next_language_generation: 1,
        }
    }

    pub fn open(&mut self, id: u64, content: &str) -> u64 {
        self.textmate.release(id);
        let buf = TextBuffer::open(content);
        let version = buf.version();
        self.docs.insert(id, buf);
        self.advance_language_generation(id);
        version
    }

    /// Validate the entire batch before replacing authoritative text, then
    /// send the same ordered operations to an attached language service.
    pub fn apply(&mut self, id: u64, base_version: u64, ops: &[TextOp]) -> Result<u64, ApplyError> {
        let buf = self.docs.get_mut(&id).ok_or(ApplyError::UnknownDoc)?;
        let current = buf.version();
        if current != base_version {
            return Err(ApplyError::VersionMismatch { current });
        }
        let mut candidate = buf.clone();
        candidate.apply_ops(ops)?;
        let version = candidate.version();
        *buf = candidate;
        if let (Some(uri), Some(lsp)) = (self.uris.get(&id), self.lsp.get(&id)) {
            // Language service failures must leave committed editor text intact.
            let _ = lsp.did_change_document(uri, base_version, buf, ops);
        }
        Ok(version)
    }

    /// Validate and stage every document edit on a clone before changing the live registry.
    /// A version, document, or range failure therefore leaves all live documents untouched.
    pub fn apply_workspace_edit(
        &mut self,
        edits: &[(u64, u64, Vec<TextOp>)],
    ) -> Result<Vec<(u64, u64)>, WorkspaceEditError> {
        if edits.is_empty() {
            return Err(WorkspaceEditError::Empty);
        }

        let mut seen = HashSet::with_capacity(edits.len());
        let mut staged = Vec::with_capacity(edits.len());
        for (id, base_version, ops) in edits {
            if !seen.insert(*id) {
                return Err(WorkspaceEditError::DuplicateDocument { id: *id });
            }
            let current = self
                .docs
                .get(id)
                .ok_or(WorkspaceEditError::UnknownDocument { id: *id })?;
            if current.version() != *base_version {
                return Err(WorkspaceEditError::VersionMismatch {
                    id: *id,
                    current: current.version(),
                });
            }
            let mut candidate = current.clone();
            candidate
                .apply_ops(ops)
                .map_err(|source| WorkspaceEditError::Buffer { id: *id, source })?;
            staged.push((*id, candidate));
        }

        let mut versions = Vec::with_capacity(staged.len());
        for (id, candidate) in staged {
            versions.push((id, candidate.version()));
            self.docs.insert(id, candidate);
        }

        for (id, before, ops) in edits {
            if let (Some(uri), Some(lsp), Some(buffer)) =
                (self.uris.get(id), self.lsp.get(id), self.docs.get(id))
            {
                let _ = lsp.did_change_document(uri, *before, buffer, ops);
            }
        }

        Ok(versions)
    }

    pub fn content(&self, id: u64) -> Option<(u64, String)> {
        self.docs.get(&id).map(|b| (b.version(), b.text()))
    }

    pub fn text_of(&self, id: u64) -> Option<String> {
        self.docs.get(&id).map(|b| b.text())
    }

    pub fn mark_saved(&mut self, id: u64) -> bool {
        let Some(buffer) = self.docs.get_mut(&id) else {
            return false;
        };
        buffer.mark_saved();
        true
    }

    pub fn set_savepoint_text(&mut self, id: u64, text: &str) -> bool {
        let Some(buffer) = self.docs.get_mut(&id) else {
            return false;
        };
        buffer.set_savepoint_text(text);
        true
    }

    pub fn is_dirty(&self, id: u64) -> Option<bool> {
        self.docs.get(&id).map(TextBuffer::is_dirty)
    }

    pub fn savepoint_matches_text(&self, id: u64, text: &str) -> Option<bool> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.savepoint_matches_text(text))
    }

    /// Read a bounded UTF-16 range from the Rust-authoritative document.
    pub fn read_range(
        &self,
        id: u64,
        start_utf16: usize,
        max_len_utf16: usize,
    ) -> Option<Result<TextRangeRead, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.read_range_utf16(start_utf16, max_len_utf16))
    }

    /// Resolve a zero-based line to its UTF-16 offset in a registered document.
    pub fn line_offset_utf16(
        &self,
        id: u64,
        line: usize,
    ) -> Option<Result<TextLineOffset, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.line_offset_utf16(line))
    }

    /// Resolve Home/End boundaries for the line containing an absolute offset.
    pub fn line_boundary_utf16(
        &self,
        id: u64,
        offset_utf16: usize,
    ) -> Option<Result<TextLineBoundary, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.line_boundary_utf16(offset_utf16))
    }

    /// Resolve a bounded rectangular selection using document-wide UTF-16
    /// line/column coordinates.
    pub fn column_selections_utf16(
        &self,
        id: u64,
        anchor_line: usize,
        anchor_column_utf16: usize,
        active_line: usize,
        active_column_utf16: usize,
        max_selections: usize,
    ) -> Option<Result<Vec<TextColumnSelection>, BufferError>> {
        self.docs.get(&id).map(|buffer| {
            buffer.column_selections_utf16(
                anchor_line,
                anchor_column_utf16,
                active_line,
                active_column_utf16,
                max_selections,
            )
        })
    }

    /// Move a Rust-owned document cursor by one word part.
    pub fn word_part_offset_utf16(
        &self,
        id: u64,
        offset_utf16: usize,
        direction: WordPartDirection,
    ) -> Option<Result<usize, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.word_part_offset_utf16(offset_utf16, direction))
    }

    /// Resolve a bounded batch of delete-word ranges against one document version.
    pub fn word_delete_ranges_utf16(
        &self,
        id: u64,
        offsets_utf16: &[usize],
        direction: WordDeleteDirection,
    ) -> Option<Result<Vec<editor_buffer::TextDeleteRange>, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.word_delete_ranges_utf16(offsets_utf16, direction))
    }

    /// Resolve a bounded batch of line-boundary delete ranges against one document version.
    pub fn line_delete_ranges_utf16(
        &self,
        id: u64,
        selections_utf16: &[(usize, usize)],
        direction: LineDeleteDirection,
    ) -> Option<Result<Vec<TextDeleteRange>, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.line_delete_ranges_utf16(selections_utf16, direction))
    }

    /// Resolve a bounded Code-OSS toggle-line-comment plan against one document snapshot.
    pub fn toggle_line_comment_utf16(
        &self,
        id: u64,
        selections_utf16: &[(usize, usize)],
        line_comment: &str,
    ) -> Option<Result<TextLineCommentPlan, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.toggle_line_comment_utf16(selections_utf16, line_comment))
    }

    pub fn toggle_configured_line_comment_utf16(
        &self,
        id: u64,
        selections_utf16: &[(usize, usize)],
        line_comment: &str,
        no_indent: bool,
    ) -> Option<Result<TextLineCommentPlan, BufferError>> {
        self.docs.get(&id).map(|buffer| {
            buffer.toggle_configured_line_comment_utf16(selections_utf16, line_comment, no_indent)
        })
    }

    /// Resolve a bounded Code-OSS toggle-block-comment plan against one document snapshot.
    pub fn toggle_block_comment_utf16(
        &self,
        id: u64,
        selections_utf16: &[(usize, usize)],
        start_token: &str,
        end_token: &str,
        insert_space: bool,
    ) -> Option<Result<TextBlockCommentPlan, BufferError>> {
        self.docs.get(&id).map(|buffer| {
            buffer.toggle_block_comment_utf16(
                selections_utf16,
                start_token,
                end_token,
                insert_space,
            )
        })
    }

    /// Resolve all trailing-whitespace ranges against one bounded document snapshot.
    pub fn trim_trailing_whitespace_utf16(
        &self,
        id: u64,
    ) -> Option<Result<TextTrimTrailingWhitespacePlan, BufferError>> {
        self.docs
            .get(&id)
            .map(TextBuffer::trim_trailing_whitespace_utf16)
    }

    /// Resolve a bounded full-document indentation conversion from one Rope snapshot.
    pub fn convert_indentation_utf16(
        &self,
        id: u64,
        insert_spaces: bool,
        tab_size: usize,
    ) -> Option<Result<editor_buffer::TextIndentationPlan, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.convert_indentation_utf16(insert_spaces, tab_size))
    }

    /// Resolve a bounded batch of Code-OSS transpose plans against one document version.
    pub fn transpose_ranges_utf16(
        &self,
        id: u64,
        offsets_utf16: &[usize],
    ) -> Option<Result<Vec<Option<TextTransposePlan>>, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.transpose_ranges_utf16(offsets_utf16))
    }

    /// Resolve a bounded batch of overtype-paste replacement ranges against
    /// one immutable Rust document snapshot.
    pub fn overtype_paste_ranges_utf16(
        &self,
        id: u64,
        selections_utf16: &[(usize, usize, usize)],
    ) -> Option<Result<Vec<editor_buffer::TextDeleteRange>, BufferError>> {
        self.docs
            .get(&id)
            .map(|buffer| buffer.overtype_paste_ranges_utf16(selections_utf16))
    }

    /// Read a bounded page of line windows from a registered Rust document.
    pub fn read_lines(
        &self,
        id: u64,
        first_line: usize,
        max_lines: usize,
        horizontal_start_utf16: usize,
        max_line_utf16: usize,
        max_total_utf16: usize,
    ) -> Option<Result<TextLinesRead, BufferError>> {
        self.docs.get(&id).map(|buffer| {
            buffer.read_lines_utf16(
                first_line,
                max_lines,
                horizontal_start_utf16,
                max_line_utf16,
                max_total_utf16,
            )
        })
    }

    /// Read an evenly sampled, bounded overview of one Rust-owned document.
    pub fn minimap_sample(&self, id: u64) -> Option<TextMinimapSample> {
        self.docs.get(&id).map(TextBuffer::minimap_sample)
    }

    pub fn version_of(&self, id: u64) -> Option<u64> {
        self.docs.get(&id).map(|b| b.version())
    }

    /// UTF-16 offset → LSP 行列（0 基）。
    pub fn line_col(&self, id: u64, offset_utf16: usize) -> Option<(u64, u64)> {
        self.docs.get(&id)?.line_col_utf16(offset_utf16)
    }

    pub fn set_uri(&mut self, id: u64, uri: String) -> bool {
        if !self.docs.contains_key(&id) {
            return false;
        }
        if self
            .uris
            .get(&id)
            .is_none_or(|previous| normalize_uri(previous) != normalize_uri(&uri))
        {
            if let (Some(previous), Some(server)) = (self.uris.get(&id), self.lsp.get(&id)) {
                let _ = server.did_close(previous);
            }
            self.advance_language_generation(id);
        }
        self.uris.insert(id, uri);
        true
    }

    pub fn uri_of(&self, id: u64) -> Option<String> {
        self.uris.get(&id).cloned()
    }

    pub fn attach_lsp(&mut self, id: u64, server: Arc<LspServer>) -> bool {
        if !self.docs.contains_key(&id) {
            return false;
        }
        if self
            .lsp
            .get(&id)
            .is_some_and(|old| Arc::ptr_eq(old, &server))
        {
            return true;
        }
        self.detach_lsp(id);
        self.lsp.insert(id, server);
        self.advance_language_generation(id);
        true
    }

    pub(crate) fn language_generation(&self, id: u64) -> Option<u64> {
        self.language_generations.get(&id).copied()
    }

    pub(crate) fn advance_language_generation(&mut self, id: u64) {
        if self.lsp.contains_key(&id) {
            self.language_generations
                .insert(id, self.next_language_generation);
            self.next_language_generation += 1;
        }
    }

    pub fn detach_lsp(&mut self, id: u64) -> bool {
        let Some(server) = self.lsp.remove(&id) else {
            return false;
        };
        self.language_generations.remove(&id);
        if let Some(uri) = self.uris.get(&id) {
            let _ = server.did_close(uri);
        }
        true
    }

    pub(crate) fn text_buffer(&self, id: u64) -> Option<&TextBuffer> {
        self.docs.get(&id)
    }

    pub fn lsp_of(&self, id: u64) -> Option<Arc<LspServer>> {
        self.lsp.get(&id).cloned()
    }

    /// Detach every document using this workspace server and return their URIs
    /// so the caller can send didClose before the server shutdown handshake.
    pub fn detach_lsp_server(&mut self, server: &Arc<LspServer>) -> Vec<String> {
        let ids: Vec<u64> = self
            .lsp
            .iter()
            .filter_map(|(id, attached)| Arc::ptr_eq(attached, server).then_some(*id))
            .collect();
        for id in &ids {
            self.lsp.remove(id);
            self.language_generations.remove(id);
        }
        ids.into_iter()
            .filter_map(|id| self.uris.get(&id).cloned())
            .collect()
    }

    pub fn retain_view(&mut self, id: u64) -> Option<u64> {
        let version = self.docs.get(&id)?.version();
        let views = self.additional_views.entry(id).or_default();
        *views = views.checked_add(1)?;
        Some(version)
    }

    /// Returns true when another view still owns the document.
    pub fn release_additional_view(&mut self, id: u64) -> bool {
        let Some(views) = self.additional_views.get_mut(&id) else {
            return false;
        };
        *views -= 1;
        if *views == 0 {
            self.additional_views.remove(&id);
        }
        true
    }

    pub fn close(&mut self, id: u64) -> bool {
        self.additional_views.remove(&id);
        self.textmate.release(id);
        self.detach_lsp(id);
        self.uris.remove(&id);
        self.docs.remove(&id).is_some()
    }

    pub fn len(&self) -> usize {
        self.docs.len()
    }

    pub fn is_empty(&self) -> bool {
        self.docs.is_empty()
    }
}

impl Default for DocRegistry {
    fn default() -> Self {
        Self::new()
    }
}

// ---------- 语法引擎（全局共享一个 tree-sitter 解析器） ----------

static SYNTAX: OnceLock<Mutex<SyntaxEngine>> = OnceLock::new();

pub fn syntax_engine() -> &'static Mutex<SyntaxEngine> {
    SYNTAX
        .get_or_init(|| Mutex::new(SyntaxEngine::rust().expect("初始化 tree-sitter rust 引擎失败")))
}

#[derive(Default)]
struct TextMateCache {
    active: Option<u64>,
    generation: u64,
    document: Option<(&'static str, TextMateDocument)>,
}

impl TextMateCache {
    fn select(&mut self, id: u64) -> u64 {
        if self.active != Some(id) {
            self.document = None;
            self.active = Some(id);
        }
        self.generation = self.generation.wrapping_add(1);
        self.generation
    }

    fn release(&mut self, id: u64) {
        if self.active == Some(id) {
            self.active = None;
            self.document = None;
            self.generation = self.generation.wrapping_add(1);
        }
    }
}

fn textmate_scope(uri: Option<&String>) -> Option<&'static str> {
    let uri = uri?;
    let (_, extension) = uri.rsplit_once('.')?;
    match extension.to_ascii_lowercase().as_str() {
        "jsonc" => Some("source.json.comments"),
        "rs" => Some("source.rust"),
        "html" | "htm" | "shtml" | "xhtml" | "xht" | "mdoc" | "jsp" | "asp" | "aspx" | "jshtm"
        | "volt" | "ejs" | "rhtml" => Some("text.html.derivative"),
        "md" | "mkd" | "mkdn" | "mdwn" | "mdown" | "markdown" | "markdn" | "mdtxt" | "mdtext"
        | "litcoffee" | "ron" | "ronn" | "workbook" => Some("text.html.markdown"),
        _ => None,
    }
}

// Serialize reads of the single native cache across worker isolates and
// legacy callers. Edits and saves only take the separate registry lock.
static SYNTAX_REQUEST: Mutex<()> = Mutex::new(());

/// Read versioned highlighting tokens. TextMate work runs outside the
/// document registry lock so an edit, save, or close can proceed.
pub fn syntax_tokens(id: u64) -> Option<(u64, Vec<editor_lang::Token>)> {
    let _request = SYNTAX_REQUEST.lock().ok()?;
    let (text, version, scope, generation, cached) = {
        let mut reg = registry_shared().lock().ok()?;
        let buffer = reg.docs.get(&id)?;
        let scope = textmate_scope(reg.uris.get(&id));
        let version = buffer.version();
        if scope.is_some() && buffer.len_utf16() > editor_lang::MAX_TEXTMATE_UTF16 {
            reg.textmate.select(id);
            reg.textmate.document = None;
            return Some((version, Vec::new()));
        }
        let text = buffer.text();
        let generation = reg.textmate.select(id);
        (
            text,
            version,
            scope,
            generation,
            reg.textmate.document.take(),
        )
    };

    let Some(scope) = scope else {
        let tokens = syntax_engine().lock().ok()?.parse(&text).ok()?;
        return Some((version, tokens));
    };
    let mut document = match cached {
        Some((previous_scope, document)) if previous_scope == scope => document,
        _ => TextMateDocument::bundled(scope)?,
    };
    let current = |reg: &DocRegistry| {
        reg.version_of(id) == Some(version) && textmate_scope(reg.uris.get(&id)) == Some(scope)
    };
    let result = document.update(&text, || {
        registry_shared().lock().map_or(true, |reg| !current(&reg))
    });
    let mut reg = registry_shared().lock().ok()?;
    if !current(&reg) || (reg.textmate.generation != generation && reg.text_of(id)? != text) {
        return None;
    }
    match result {
        Ok((tokens, _)) => {
            if reg.textmate.generation == generation {
                reg.textmate.document = Some((scope, document));
            }
            Some((version, tokens))
        }
        Err(TextMateStop::BudgetExceeded) => Some((version, Vec::new())),
        Err(TextMateStop::Cancelled) => None,
    }
}

/// Read tokens for the language selected in a committed editor view. A
/// concurrent edit or close/reopen invalidates the read.
pub fn syntax_tokens_for_view(
    id: u64,
    version: u64,
    language: &str,
    view: std::ops::Range<usize>,
) -> Option<Vec<editor_lang::Token>> {
    let _request = SYNTAX_REQUEST.lock().ok()?;
    let scope = match language {
        "rust" => "source.rust",
        "jsonc" => "source.json.comments",
        "html" => "text.html.derivative",
        "markdown" => "text.html.markdown",
        _ => return Some(Vec::new()),
    };
    let (buffer, generation, cached) = {
        let mut reg = registry_shared().lock().ok()?;
        let buffer = reg.docs.get(&id)?;
        if buffer.version() != version || view.start > view.end || view.end > buffer.len_utf16() {
            return None;
        }
        let buffer = buffer.clone();
        let generation = reg.textmate.select(id);
        (buffer, generation, reg.textmate.document.take())
    };
    if view.is_empty() || view.start >= editor_lang::MAX_TEXTMATE_VIEW_PREFIX_UTF16 {
        return Some(Vec::new());
    }
    let current = |reg: &DocRegistry| {
        reg.version_of(id) == Some(version) && reg.textmate.generation == generation
    };
    let cancelled = || registry_shared().lock().map_or(true, |reg| !current(&reg));
    let mut document = match cached {
        Some((previous_scope, document)) if previous_scope == scope => document,
        _ => TextMateDocument::bundled(scope)?,
    };
    let mut retain_cache = false;
    let result = if buffer.len_utf16() <= editor_lang::MAX_TEXTMATE_UTF16 {
        let text = buffer.text();
        match document.update(&text, cancelled) {
            Ok((mut tokens, _)) => {
                retain_cache = true;
                tokens.retain(|token| token.start_utf16 < view.end && token.end_utf16 > view.start);
                Ok(tokens)
            }
            Err(TextMateStop::BudgetExceeded) => document.tokenize_view(&text, view, cancelled),
            Err(error) => Err(error),
        }
    } else {
        let prefix = syntax_prefix(&buffer, view.end, cancelled)?;
        document.tokenize_view(&prefix, view, cancelled)
    };
    let mut reg = registry_shared().lock().ok()?;
    if !current(&reg) {
        return None;
    }
    match result {
        Ok(tokens) => {
            if retain_cache {
                reg.textmate.document = Some((scope, document));
            }
            Some(tokens)
        }
        Err(TextMateStop::BudgetExceeded) => Some(Vec::new()),
        Err(TextMateStop::Cancelled) => None,
    }
}

/// Resolve a point lookup without replacing the editor's rendered token cache.
/// The caller supplies the document mode and authoritative snapshot version.
pub fn syntax_language_at(id: u64, version: u64, language: &str, caret: usize) -> Option<String> {
    let scope = match language {
        "html" => Some("text.html.derivative"),
        "markdown" => Some("text.html.markdown"),
        _ => None,
    };
    let buffer = {
        let registry = registry_shared().lock().ok()?;
        let buffer = registry.docs.get(&id)?;
        if buffer.version() != version || buffer.line_boundary_utf16(caret).is_err() {
            return None;
        }
        buffer.clone()
    };
    let current = || {
        registry_shared()
            .lock()
            .is_ok_and(|reg| reg.version_of(id) == Some(version))
    };
    let embedded = match scope {
        Some(scope) if caret < editor_lang::MAX_TEXTMATE_VIEW_PREFIX_UTF16 => {
            let document = TextMateDocument::bundled(scope)?;
            let prefix = syntax_prefix(&buffer, caret.saturating_add(1), || !current())?;
            match document.language_at(&prefix, caret, || !current()) {
                Ok(language) => language,
                Err(TextMateStop::Cancelled) => return None,
                Err(TextMateStop::BudgetExceeded) => None,
            }
        }
        _ => None,
    };
    current().then(|| embedded.unwrap_or(language).to_owned())
}

/// Read through at least the last intersecting line, up to a capped prefix.
fn syntax_prefix(
    buffer: &TextBuffer,
    view_end: usize,
    cancelled: impl Fn() -> bool,
) -> Option<String> {
    let limit = editor_lang::MAX_TEXTMATE_VIEW_PREFIX_UTF16.min(buffer.len_utf16());
    let mut prefix = String::new();
    let mut offset = 0;
    while offset < limit {
        if cancelled() {
            return None;
        }
        let page = buffer
            .read_range_utf16(
                offset,
                (limit - offset).min(editor_buffer::MAX_READ_RANGE_UTF16),
            )
            .ok()?;
        // A 1-unit read can return a whole surrogate pair.
        if page.end_utf16 > limit {
            break;
        }
        prefix.push_str(&page.text);
        if page.end_utf16 == buffer.len_utf16() {
            return Some(prefix);
        }
        if page.end_utf16 >= view_end {
            let relative_end = view_end.saturating_sub(offset);
            let mut position = 0;
            for (index, ch) in page.text.char_indices() {
                position += ch.len_utf16();
                if position >= relative_end && ch == '\n' {
                    prefix.truncate(prefix.len() - page.text.len() + index + 1);
                    return Some(prefix);
                }
            }
        }
        offset = page.end_utf16;
    }
    prefix.truncate(prefix.rfind('\n').map_or(0, |index| index + 1));
    Some(prefix)
}

/// 提取文档符号定义（大纲视图）。未挂语法引擎的文档也可调用。
pub fn doc_symbols(id: u64) -> Option<(u64, Vec<editor_lang::Symbol>)> {
    let text = {
        let reg = registry_shared().lock().ok()?;
        reg.text_of(id)?
    };
    let mut engine = syntax_engine().lock().ok()?;
    let symbols = engine.symbols(&text).ok()?;
    drop(engine);
    let version = registry_shared().lock().ok()?.version_of(id)?;
    Some((version, symbols))
}

// FFI 层与语法层共享同一个注册表实例。
pub(crate) fn registry_shared() -> &'static Mutex<DocRegistry> {
    ffi::registry()
}

// ---------- 工作区级 LSP 服务器（同一工作区所有文档共享一个服务器进程） ----------

static WORKSPACE_SERVERS: OnceLock<Mutex<HashMap<String, Arc<LspServer>>>> = OnceLock::new();

fn workspace_servers() -> &'static Mutex<HashMap<String, Arc<LspServer>>> {
    WORKSPACE_SERVERS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// 获取（或启动）工作区对应的 LSP 服务器。同一 root 复用同一进程。
pub fn lsp_start_for_workspace(root: &str, cmd: &[String]) -> Result<Arc<LspServer>, String> {
    let mut servers = workspace_servers()
        .lock()
        .map_err(|_| "workspace servers 锁中毒")?;
    if let Some(existing) = servers.get(root) {
        // 探活：若进程已退出则移除并重启
        if existing.is_alive() {
            return Ok(Arc::clone(existing));
        }
        if let Some(disconnected) = servers.remove(root) {
            let _ = disconnected.shutdown();
        }
    }
    let server = Arc::new(LspServer::spawn(root, cmd)?);
    servers.insert(root.to_string(), Arc::clone(&server));
    Ok(server)
}

/// Close all documents attached to a workspace server, perform the LSP
/// shutdown/exit handshake, and reap its process.
pub fn lsp_shutdown_for_workspace(root: &str) -> Result<bool, String> {
    let mut servers = workspace_servers()
        .lock()
        .map_err(|_| "workspace servers 锁中毒")?;
    let Some(server) = servers.get(root).cloned() else {
        return Ok(false);
    };

    ffi::cancel_completions_for_server(&server);
    ffi::cancel_semantic_tokens_for_server(&server);
    ffi::cancel_definitions_for_server(&server);
    let uris = registry_shared()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .detach_lsp_server(&server);
    for uri in uris {
        // Closing the workspace must still reap its server if a best-effort
        // didClose notification fails; the shutdown handshake reports its own
        // result below.
        let _ = server.did_close(&uri);
    }

    let result = server.shutdown();
    servers.remove(root);
    result?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_apply_flow() {
        let mut reg = DocRegistry::new();
        assert_eq!(reg.open(1, "hello"), 1);
        let v = reg
            .apply(
                1,
                1,
                &[TextOp::Insert {
                    offset_utf16: 5,
                    text: "!".into(),
                }],
            )
            .unwrap();
        assert_eq!(v, 2);
        assert_eq!(reg.content(1), Some((2, "hello!".to_string())));
    }

    #[test]
    fn rust_savepoint_state_handles_external_baseline_and_undo_to_clean() {
        let mut reg = DocRegistry::new();
        assert_eq!(reg.open(17, "甲🦊\r\n"), 1);
        assert_eq!(reg.is_dirty(17), Some(false));

        reg.apply(
            17,
            1,
            &[TextOp::Insert {
                offset_utf16: 5,
                text: "x".into(),
            }],
        )
        .unwrap();
        assert_eq!(reg.is_dirty(17), Some(true));
        assert_eq!(reg.savepoint_matches_text(17, "甲🦊\r\n"), Some(true));

        reg.apply(
            17,
            2,
            &[TextOp::Delete {
                offset_utf16: 5,
                len_utf16: 1,
            }],
        )
        .unwrap();
        assert_eq!(reg.is_dirty(17), Some(false));

        assert!(reg.set_savepoint_text(17, "disk baseline"));
        assert_eq!(reg.is_dirty(17), Some(true));
        assert_eq!(reg.savepoint_matches_text(17, "disk baseline"), Some(true));
        let version = reg.version_of(17);
        assert!(reg.mark_saved(17));
        assert_eq!(reg.is_dirty(17), Some(false));
        assert_eq!(reg.version_of(17), version);
    }

    #[test]
    fn savepoint_operations_report_unknown_documents() {
        let mut reg = DocRegistry::new();
        assert_eq!(reg.is_dirty(99), None);
        assert_eq!(reg.savepoint_matches_text(99, "text"), None);
        assert!(!reg.mark_saved(99));
        assert!(!reg.set_savepoint_text(99, "text"));
    }

    #[test]
    fn stale_version_is_rejected_with_current() {
        let mut reg = DocRegistry::new();
        reg.open(1, "abc");
        let err = reg.apply(1, 99, &[]).unwrap_err();
        assert_eq!(err, ApplyError::VersionMismatch { current: 1 });
    }

    #[test]
    fn unknown_doc_is_rejected() {
        let mut reg = DocRegistry::new();
        let err = reg.apply(42, 1, &[]).unwrap_err();
        assert_eq!(err, ApplyError::UnknownDoc);
    }

    #[test]
    fn workspace_edit_commits_multiple_documents_together() {
        let mut reg = DocRegistry::new();
        reg.open(1, "alpha");
        reg.open(2, "beta");

        let versions = reg
            .apply_workspace_edit(&[
                (
                    1,
                    1,
                    vec![TextOp::Insert {
                        offset_utf16: 5,
                        text: "!".into(),
                    }],
                ),
                (
                    2,
                    1,
                    vec![TextOp::Insert {
                        offset_utf16: 0,
                        text: "new ".into(),
                    }],
                ),
            ])
            .unwrap();

        assert_eq!(versions, vec![(1, 2), (2, 2)]);
        assert_eq!(reg.content(1), Some((2, "alpha!".into())));
        assert_eq!(reg.content(2), Some((2, "new beta".into())));
    }

    #[test]
    fn workspace_edit_version_failure_leaves_every_document_unchanged() {
        let mut reg = DocRegistry::new();
        reg.open(1, "alpha");
        reg.open(2, "beta");

        let err = reg
            .apply_workspace_edit(&[
                (
                    1,
                    1,
                    vec![TextOp::Insert {
                        offset_utf16: 0,
                        text: "changed ".into(),
                    }],
                ),
                (
                    2,
                    99,
                    vec![TextOp::Insert {
                        offset_utf16: 0,
                        text: "changed ".into(),
                    }],
                ),
            ])
            .unwrap_err();

        assert_eq!(
            err,
            WorkspaceEditError::VersionMismatch { id: 2, current: 1 }
        );
        assert_eq!(reg.content(1), Some((1, "alpha".into())));
        assert_eq!(reg.content(2), Some((1, "beta".into())));
    }

    #[test]
    fn workspace_edit_invalid_range_rolls_back_prior_staged_operations() {
        let mut reg = DocRegistry::new();
        reg.open(1, "alpha");
        reg.open(2, "beta");

        let err = reg
            .apply_workspace_edit(&[
                (
                    1,
                    1,
                    vec![TextOp::Insert {
                        offset_utf16: 0,
                        text: "changed ".into(),
                    }],
                ),
                (
                    2,
                    1,
                    vec![TextOp::Insert {
                        offset_utf16: 99,
                        text: "invalid".into(),
                    }],
                ),
            ])
            .unwrap_err();

        assert!(matches!(err, WorkspaceEditError::Buffer { id: 2, .. }));
        assert_eq!(reg.content(1), Some((1, "alpha".into())));
        assert_eq!(reg.content(2), Some((1, "beta".into())));
    }

    #[test]
    fn workspace_edit_rejects_duplicate_and_empty_batches() {
        let mut reg = DocRegistry::new();
        reg.open(1, "alpha");
        let edit = (1, 1, vec![]);

        assert_eq!(
            reg.apply_workspace_edit(&[edit.clone(), edit]).unwrap_err(),
            WorkspaceEditError::DuplicateDocument { id: 1 }
        );
        assert_eq!(
            reg.apply_workspace_edit(&[]).unwrap_err(),
            WorkspaceEditError::Empty
        );
    }

    #[test]
    fn close_removes_doc_and_side_state() {
        let mut reg = DocRegistry::new();
        reg.open(7, "x");
        assert!(reg.set_uri(7, "file:///x.rs".into()));
        assert!(reg.close(7));
        assert!(!reg.close(7));
        assert!(reg.is_empty());
        assert!(reg.uri_of(7).is_none());
    }

    #[test]
    fn line_col_roundtrip() {
        let mut reg = DocRegistry::new();
        reg.open(9, "中文 fn\n  x\n");
        assert_eq!(reg.line_col(9, 3), Some((0, 3)));
        assert_eq!(reg.line_col(9, 999), None);
    }
}
