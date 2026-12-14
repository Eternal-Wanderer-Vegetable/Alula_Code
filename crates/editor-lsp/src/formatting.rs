use editor_buffer::PositionEncoding;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::document_sync::{Position, Range};
use crate::{normalize_uri, LspPendingRequest, LspServer};

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FormattingOptions {
    pub tab_size: u32,
    pub insert_spaces: bool,
    pub trim_trailing_whitespace: bool,
    pub insert_final_newline: bool,
    pub trim_final_newlines: bool,
}

pub enum FormattingTarget {
    Document,
    Range(usize, usize),
    OnType { offset: usize, character: String },
}

impl LspServer {
    pub fn formatting_provider(&self, selection: bool) -> bool {
        let key = if selection {
            "documentRangeFormattingProvider"
        } else {
            "documentFormattingProvider"
        };
        self.shared.server_capabilities.lock().is_ok_and(|caps| {
            caps.as_ref()
                .and_then(|value| value["capabilities"].get(key))
                .is_some_and(|value| value == true || value.is_object())
        })
    }

    pub fn formatting_trigger_characters(&self) -> Vec<String> {
        let Ok(capabilities) = self.shared.server_capabilities.lock() else {
            return Vec::new();
        };
        let Some(options) = capabilities
            .as_ref()
            .and_then(|caps| caps.pointer("/capabilities/documentOnTypeFormattingProvider"))
        else {
            return Vec::new();
        };
        let mut characters = Vec::new();
        for character in std::iter::once(&options["firstTriggerCharacter"])
            .chain(
                options["moreTriggerCharacter"]
                    .as_array()
                    .into_iter()
                    .flatten(),
            )
            .filter_map(Value::as_str)
            .filter(|character| character.chars().count() == 1)
            .take(32)
        {
            if !characters.iter().any(|previous| previous == character) {
                characters.push(character.to_owned());
            }
        }
        characters
    }

    pub fn format_async(
        &self,
        uri: &str,
        target: FormattingTarget,
        options: FormattingOptions,
    ) -> Result<Option<LspPendingRequest>, String> {
        let supported = match &target {
            FormattingTarget::Document => self.formatting_provider(false),
            FormattingTarget::Range(..) => self.formatting_provider(true),
            FormattingTarget::OnType { character, .. } => {
                self.formatting_trigger_characters().contains(character)
            }
        };
        if !supported {
            return Ok(None);
        }
        let uri = normalize_uri(uri);
        let mut params = json!({"textDocument":{"uri":uri}, "options":options});
        let position = |offset, encoding| {
            let documents = self
                .shared
                .documents
                .lock()
                .map_err(|_| "cannot lock formatting document")?;
            let document = documents
                .get(&uri)
                .ok_or("formatting document is unavailable")?;
            document
                .buffer
                .encoded_position(offset, encoding)
                .map(|(line, character)| Position { line, character })
                .ok_or("invalid formatting range")
        };
        let method = match target {
            FormattingTarget::Document => "textDocument/formatting",
            FormattingTarget::Range(start, end) => {
                let encoding = self.position_encoding();
                params["range"] = json!(Range {
                    start: position(start, encoding)?,
                    end: position(end, encoding)?,
                });
                "textDocument/rangeFormatting"
            }
            FormattingTarget::OnType { offset, character } => {
                // send_request encodes this standard position field.
                params["position"] = json!(position(offset, PositionEncoding::Utf16)?);
                params["ch"] = json!(character);
                "textDocument/onTypeFormatting"
            }
        };
        self.send_request(method, params, true).map(Some)
    }

    pub fn formatting_edits_utf16(&self, uri: String, response: Value) -> Result<Value, String> {
        let edits = match response {
            Value::Null => return Ok(json!([])),
            Value::Array(items) if items.len() <= 16_384 => items,
            _ => return Err("invalid or oversized list of formatting edits".into()),
        };
        let mut workspace = self.rename_edit_utf16(json!({"changes": {&uri: edits}}))?;
        let changes = workspace["changes"][&uri].take();
        if serde_json::to_vec(&changes).map_or(true, |bytes| bytes.len() > 2 * 1024 * 1024) {
            return Err("formatting edits exceed the response budget".into());
        }
        Ok(changes)
    }
}
