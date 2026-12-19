use std::sync::atomic::Ordering;

use editor_buffer::{PositionEncoding, TextBuffer};
use serde_json::{json, Value};

use crate::document_sync::{Position, Range};
use crate::positions::{convert_position, PositionResolver};
use crate::{normalize_uri, LspPendingRequest, LspServer};

pub const MAX_CODE_LENS_ITEM_BYTES: usize = 16 * 1024;
pub(crate) const SHOW_REFERENCES: &str = "rust-analyzer.showReferences";
const MAX_CODE_LENS_LIST_BYTES: usize = 1024 * 1024;
const MAX_CODE_LENSES: usize = 4096;

impl LspServer {
    pub fn code_lens_provider(&self) -> Option<(bool, u64)> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/codeLensProvider")?;
        if !provider.is_object() && *provider != true {
            return None;
        }
        Some((
            provider["resolveProvider"].as_bool() == Some(true),
            self.shared.code_lens_revision.load(Ordering::Acquire),
        ))
    }

    pub fn code_lenses_async(&self, uri: &str) -> Result<Option<LspPendingRequest>, String> {
        if self.code_lens_provider().is_none() {
            return Ok(None);
        }
        self.send_request(
            "textDocument/codeLens",
            json!({"textDocument": {"uri": normalize_uri(uri)}}),
            true,
        )
        .map(Some)
    }

    pub fn resolve_code_lens_async(
        &self,
        uri: &str,
        mut item: Value,
    ) -> Result<Option<LspPendingRequest>, String> {
        if !self
            .code_lens_provider()
            .is_some_and(|(resolve, _)| resolve)
        {
            return Ok(None);
        }
        let document = self.code_lens_document(uri)?;
        convert_item(
            &document,
            &mut item,
            PositionEncoding::Utf16,
            self.position_encoding(),
        )
        .ok_or("invalid CodeLens range")?;
        self.send_request("codeLens/resolve", item, true).map(Some)
    }

    pub fn execute_code_lens_command(
        &self,
        command: &str,
        arguments: Vec<Value>,
    ) -> Result<Option<LspPendingRequest>, String> {
        // rust-analyzer's experimental commands belong to the editor. Never
        // forward one to workspace/executeCommand, even if advertised there.
        if self.code_lens_provider().is_none() || command.starts_with("rust-analyzer.") {
            return Ok(None);
        }
        self.send_language_command(command, arguments, true)
            .map(Some)
    }

    pub fn code_lenses_utf16(&self, uri: &str, response: Value) -> Result<Value, String> {
        let items = match response {
            Value::Null => return Ok(json!([])),
            Value::Array(items) => items,
            _ => return Err("invalid CodeLens list".into()),
        };
        let document = self.code_lens_document(uri)?;
        let encoding = self.position_encoding();
        let mut resolver = PositionResolver::new(&self.shared);
        let mut bytes = 2;
        let mut result = Vec::new();
        for mut item in items {
            if convert_item(&document, &mut item, encoding, PositionEncoding::Utf16).is_none() {
                continue;
            }
            let Ok(serialized) = serde_json::to_vec(&item) else {
                continue;
            };
            if serialized.len() > MAX_CODE_LENS_ITEM_BYTES {
                continue;
            }
            if normalize_client_command(&mut item, uri, &document, encoding, &mut resolver)
                .is_none()
            {
                continue;
            }
            bytes += serialized.len() + 1;
            if result.len() >= MAX_CODE_LENSES || bytes > MAX_CODE_LENS_LIST_BYTES {
                break;
            }
            result.push(item);
        }
        Ok(Value::Array(result))
    }

    pub fn resolved_code_lens_utf16(&self, uri: &str, mut item: Value) -> Result<Value, String> {
        let document = self.code_lens_document(uri)?;
        if convert_item(
            &document,
            &mut item,
            self.position_encoding(),
            PositionEncoding::Utf16,
        )
        .is_none()
            || item.get("command").is_none()
            || serde_json::to_vec(&item).map_or(true, |data| data.len() > MAX_CODE_LENS_ITEM_BYTES)
        {
            return Err("invalid resolved CodeLens".into());
        }
        normalize_client_command(
            &mut item,
            uri,
            &document,
            self.position_encoding(),
            &mut PositionResolver::new(&self.shared),
        )
        .ok_or("unsupported or invalid client CodeLens command")?;
        Ok(item)
    }

    fn code_lens_document(&self, uri: &str) -> Result<TextBuffer, String> {
        self.shared
            .documents
            .lock()
            .map_err(|_| "cannot lock CodeLens document")?
            .get(&normalize_uri(uri))
            .map(|document| document.buffer.clone())
            .ok_or_else(|| "CodeLens document is unavailable".into())
    }
}

/// The anchor and locations in this one supported client command use the
/// negotiated LSP position encoding too. All other command data stays opaque.
fn normalize_client_command(
    item: &mut Value,
    uri: &str,
    document: &TextBuffer,
    encoding: PositionEncoding,
    resolver: &mut PositionResolver<'_>,
) -> Option<()> {
    let Some(name) = item.pointer("/command/command").and_then(Value::as_str) else {
        return Some(());
    };
    if name != SHOW_REFERENCES {
        return (!name.starts_with("rust-analyzer.")).then_some(());
    }
    let args = item["command"]["arguments"].as_array_mut()?;
    let [source, anchor, locations] = args.as_mut_slice() else {
        return None;
    };
    let source = normalize_uri(source.as_str()?);
    if source != normalize_uri(uri) || !source.starts_with("file:///") {
        return None;
    }
    let convert =
        |point: Position| convert_position(document, point, encoding, PositionEncoding::Utf16);
    *anchor = json!(convert(serde_json::from_value(anchor.clone()).ok()?)?);
    let locations = locations.as_array_mut()?;
    if locations.is_empty() {
        return None;
    }
    for target in locations {
        let path = target["uri"].as_str()?;
        if !path.starts_with("file:///") {
            return None;
        }
        let range: Range = serde_json::from_value(target["range"].clone()).ok()?;
        if (range.start.line, range.start.character) > (range.end.line, range.end.character) {
            return None;
        }
        let range = if normalize_uri(path) == source {
            Range {
                start: convert(range.start)?,
                end: convert(range.end)?,
            }
        } else {
            resolver.utf16_range(path, range)?
        };
        target["range"] = json!(range);
    }
    Some(())
}

fn convert_item(
    document: &TextBuffer,
    item: &mut Value,
    from: PositionEncoding,
    to: PositionEncoding,
) -> Option<()> {
    let object = item.as_object_mut()?;
    let range: Range = serde_json::from_value(object.get("range")?.clone()).ok()?;
    if range.start.line != range.end.line || range.start.character > range.end.character {
        return None;
    }
    let start = convert_position(document, range.start, from, to)?;
    let end = convert_position(document, range.end, from, to)?;
    *object.get_mut("range")? = json!(Range { start, end });
    if !object.get("command").is_some_and(valid_command) {
        object.remove("command");
    }
    Some(())
}

fn valid_command(command: &Value) -> bool {
    command["title"]
        .as_str()
        .is_some_and(|title| !title.is_empty() && title.len() <= 512)
        && command["command"]
            .as_str()
            .is_some_and(|name| !name.is_empty() && name.len() <= 256)
        && command.get("arguments").is_none_or(Value::is_array)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn client_references_use_utf16_and_reject_foreign_anchors_or_run_commands() {
        let buffer = TextBuffer::open("\u{feff}😀Shape\r\n😀impl\r\n");
        let uri = "file:///src/lib.rs";
        let shared = crate::Shared::new();
        let mut resolver = PositionResolver::new(&shared);
        let mut lens = json!({"command": {
            "command": SHOW_REFERENCES, "arguments": [uri, {"line":0,"character":7}, [{
                "uri":uri, "range":{"start":{"line":1,"character":4},"end":{"line":1,"character":8}}
            }]]
        }});
        let mut check = |item: &mut Value| {
            normalize_client_command(item, uri, &buffer, PositionEncoding::Utf8, &mut resolver)
        };
        let mut malformed = lens.clone();
        malformed["command"]["arguments"][1]["character"] = json!(5);
        assert_eq!(check(&mut malformed), None);
        assert_eq!(check(&mut lens), Some(()));
        let args = &mut lens["command"]["arguments"];
        assert_eq!(args[1]["character"], 3);
        assert_eq!(args[2][0]["range"]["start"]["character"], 2);
        assert_eq!(args[2][0]["range"]["end"]["character"], 6);
        args[0] = json!("file:///another.rs");
        assert_eq!(check(&mut lens), None);
        lens["command"]["command"] = json!("rust-analyzer.runSingle");
        assert_eq!(check(&mut lens), None);
    }

    #[test]
    fn code_lens_range_round_trips_utf16_in_emoji_and_crlf() {
        let buffer = TextBuffer::open("\u{feff}a😀b\r\nnext\r\n");
        let mut item = json!({
            "range":{"start":{"line":0,"character":8},"end":{"line":0,"character":9}},
            "data":{"token":"opaque"}
        });
        assert_eq!(
            convert_item(
                &buffer,
                &mut item,
                PositionEncoding::Utf8,
                PositionEncoding::Utf16
            ),
            Some(())
        );
        assert_eq!(item["range"]["start"]["character"], 4);
        assert_eq!(item["range"]["end"]["character"], 5);
        assert_eq!(item["data"]["token"], "opaque");
        assert_eq!(
            convert_item(
                &buffer,
                &mut item,
                PositionEncoding::Utf16,
                PositionEncoding::Utf8
            ),
            Some(())
        );
        assert_eq!(item["range"]["start"]["character"], 8);
        item["range"]["start"]["character"] = json!(6);
        assert_eq!(
            convert_item(
                &buffer,
                &mut item,
                PositionEncoding::Utf8,
                PositionEncoding::Utf16
            ),
            None
        );
        item["range"]["start"]["character"] = json!(8);
        item["range"]["end"]["line"] = json!(1);
        assert_eq!(
            convert_item(
                &buffer,
                &mut item,
                PositionEncoding::Utf8,
                PositionEncoding::Utf16
            ),
            None
        );
    }
}
