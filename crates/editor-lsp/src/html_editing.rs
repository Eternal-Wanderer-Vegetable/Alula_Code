use editor_buffer::{PositionEncoding, TextBuffer};
use serde_json::{json, Value};

use crate::{document_sync::Range, normalize_uri, LspServer};

impl LspServer {
    pub fn html_linked_editing(
        &self,
        uri: &str,
        document: &TextBuffer,
        offset: usize,
    ) -> Result<Value, String> {
        let result =
            self.html_position_request(uri, document, offset, "textDocument/linkedEditingRange")?;
        let Some(ranges) = result["ranges"].as_array() else {
            return Ok(Value::Null);
        };
        if ranges.len() != 2 {
            return Ok(Value::Null);
        }
        let encoding = self.position_encoding();
        let range_offsets = |item: &Value| {
            let range = serde_json::from_value::<Range>(item.clone()).ok()?;
            if range.start.line != range.end.line {
                return None;
            }
            let start = document.offset_at_encoded_position(
                range.start.line,
                range.start.character,
                encoding,
            )?;
            let end = document.offset_at_encoded_position(
                range.end.line,
                range.end.character,
                encoding,
            )?;
            (start <= end && end - start <= 256).then_some((start, end))
        };
        let Some((first, second)) = range_offsets(&ranges[0]).zip(range_offsets(&ranges[1])) else {
            return Ok(Value::Null);
        };
        let (leading, trailing) = if first.0 <= second.0 {
            (first, second)
        } else {
            (second, first)
        };
        if leading.1 > trailing.0 || leading == trailing {
            return Ok(Value::Null);
        }
        Ok(json!({"ranges": [[leading.0, leading.1], [trailing.0, trailing.1]]}))
    }

    pub fn html_closing_tag(
        &self,
        uri: &str,
        document: &TextBuffer,
        offset: usize,
    ) -> Result<Value, String> {
        let result = self.html_position_request(uri, document, offset, "html/autoInsert")?;
        Ok(result
            .as_str()
            .filter(|text| text.len() <= 1024)
            .map_or(Value::Null, |text| json!(text)))
    }

    fn html_position_request(
        &self,
        uri: &str,
        document: &TextBuffer,
        offset: usize,
        method: &str,
    ) -> Result<Value, String> {
        let Some((line, character)) = document.encoded_position(offset, PositionEncoding::Utf16)
        else {
            return Ok(Value::Null);
        };
        self.request(
            method,
            json!({
                "textDocument": {"uri": normalize_uri(uri)},
                "position": {"line": line, "character": character},
                "kind": "autoClose"
            }),
            1500,
        )
    }
}
