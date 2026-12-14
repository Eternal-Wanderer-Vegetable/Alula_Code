use std::sync::atomic::Ordering;

use editor_buffer::{PositionEncoding, TextBuffer};
use serde_json::{json, Value};

use crate::document_sync::{Position, Range};
use crate::positions::PositionResolver;
use crate::{normalize_uri, LspPendingRequest, LspServer};

pub const MAX_INLAY_HINT_ITEM_BYTES: usize = 16 * 1024;
const MAX_HINTS: usize = 768;
const MAX_HINT_BYTES: usize = 512 * 1024;
const MAX_RANGE_UTF16: usize = 128 * 1024;

impl LspServer {
    pub fn inlay_hint_provider(&self) -> Option<(bool, u64)> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/inlayHintProvider")?;
        if !provider.is_object() && *provider != true {
            return None;
        }
        Some((
            provider["resolveProvider"].as_bool() == Some(true),
            self.shared.inlay_hint_revision.load(Ordering::Acquire),
        ))
    }

    pub fn inlay_hints_async(
        &self,
        uri: &str,
        start: usize,
        end: usize,
    ) -> Result<Option<LspPendingRequest>, String> {
        if self.inlay_hint_provider().is_none() {
            return Ok(None);
        }
        if start > end || end - start > MAX_RANGE_UTF16 {
            return Err("inlay hint range exceeds the viewport budget".into());
        }
        let uri = normalize_uri(uri);
        let buffer = self.inlay_hint_document(&uri)?;
        let encoding = self.position_encoding();
        let position = |offset| {
            buffer
                .encoded_position(offset, encoding)
                .map(|(line, character)| Position { line, character })
                .ok_or("invalid inlay hint request position")
        };
        let range = Range {
            start: position(start)?,
            end: position(end)?,
        };
        self.send_request(
            "textDocument/inlayHint",
            json!({"textDocument":{"uri":uri}, "range":range}),
            true,
        )
        .map(Some)
    }

    pub fn resolve_inlay_hint_async(
        &self,
        uri: &str,
        original: &str,
    ) -> Result<Option<LspPendingRequest>, String> {
        if !self
            .inlay_hint_provider()
            .is_some_and(|(resolve, _)| resolve)
        {
            return Ok(None);
        }
        let item =
            serde_json::from_str::<Value>(original).map_err(|_| "invalid original inlay hint")?;
        let buffer = self.inlay_hint_document(uri)?;
        hint_offset(&buffer, &item, self.position_encoding())
            .ok_or("invalid original inlay hint position")?;
        self.send_request("inlayHint/resolve", item, true).map(Some)
    }

    pub fn execute_inlay_hint_command(
        &self,
        command: &str,
        arguments: Vec<Value>,
    ) -> Result<Option<LspPendingRequest>, String> {
        if self.inlay_hint_provider().is_none() {
            return Ok(None);
        }
        self.send_language_command(command, arguments, true)
            .map(Some)
    }

    pub fn inlay_hints_utf16(&self, uri: &str, reply: Value) -> Result<Value, String> {
        let items = match reply {
            Value::Null => return Ok(json!([])),
            Value::Array(items) => items,
            _ => return Err("invalid inlay hint list".into()),
        };
        let buffer = self.inlay_hint_document(uri)?;
        let mut resolver = PositionResolver::new(&self.shared);
        let mut bytes = 2;
        let mut converted = Vec::new();
        for item in items {
            let Some(hint) = self.normalize_inlay_hint(uri, &buffer, &mut resolver, item, true)
            else {
                continue;
            };
            bytes += serde_json::to_vec(&hint).map_or(0, |payload| payload.len() + 1);
            if converted.len() >= MAX_HINTS || bytes > MAX_HINT_BYTES {
                break;
            }
            converted.push(hint);
        }
        Ok(Value::Array(converted))
    }

    pub fn resolved_inlay_hint_utf16(&self, uri: &str, item: Value) -> Result<Value, String> {
        let buffer = self.inlay_hint_document(uri)?;
        let mut resolver = PositionResolver::new(&self.shared);
        self.normalize_inlay_hint(uri, &buffer, &mut resolver, item, false)
            .ok_or_else(|| "invalid resolved inlay hint".to_owned())
    }

    fn inlay_hint_document(&self, uri: &str) -> Result<TextBuffer, String> {
        self.shared
            .documents
            .lock()
            .map_err(|_| "cannot lock inlay hint document")?
            .get(&normalize_uri(uri))
            .map(|document| document.buffer.clone())
            .ok_or_else(|| "inlay hint document is unavailable".into())
    }

    fn normalize_inlay_hint(
        &self,
        uri: &str,
        buffer: &TextBuffer,
        resolver: &mut PositionResolver<'_>,
        mut item: Value,
        allow_resolve: bool,
    ) -> Option<Value> {
        let offset = hint_offset(buffer, &item, self.position_encoding())?;
        let original = serde_json::to_string(&item).ok()?;
        if original.len() > MAX_INLAY_HINT_ITEM_BYTES {
            return None;
        }
        let object = item.as_object_mut()?;
        object.remove("position");
        object.remove("data");
        object.remove("resolveToken");
        let label = object.get_mut("label")?;
        if let Some(text) = label.as_str() {
            if text.is_empty() || text.len() > 2048 {
                return None;
            }
        } else {
            let parts = label.as_array_mut()?;
            if parts.is_empty() || parts.len() > 32 {
                return None;
            }
            for part in parts {
                let part = part.as_object_mut()?;
                let text = part.get("value")?.as_str()?;
                if text.is_empty() || text.len() > 2048 {
                    return None;
                }
                part.remove("target");
                if let Some(location) = part.remove("location") {
                    if let Some(target) = inlay_target(resolver, &location) {
                        part.insert("target".into(), target);
                    }
                }
            }
        }
        if let Some(edits) = object.remove("textEdits") {
            if let Ok(edits) = self.formatting_edits_utf16(normalize_uri(uri), edits) {
                object.insert("textEdits".into(), edits);
            }
        }
        object.insert("offsetUtf16".into(), json!(offset));
        if allow_resolve
            && self
                .inlay_hint_provider()
                .is_some_and(|(resolve, _)| resolve)
        {
            // Opaque server data, including its original positions, stays untouched.
            object.insert("resolveToken".into(), json!(original));
        }
        Some(item)
    }
}

fn hint_offset(buffer: &TextBuffer, hint: &Value, encoding: PositionEncoding) -> Option<usize> {
    let position: Position = serde_json::from_value(hint.get("position")?.clone()).ok()?;
    buffer.offset_at_encoded_position(position.line, position.character, encoding)
}

fn inlay_target(resolver: &mut PositionResolver<'_>, location: &Value) -> Option<Value> {
    let uri = location.get("uri")?.as_str()?;
    if !uri.starts_with("file://") {
        return None;
    }
    let range: Range = serde_json::from_value(location.get("range")?.clone()).ok()?;
    if (range.end.line, range.end.character) < (range.start.line, range.start.character) {
        return None;
    }
    let range = resolver.utf16_range(uri, range)?;
    Some(json!({
        "uri": uri,
        "line": range.start.line,
        "character": range.start.character,
        "endLine": range.end.line,
        "endCharacter": range.end.character
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn inlay_offsets_are_strict_across_emoji_bom_and_crlf() {
        let buffer = TextBuffer::open("\u{feff}a😀b\r\nnext\r\n");
        let position = |line, character| json!({"position":{"line":line,"character":character}});
        assert_eq!(
            hint_offset(&buffer, &position(0, 8), PositionEncoding::Utf8),
            Some(4)
        );
        assert_eq!(
            hint_offset(&buffer, &position(0, 6), PositionEncoding::Utf8),
            None
        );
        assert_eq!(
            hint_offset(&buffer, &position(0, 3), PositionEncoding::Utf16),
            None
        );
        assert_eq!(
            hint_offset(&buffer, &position(0, 3), PositionEncoding::Utf32),
            Some(4)
        );
        assert_eq!(
            hint_offset(&buffer, &position(1, 0), PositionEncoding::Utf16),
            Some(7)
        );
    }
}
