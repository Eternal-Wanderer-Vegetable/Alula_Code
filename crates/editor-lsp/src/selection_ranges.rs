use editor_buffer::{PositionEncoding, TextBuffer};
use serde_json::{json, Value};

use crate::{normalize_uri, LspPendingRequest, LspServer};

pub const MAX_SELECTION_POSITIONS: usize = 256;
const MAX_SELECTION_DEPTH: usize = 64;

impl LspServer {
    pub fn selection_ranges_async(
        &self,
        uri: &str,
        offsets: &[usize],
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/selectionRangeProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        if offsets.is_empty() || offsets.len() > MAX_SELECTION_POSITIONS {
            return Err("invalid selection count".into());
        }
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        let encoding = self.position_encoding();
        // send_request handles a single "position"; "positions" must already
        // use the negotiated encoding. Never omit an individual cursor.
        let positions: Vec<_> = offsets
            .iter()
            .map(|&offset| {
                let (line, character) = buffer
                    .encoded_position(offset, encoding)
                    .ok_or("invalid UTF-16 selection offset")?;
                Ok(json!({"line":line, "character":character}))
            })
            .collect::<Result<_, &str>>()?;
        self.send_request(
            "textDocument/selectionRange",
            json!({"textDocument":{"uri":normalize_uri(uri)}, "positions":positions}),
            true,
        )
        .map(Some)
    }

    pub fn selection_ranges_utf16(
        &self,
        uri: &str,
        response: &Value,
        offsets: &[usize],
    ) -> Result<Value, String> {
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        Ok(normalize(&buffer, self.position_encoding(), response, offsets).unwrap_or(Value::Null))
    }
}

/// On malformed results, let the editor fall back for the entire selection set.
/// Partial chains for a subset of cursors would change the active selection.
fn normalize(
    buffer: &TextBuffer,
    encoding: PositionEncoding,
    response: &Value,
    offsets: &[usize],
) -> Option<Value> {
    let items = response.as_array()?;
    if items.len() != offsets.len() || items.is_empty() || items.len() > MAX_SELECTION_POSITIONS {
        return None;
    }
    let offset = |point: &Value| {
        let line = point["line"].as_u64()?;
        let column = point["character"].as_u64()?;
        let value = buffer.offset_at_encoded_position(line, column, encoding)?;
        (buffer.encoded_position(value, encoding)? == (line, column)).then_some(value)
    };
    let mut chains = Vec::with_capacity(items.len());
    for (item, &caret) in items.iter().zip(offsets) {
        let mut node = item;
        let mut inner = (caret, caret);
        let mut chain = Vec::new();
        for _ in 0..MAX_SELECTION_DEPTH {
            let start = offset(&node["range"]["start"])?;
            let end = offset(&node["range"]["end"])?;
            if start > inner.0 || end < inner.1 {
                return None;
            }
            // Empty leaves and adjacent duplicates do not expand the selection.
            if (start, end) != inner {
                chain.push(json!({"start":start,"end":end}));
                inner = (start, end);
            }
            match node.get("parent") {
                None | Some(Value::Null) => break,
                Some(parent) => node = parent,
            }
        }
        if chain.is_empty() {
            return None;
        }
        chains.push(Value::Array(chain));
    }
    Some(Value::Array(chains))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_repeated_leaves_and_require_a_valid_chain_for_every_cursor() {
        let buffer = TextBuffer::open("\u{feff}\r\n🌟abc\r\nend");
        let range = |line, start, end| {
            json!({
                "start":{"line":line,"character":start},
                "end":{"line":line,"character":end},
            })
        };
        for (encoding, width) in [
            (PositionEncoding::Utf8, 4),
            (PositionEncoding::Utf16, 2),
            (PositionEncoding::Utf32, 1),
        ] {
            let name = range(1, width, width + 3);
            let parent = json!({
                "start":{"line":1,"character":0}, "end":{"line":2,"character":3}
            });
            let payload = json!([{
                "range":range(1,width+1,width+1),
                "parent":{"range": name,"parent":{"range":name,"parent":{"range":parent}}}
            },{"range":range(1,0,width)}]);
            let result = normalize(&buffer, encoding, &payload, &[6, 3]).unwrap();
            assert_eq!(
                result,
                json!([
                    [{"start":5,"end":8},{"start":3,"end":13}],
                    [{"start":3,"end":5}]
                ])
            );
            assert!(normalize(&buffer, encoding, &payload, &[3, 6]).is_none());
            assert!(normalize(&buffer, encoding, &payload, &[6]).is_none());
        }
        for invalid in [
            json!([{"range":range(1,1,3)}]),
            json!([{"range":range(1,2,99)}]),
            json!([{"range":range(1,0,5),"parent":{"range":range(1,2,5)}}]),
            json!([{"range":range(1,2,2)}]),
            Value::Null,
        ] {
            assert!(normalize(&buffer, PositionEncoding::Utf16, &invalid, &[5]).is_none());
        }
    }
}
