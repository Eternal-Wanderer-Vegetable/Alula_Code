//! Bounded TextMate tokenization for a document snapshot.

use std::borrow::Cow;
use std::ops::Range;
use std::sync::{Arc, OnceLock};

use syntactic::{Grammar, LineState, Registry, Tokenizer};

use crate::bundled_textmate::{self, Bundle, Metadata};
use crate::Token;

pub const MAX_TEXTMATE_UTF16: usize = 64 * 1024;
const MAX_LINES: usize = 4096;
pub const MAX_TEXTMATE_VIEW_PREFIX_UTF16: usize = 256 * 1024;
const MAX_VIEW_PREFIX_LINES: usize = 16_384;
const MAX_LINE_BYTES: usize = 20_000;
const MAX_DEPTH: usize = 64;
const MAX_STATE_FRAMES: usize = 16_384;
const MAX_TOKENS: usize = 8192;
const MAX_TOKEN_SCOPES: usize = 65_536;

const JSONC: &str =
    include_str!("../../../app/assets/bundled_grammars/json--syntaxes--JSONC.tmLanguage.json");
const RUST: &str =
    include_str!("../../../app/assets/bundled_grammars/rust--syntaxes--rust.tmLanguage.json");

static JSONC_GRAMMAR: OnceLock<Result<Arc<Grammar>, syntactic::Error>> = OnceLock::new();
static RUST_GRAMMAR: OnceLock<Result<Arc<Grammar>, syntactic::Error>> = OnceLock::new();

#[derive(Debug, PartialEq, Eq)]
pub enum TextMateStop {
    Cancelled,
    BudgetExceeded,
}

struct CachedLine {
    raw: Box<str>,
    tokens: Vec<syntactic::Token>,
    end: LineState,
}

pub struct TextMateDocument {
    grammar: Arc<Grammar>,
    metadata: Option<Arc<Metadata>>,
    lines: Vec<Arc<CachedLine>>,
}

impl TextMateDocument {
    /// Start a cache for a compiled root. The registry can supply external
    /// includes when compiling this root.
    pub fn new(grammar: Arc<Grammar>) -> Self {
        Self {
            grammar,
            metadata: None,
            lines: Vec::new(),
        }
    }

    pub(super) fn with_bundle(bundle: &Bundle) -> Self {
        let mut document = Self::new(Arc::clone(&bundle.grammar));
        document.metadata = Some(Arc::clone(&bundle.metadata));
        document
    }

    /// Load a pinned root enabled for editor highlighting.
    pub fn bundled(scope: &str) -> Option<Self> {
        let (cache, source) = match scope {
            "source.json.comments" => (&JSONC_GRAMMAR, JSONC),
            "source.rust" => (&RUST_GRAMMAR, RUST),
            _ => return bundled_textmate::bundled(scope).map(Self::with_bundle),
        };
        let grammar = cache
            .get_or_init(|| {
                let mut registry = Registry::new();
                registry.add_json(source)?;
                registry.grammar(scope)
            })
            .as_ref()
            .ok()?;
        Some(Self::new(Arc::clone(grammar)))
    }

    /// Tokenize a range in a bounded prefix of a large document. Earlier
    /// lines supply the rule stack, without caching their text or tokens.
    /// The prefix must end at a full line or at the actual end of the file.
    pub fn tokenize_view(
        &self,
        prefix: &str,
        view: Range<usize>,
        mut cancelled: impl FnMut() -> bool,
    ) -> Result<Vec<Token>, TextMateStop> {
        let mut tokenizer =
            Tokenizer::new(Arc::clone(&self.grammar)).with_max_line_length(MAX_LINE_BYTES);
        let mut state = None;
        let mut tokens = Vec::new();
        let mut utf16 = 0;
        let mut scopes = 0;
        for raw in prefix.split_inclusive('\n').take(MAX_VIEW_PREFIX_LINES) {
            if cancelled() {
                return Err(TextMateStop::Cancelled);
            }
            if utf16 >= view.end {
                break;
            }
            let end = utf16 + raw.encode_utf16().count();
            if end > MAX_TEXTMATE_VIEW_PREFIX_UTF16 {
                break;
            }
            let text = line_content(raw);
            if end <= view.start || text.len() > MAX_LINE_BYTES {
                state = Some(tokenizer.advance_line(text, state.as_ref()));
            } else {
                let line = tokenizer.tokenize_line(text, state.as_ref());
                extend_tokens(
                    raw,
                    &line.tokens,
                    self.metadata.as_deref(),
                    utf16,
                    &view,
                    &mut tokens,
                    &mut scopes,
                )?;
                state = Some(line.state);
            }
            if state
                .as_ref()
                .is_some_and(|state| state.depth() > MAX_DEPTH)
            {
                return Err(TextMateStop::BudgetExceeded);
            }
            utf16 = end;
        }
        Ok(tokens)
    }

    /// Resolve the TextMate language at a UTF-16 caret. Empty lines still
    /// inherit the incoming rule stack, even though they paint no tokens.
    pub fn language_at(
        &self,
        prefix: &str,
        caret: usize,
        mut cancelled: impl FnMut() -> bool,
    ) -> Result<Option<&'static str>, TextMateStop> {
        let Some(metadata) = self.metadata.as_deref() else {
            return Ok(None);
        };
        let mut tokenizer =
            Tokenizer::new(Arc::clone(&self.grammar)).with_max_line_length(MAX_LINE_BYTES);
        let mut state = None;
        let mut offset = 0;
        for raw in prefix
            .split_inclusive('\n')
            .chain(std::iter::once(""))
            .take(MAX_VIEW_PREFIX_LINES)
        {
            if cancelled() {
                return Err(TextMateStop::Cancelled);
            }
            let end = offset + raw.encode_utf16().count();
            if end > MAX_TEXTMATE_VIEW_PREFIX_UTF16 {
                return Err(TextMateStop::BudgetExceeded);
            }
            let text = line_content(raw);
            let content_end = offset + text.encode_utf16().count();
            if (offset..=content_end).contains(&caret) {
                if text.len() > MAX_LINE_BYTES {
                    return Err(TextMateStop::BudgetExceeded);
                }
                let Some(byte) = byte_for_utf16(text, caret - offset) else {
                    return Ok(None);
                };
                let probe = if text.is_empty() { " " } else { text };
                let line = tokenizer.tokenize_line(probe, state.as_ref());
                if line.state.depth() > MAX_DEPTH {
                    return Err(TextMateStop::BudgetExceeded);
                }
                let token = line
                    .tokens
                    .iter()
                    .find(|token| token.start <= byte && byte < token.end)
                    .or_else(|| (byte == probe.len()).then(|| line.tokens.last()).flatten());
                return Ok(token.map(|token| metadata.for_scopes(&token.scopes.to_vec()).0));
            }
            if caret < end {
                return Ok(None);
            }
            state = Some(tokenizer.advance_line(text, state.as_ref()));
            if state
                .as_ref()
                .is_some_and(|state| state.depth() > MAX_DEPTH)
            {
                return Err(TextMateStop::BudgetExceeded);
            }
            offset = end;
        }
        Ok(None)
    }

    /// Refresh a UTF-16 token snapshot. Reuse the unchanged prefix and resume
    /// at the first changed line. An unchanged suffix becomes reusable once
    /// its incoming rule stack matches the one cached for that suffix.
    ///
    /// The returned count is the number of lines actually sent to the grammar.
    /// An interrupted refresh leaves the previous complete snapshot reusable.
    pub fn update(
        &mut self,
        text: &str,
        mut cancelled: impl FnMut() -> bool,
    ) -> Result<(Vec<Token>, usize), TextMateStop> {
        if cancelled() {
            return Err(TextMateStop::Cancelled);
        }
        if text.encode_utf16().count() > MAX_TEXTMATE_UTF16 {
            return Err(TextMateStop::BudgetExceeded);
        }
        let raw_lines: Vec<&str> = text.split_inclusive('\n').take(MAX_LINES + 1).collect();
        if raw_lines.len() > MAX_LINES {
            return Err(TextMateStop::BudgetExceeded);
        }

        let prefix = raw_lines
            .iter()
            .zip(&self.lines)
            .take_while(|(raw, old)| **raw == old.raw.as_ref())
            .count();
        let suffix = raw_lines[prefix..]
            .iter()
            .rev()
            .zip(self.lines[prefix..].iter().rev())
            .take_while(|(raw, old)| **raw == old.raw.as_ref())
            .count();
        let suffix_start = raw_lines.len() - suffix;
        let old_suffix_start = self.lines.len() - suffix;

        let mut tokenizer =
            Tokenizer::new(Arc::clone(&self.grammar)).with_max_line_length(MAX_LINE_BYTES);
        let mut lines = self.lines[..prefix].to_vec();
        let mut parsed = 0;
        for (index, raw) in raw_lines.iter().enumerate().skip(prefix) {
            if cancelled() {
                return Err(TextMateStop::Cancelled);
            }
            let previous = lines.last().map(|line| &line.end);
            if index >= suffix_start {
                let old_index = old_suffix_start + (index - suffix_start);
                let old_previous = old_index.checked_sub(1).map(|i| &self.lines[i].end);
                if previous == old_previous {
                    lines.extend_from_slice(&self.lines[old_index..]);
                    break;
                }
            }

            let text = line_content(raw);
            // The engine carries the incoming stack across overlong lines.
            // Suppress its synthetic token so the skipped line uses plain text.
            let (tokens, end) = if text.len() > MAX_LINE_BYTES {
                (Vec::new(), tokenizer.advance_line(text, previous))
            } else {
                let line = tokenizer.tokenize_line(text, previous);
                (line.tokens, line.state)
            };
            if end.depth() > MAX_DEPTH || tokens.iter().any(|token| token.scopes.len() > MAX_DEPTH)
            {
                return Err(TextMateStop::BudgetExceeded);
            }
            lines.push(Arc::new(CachedLine {
                raw: (*raw).into(),
                tokens,
                end,
            }));
            parsed += 1;
        }

        let tokens = flatten(&lines, self.metadata.as_deref(), &mut cancelled)?;
        self.lines = lines;
        Ok((tokens, parsed))
    }
}

fn flatten(
    lines: &[Arc<CachedLine>],
    metadata: Option<&Metadata>,
    cancelled: &mut impl FnMut() -> bool,
) -> Result<Vec<Token>, TextMateStop> {
    let mut tokens = Vec::new();
    let mut utf16 = 0;
    let mut frames = 0;
    let mut scopes = 0;
    for line in lines {
        if cancelled() {
            return Err(TextMateStop::Cancelled);
        }
        frames += line.end.depth();
        if frames > MAX_STATE_FRAMES || tokens.len() + line.tokens.len() > MAX_TOKENS {
            return Err(TextMateStop::BudgetExceeded);
        }
        extend_tokens(
            &line.raw,
            &line.tokens,
            metadata,
            utf16,
            &(0..usize::MAX),
            &mut tokens,
            &mut scopes,
        )?;
        utf16 += line.raw.encode_utf16().count();
    }
    Ok(tokens)
}

fn line_content(raw: &str) -> &str {
    raw.strip_suffix('\n')
        .map_or(raw, |line| line.strip_suffix('\r').unwrap_or(line))
}

fn byte_for_utf16(text: &str, offset: usize) -> Option<usize> {
    let mut utf16 = 0;
    for (byte, character) in text.char_indices() {
        if utf16 == offset {
            return Some(byte);
        }
        utf16 += character.len_utf16();
        if utf16 > offset {
            return None;
        }
    }
    (utf16 == offset).then_some(text.len())
}

fn extend_tokens(
    raw: &str,
    line_tokens: &[syntactic::Token],
    metadata: Option<&Metadata>,
    mut utf16: usize,
    view: &Range<usize>,
    tokens: &mut Vec<Token>,
    scopes: &mut usize,
) -> Result<(), TextMateStop> {
    let mut byte = 0;
    for token in line_tokens {
        if token.start == token.end {
            continue;
        }
        utf16 += raw[byte..token.start].encode_utf16().count();
        let start = utf16;
        utf16 += raw[token.start..token.end].encode_utf16().count();
        byte = token.end;
        if utf16 <= view.start || start >= view.end {
            continue;
        }
        *scopes += token.scopes.len();
        if tokens.len() == MAX_TOKENS
            || *scopes > MAX_TOKEN_SCOPES
            || token.scopes.len() > MAX_DEPTH
        {
            return Err(TextMateStop::BudgetExceeded);
        }
        let stack = token.scopes.to_vec();
        let (language_id, token_type) = metadata
            .map(|metadata| {
                let (language, kind) = metadata.for_scopes(&stack);
                (Some(language), Some(kind))
            })
            .unwrap_or_default();
        tokens.push(Token {
            language_id,
            token_type,
            start_utf16: start,
            end_utf16: utf16,
            kind: "textmate".to_owned(),
            scopes: stack
                .into_iter()
                .map(|scope| Cow::Owned(scope.to_owned()))
                .collect(),
        });
    }
    Ok(())
}
