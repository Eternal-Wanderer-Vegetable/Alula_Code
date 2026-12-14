use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::document_sync::Range;
use crate::{normalize_uri, LspServer};

const MAX_LINKS: usize = 1024;
const MAX_TARGET_BYTES: usize = 4096;

#[derive(Deserialize)]
struct DocumentLink {
    range: Range,
    target: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DocumentLinkOffset {
    uri: String,
    is_web: bool,
    start_utf16: usize,
    end_utf16: usize,
}

impl LspServer {
    pub fn configure_html_document(&self, uri: &str, settings: Value) -> Result<(), String> {
        self.configure_document_language(uri, "html", settings)
    }

    pub fn configure_document_language(
        &self,
        uri: &str,
        section: &str,
        settings: Value,
    ) -> Result<(), String> {
        self.send_message(&json!({
            "jsonrpc": "2.0",
            "method": "workspace/didChangeConfiguration",
            "params": {"settings": {"uri": normalize_uri(uri), (section): settings}}
        }))
    }

    pub fn document_link_offsets(
        &self,
        uri: &str,
        timeout_ms: u64,
    ) -> Result<Vec<DocumentLinkOffset>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "cannot read server capabilities")?
            .as_ref()
            .and_then(|caps| caps.pointer("/capabilities/documentLinkProvider"))
            .is_some_and(|provider| provider.is_object() || *provider == true);
        if !supported {
            return Ok(Vec::new());
        }
        let uri = normalize_uri(uri);
        let document = self
            .shared
            .documents
            .lock()
            .map_err(|_| "cannot lock the link source document")?
            .get(&uri)
            .map(|document| document.buffer.clone())
            .ok_or("link source document is unavailable")?;
        let response = self.request(
            "textDocument/documentLink",
            json!({"textDocument": {"uri": uri}}),
            timeout_ms,
        )?;
        Ok(parse_links(&document, self.position_encoding(), response))
    }
}

fn parse_links(
    document: &editor_buffer::TextBuffer,
    encoding: editor_buffer::PositionEncoding,
    response: Value,
) -> Vec<DocumentLinkOffset> {
    let Value::Array(items) = response else {
        return Vec::new();
    };
    items
        .into_iter()
        .take(MAX_LINKS)
        .filter_map(|item| {
            let link = serde_json::from_value::<DocumentLink>(item).ok()?;
            let is_web = link.target.starts_with("https://") || link.target.starts_with("http://");
            if link.target.len() > MAX_TARGET_BYTES
                || (!is_web && !link.target.starts_with("file://"))
            {
                return None;
            }
            let offset = |position: crate::document_sync::Position| {
                document.offset_at_encoded_position(position.line, position.character, encoding)
            };
            let start_utf16 = offset(link.range.start)?;
            let end_utf16 = offset(link.range.end)?;
            (start_utf16 < end_utf16).then_some(DocumentLinkOffset {
                uri: link.target,
                is_web,
                start_utf16,
                end_utf16,
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use editor_buffer::{PositionEncoding, TextBuffer};

    #[test]
    fn link_offsets_preserve_bom_emoji_and_crlf_coordinates() {
        let text = "\u{feff}<p>\r\n😀<a href=\"sub.html\">x</a>\r\n";
        let buffer = TextBuffer::open(text);
        let response = |start, end| {
            json!([{
                "range": {"start": {"line": 1, "character": start}, "end": {"line": 1, "character": end}},
                "target": "file:///workspace/sub.html",
            }, {
                "range": {"start": {"line": 1, "character": start}, "end": {"line": 1, "character": end}},
                "target": "javascript:void(0)",
            }])
        };
        for (encoding, positions) in [
            (PositionEncoding::Utf16, (11, 19)),
            (PositionEncoding::Utf8, (13, 21)),
        ] {
            let links = parse_links(&buffer, encoding, response(positions.0, positions.1));
            assert_eq!(links.len(), 1);
            let start = text
                .split("sub.html")
                .next()
                .unwrap()
                .encode_utf16()
                .count();
            assert_eq!(
                (links[0].start_utf16, links[0].end_utf16),
                (start, start + 8)
            );
        }
    }
}
