use std::collections::VecDeque;
use std::sync::atomic::Ordering;
use std::sync::Arc;

use serde_json::{json, Value};

use crate::document_sync::{Position, Range};
use crate::{normalize_uri, LspPendingRequest, LspServer, SemanticToken, SemanticTokenLegend};

pub const MAX_SEMANTIC_TOKEN_WORDS: usize = 500_000;
const MAX_CACHE_WORDS: usize = 1_000_000;
const MAX_CACHE_ENTRIES: usize = 8;
const MAX_RESULT_ID_BYTES: usize = 1024;

#[derive(Clone, Copy)]
pub struct SemanticTokenCapabilities {
    pub full: bool,
    pub range: bool,
    pub delta: bool,
    pub revision: u64,
}

pub enum SemanticTokenQuery {
    Full,
    Range { start: usize, end: usize },
    Delta(Arc<SemanticTokenBase>),
}

pub struct SemanticTokenBase {
    id: String,
    words: Vec<u32>,
    revision: u64,
}

#[derive(Default)]
pub(crate) struct SemanticTokenCache {
    entries: VecDeque<(String, Arc<SemanticTokenBase>)>,
}

impl SemanticTokenCache {
    fn take_recent(&mut self, uri: &str, revision: u64) -> Option<Arc<SemanticTokenBase>> {
        let index = self
            .entries
            .iter()
            .position(|(key, entry)| key == uri && entry.revision == revision)?;
        let entry = self.entries.remove(index)?;
        let snapshot = Arc::clone(&entry.1);
        self.entries.push_back(entry);
        Some(snapshot)
    }

    fn forget(&mut self, uri: &str) {
        self.entries.retain(|(key, _)| key != uri);
    }

    fn remember(&mut self, uri: String, base: SemanticTokenBase) {
        self.forget(&uri);
        self.entries.push_back((uri, Arc::new(base)));
        while self.entries.len() > MAX_CACHE_ENTRIES
            || self
                .entries
                .iter()
                .map(|(_, item)| item.words.len())
                .sum::<usize>()
                > MAX_CACHE_WORDS
        {
            self.entries.pop_front();
        }
    }
}

impl LspServer {
    pub fn semantic_token_capabilities(&self) -> Option<SemanticTokenCapabilities> {
        let value = self.shared.server_capabilities.lock().ok()?;
        let provider = value
            .as_ref()?
            .pointer("/capabilities/semanticTokensProvider")?;
        let full = provider["full"] == true || provider["full"].is_object();
        let range = provider["range"] == true || provider["range"].is_object();
        if (!full && !range) || !provider["legend"].is_object() {
            return None;
        }
        Some(SemanticTokenCapabilities {
            full,
            range,
            delta: full && provider["full"]["delta"].as_bool() == Some(true),
            revision: self.shared.semantic_token_revision.load(Ordering::Acquire),
        })
    }

    pub fn semantic_tokens_view_async(
        &self,
        uri: &str,
        window: Option<(usize, usize)>,
        prefer_range: bool,
    ) -> Result<Option<(SemanticTokenQuery, LspPendingRequest)>, String> {
        let Some(capabilities) = self.semantic_token_capabilities() else {
            return Ok(None);
        };
        let uri = normalize_uri(uri);
        let document = json!({"uri":uri});
        if capabilities.range && (prefer_range || !capabilities.full) {
            let Some((start, end)) = window else {
                return Ok(None);
            };
            let documents = self
                .shared
                .documents
                .lock()
                .map_err(|_| "semantic document lock")?;
            let buffer = &documents
                .get(&uri)
                .ok_or("semantic document is missing")?
                .buffer;
            let encoding = self.position_encoding();
            let position = |offset| {
                buffer
                    .encoded_position(offset, encoding)
                    .map(|(line, character)| Position { line, character })
                    .ok_or("invalid semantic range")
            };
            let range = Range {
                start: position(start)?,
                end: position(end)?,
            };
            drop(documents);
            return self
                .send_request(
                    "textDocument/semanticTokens/range",
                    json!({"textDocument":document,"range":range}),
                    true,
                )
                .map(|pending| Some((SemanticTokenQuery::Range { start, end }, pending)));
        }
        if !capabilities.full {
            return Ok(None);
        }
        let base = capabilities
            .delta
            .then(|| {
                self.shared
                    .semantic_token_cache
                    .lock()
                    .ok()?
                    .take_recent(&uri, capabilities.revision)
            })
            .flatten();
        if let Some(base) = base {
            return self
                .send_request(
                    "textDocument/semanticTokens/full/delta",
                    json!({"textDocument":document,"previousResultId":base.id}),
                    true,
                )
                .map(|pending| Some((SemanticTokenQuery::Delta(base), pending)));
        }
        self.send_request(
            "textDocument/semanticTokens/full",
            json!({"textDocument":document}),
            true,
        )
        .map(|pending| Some((SemanticTokenQuery::Full, pending)))
    }

    pub fn forget_semantic_tokens(&self, uri: &str) {
        if let Ok(mut cache) = self.shared.semantic_token_cache.lock() {
            cache.forget(&normalize_uri(uri));
        }
    }

    pub fn remember_semantic_tokens(
        &self,
        uri: &str,
        revision: u64,
        result_id: Option<String>,
        words: Vec<u32>,
    ) {
        let delta = self
            .semantic_token_capabilities()
            .is_some_and(|source| source.delta && source.revision == revision);
        if let Ok(mut cache) = self.shared.semantic_token_cache.lock() {
            let uri = normalize_uri(uri);
            if let Some(id) = result_id.filter(|_| delta) {
                cache.remember(
                    uri,
                    SemanticTokenBase {
                        id,
                        words,
                        revision,
                    },
                );
            } else {
                cache.forget(&uri);
            }
        }
    }
}

pub fn semantic_token_payload(
    message: &Value,
    query: &SemanticTokenQuery,
) -> Result<(Vec<u32>, Option<String>), String> {
    let words = if message.is_null() {
        Vec::new()
    } else if let Some(data) = message.get("data") {
        parse_words(data)?
    } else if let SemanticTokenQuery::Delta(base) = query {
        apply_delta(&base.words, &message["edits"])?
    } else {
        return Err("missing semantic token data".into());
    };
    let result_id = message["resultId"]
        .as_str()
        .filter(|id| !id.is_empty() && id.len() <= MAX_RESULT_ID_BYTES)
        .map(str::to_owned);
    Ok((words, result_id))
}

fn parse_words(data: &Value) -> Result<Vec<u32>, String> {
    let data = data
        .as_array()
        .ok_or("semantic token data must be an array")?;
    if data.len() > MAX_SEMANTIC_TOKEN_WORDS {
        return Err("semantic token data exceeds the document budget".into());
    }
    data.iter()
        .map(|value| {
            value
                .as_u64()
                .and_then(|number| u32::try_from(number).ok())
                .ok_or_else(|| "invalid semantic token integer".to_owned())
        })
        .collect()
}

fn apply_delta(old: &[u32], edits: &Value) -> Result<Vec<u32>, String> {
    let edits = edits
        .as_array()
        .ok_or("semantic delta edits must be an array")?;
    if edits.len() > MAX_SEMANTIC_TOKEN_WORDS / 5 {
        return Err("semantic delta has too many edits".into());
    }
    let mut edits: Vec<_> = edits
        .iter()
        .map(|edit| {
            let number = |key| {
                edit[key]
                    .as_u64()
                    .and_then(|num| usize::try_from(num).ok())
                    .ok_or("invalid semantic delta offset")
            };
            let start = number("start")?;
            let end = start
                .checked_add(number("deleteCount")?)
                .ok_or("semantic delta overflow")?;
            if end > old.len() {
                return Err("semantic delta edits beyond the previous result");
            }
            Ok((start, end, edit.get("data")))
        })
        .collect::<Result<_, _>>()?;
    edits.sort_by_key(|edit| edit.0);

    let mut output = Vec::new();
    let mut cursor = 0;
    let mut last_start = None;
    for (start, end, data) in edits {
        if start < cursor || last_start == Some(start) {
            return Err("overlapping semantic delta edits".into());
        }
        output.extend_from_slice(&old[cursor..start]);
        if let Some(data) = data {
            let words = parse_words(data)?;
            if output.len() + words.len() > MAX_SEMANTIC_TOKEN_WORDS {
                return Err("semantic delta exceeds the document budget".into());
            }
            output.extend(words);
        }
        cursor = end;
        last_start = Some(start);
    }
    if output.len() + old.len() - cursor > MAX_SEMANTIC_TOKEN_WORDS {
        return Err("semantic delta exceeds the document budget".into());
    }
    output.extend_from_slice(&old[cursor..]);
    Ok(output)
}

pub fn decode_semantic_token_words(
    words: &[u32],
    legend: &SemanticTokenLegend,
) -> Result<Vec<SemanticToken>, String> {
    let (chunks, remainder) = words.as_chunks::<5>();
    if !remainder.is_empty() {
        return Err("semantic token data length is not divisible by five".into());
    }
    let mut tokens = Vec::with_capacity(chunks.len());
    let (mut line, mut character) = (0u32, 0u32);
    for &[delta_line, delta_start, length, kind, modifiers] in chunks {
        if length == 0 {
            return Err("semantic token length is zero".into());
        }
        if delta_line == 0 {
            character = character
                .checked_add(delta_start)
                .ok_or("semantic token column overflow")?;
        } else {
            line = line
                .checked_add(delta_line)
                .ok_or("semantic token line overflow")?;
            character = delta_start;
        }
        character
            .checked_add(length)
            .ok_or("semantic token end overflow")?;
        let mut kind = legend
            .token_types
            .get(kind as usize)
            .ok_or("semantic token type is missing from legend")?
            .clone();
        for (index, modifier) in legend.token_modifiers.iter().take(32).enumerate() {
            if modifiers & (1 << index) != 0 {
                kind.push('.');
                kind.push_str(modifier);
            }
        }
        tokens.push(SemanticToken {
            line,
            start_character: character,
            length,
            kind,
        });
    }
    Ok(tokens)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn semantic_delta_addresses_the_original_word_array() {
        let old = [0, 2, 3, 1, 0, 1, 0, 2, 0, 0];
        let edits =
            json!([{"start":8,"deleteCount":1,"data":[1]}, {"start":1,"deleteCount":1,"data":[4]}]);
        assert_eq!(
            apply_delta(&old, &edits).unwrap(),
            [0, 4, 3, 1, 0, 1, 0, 2, 1, 0]
        );
        assert!(apply_delta(
            &old,
            &json!([{"start":2,"deleteCount":2},{"start":3,"deleteCount":1}])
        )
        .is_err());
        assert!(apply_delta(&old, &json!([{"start":11,"deleteCount":0,"data":[0]}])).is_err());
        assert!(apply_delta(&old, &json!([{"start":0,"deleteCount":0,"data":[-1]}])).is_err());
    }
}
