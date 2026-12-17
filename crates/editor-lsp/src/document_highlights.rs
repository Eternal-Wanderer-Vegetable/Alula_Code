use editor_buffer::{PositionEncoding, TextBuffer};
use serde_json::{json, Value};

use crate::{normalize_uri, LspPendingRequest, LspServer};

const MAX_HIGHLIGHTS: usize = 2048;

impl LspServer {
    pub fn document_highlights_async(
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
            .and_then(|result| result.pointer("/capabilities/documentHighlightProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.send_request(
            "textDocument/documentHighlight",
            json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
            }),
            true,
        )
        .map(Some)
    }

    pub fn document_highlights_utf16(&self, uri: &str, value: &Value) -> Result<Value, String> {
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        normalize(&buffer, self.position_encoding(), value)
    }
}

fn normalize(
    buffer: &TextBuffer,
    encoding: PositionEncoding,
    value: &Value,
) -> Result<Value, String> {
    if value.is_null() {
        return Ok(json!([]));
    }
    let items = value.as_array().ok_or("invalid document highlight list")?;
    let offset = |point: &Value| {
        let line = point["line"].as_u64()?;
        let column = point["character"].as_u64()?;
        let offset = buffer.offset_at_encoded_position(line, column, encoding)?;
        (buffer.encoded_position(offset, encoding)? == (line, column)).then_some(offset)
    };
    let highlights = items
        .iter()
        .take(MAX_HIGHLIGHTS)
        .filter_map(|item| {
            let start = offset(&item["range"]["start"])?;
            let end = offset(&item["range"]["end"])?;
            let kind = match item.get("kind") {
                None => 1,
                Some(kind) => kind.as_u64()?,
            };
            (start < end && (1..=3).contains(&kind))
                .then(|| json!({"start": start, "end": end, "kind": kind}))
        })
        .collect();
    Ok(Value::Array(highlights))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn highlights_preserve_scalar_boundaries_and_cap_work() {
        let buffer = TextBuffer::open("\u{feff}\r\n👩‍💻a\u{301}");
        let span = |start, end| {
            json!({"range":{
                "start":{"line":1, "character":start},
                "end":{"line":1, "character":end}
            }})
        };
        let expected = json!([{"start":3,"end":8,"kind":1}]);
        for (encoding, end) in [
            (PositionEncoding::Utf16, 5),
            (PositionEncoding::Utf8, 11),
            (PositionEncoding::Utf32, 3),
        ] {
            let values = json!([span(0, end), span(1, 1), span(end, 0), span(0, 200)]);
            assert_eq!(normalize(&buffer, encoding, &values).unwrap(), expected);
        }
        let mut invalid = span(0, 5);
        invalid["kind"] = json!(4);
        let values = json!([invalid, span(1, 5), span(0, 4), null]);
        assert_eq!(
            normalize(&buffer, PositionEncoding::Utf16, &values).unwrap(),
            json!([])
        );
        let many = Value::Array(vec![span(0, 5); MAX_HIGHLIGHTS + 1]);
        let limited = normalize(&buffer, PositionEncoding::Utf16, &many).unwrap();
        assert_eq!(limited.as_array().unwrap().len(), MAX_HIGHLIGHTS);
    }
}
