use editor_buffer::PositionEncoding;
use serde_json::{json, Value};

use crate::document_sync::{Position, Range};
use crate::positions::convert_position;
use crate::{normalize_uri, LspPendingRequest, LspServer};

const MAX_ACTION_DIAGNOSTICS: usize = 64;
pub const MAX_CODE_ACTION_BYTES: usize = 256 * 1024;
const MAX_ACTION_LIST_BYTES: usize = 1024 * 1024;
const MAX_CODE_ACTIONS: usize = 128;

pub(crate) const CODE_ACTION_KINDS: &[&str] = &[
    "",
    "quickfix",
    "refactor",
    "refactor.extract",
    "refactor.inline",
    "refactor.rewrite",
    "source",
    "source.organizeImports",
    "source.fixAll",
];

impl LspServer {
    /// A supported provider reports whether the server may resolve an action.
    pub fn code_action_provider(&self) -> Option<bool> {
        let capabilities = self.shared.server_capabilities.lock().ok()?;
        let provider = capabilities
            .as_ref()?
            .pointer("/capabilities/codeActionProvider")?;
        if provider == true {
            return Some(false);
        }
        provider
            .as_object()
            .map(|options| options.get("resolveProvider").and_then(Value::as_bool) == Some(true))
    }

    pub fn code_actions_async(
        &self,
        uri: &str,
        start_offset: usize,
        end_offset: usize,
        version: u64,
        only: Option<&str>,
        automatic: bool,
    ) -> Result<Option<LspPendingRequest>, String> {
        if self.code_action_provider().is_none() {
            return Ok(None);
        }
        let uri = normalize_uri(uri);
        let document = self
            .shared
            .documents
            .lock()
            .map_err(|_| "cannot lock code action document")?
            .get(&uri)
            .cloned()
            .ok_or("code action requires a synchronized document")?;
        if document.version as u64 != version {
            return Ok(None);
        }
        let encoding = self.position_encoding();
        let position = |offset| {
            document
                .buffer
                .encoded_position(offset, encoding)
                .map(|(line, character)| Position { line, character })
                .ok_or("invalid code action selection")
        };
        let range = Range {
            start: position(start_offset)?,
            end: position(end_offset)?,
        };
        let diagnostics = self
            .shared
            .diagnostics
            .lock()
            .map_err(|_| "cannot lock diagnostics")?;
        let diagnostics = diagnostics
            .for_code_action(&uri, document.version)
            .filter_map(|diagnostic| {
                let convert = |line, character| {
                    convert_position(
                        &document.buffer,
                        Position { line, character },
                        PositionEncoding::Utf16,
                        encoding,
                    )
                };
                let start = convert(diagnostic.line, diagnostic.character)?;
                let end = convert(
                    diagnostic.end_line.unwrap_or(diagnostic.line),
                    diagnostic.end_character.unwrap_or(diagnostic.character),
                )?;
                let pair = |position: Position| (position.line, position.character);
                if pair(end) < pair(range.start) || pair(start) > pair(range.end) {
                    return None;
                }
                let mut payload = json!({
                    "range": Range { start, end },
                    "severity": diagnostic.severity,
                    "message": diagnostic.message,
                });
                if let Some(source) = &diagnostic.source {
                    payload["source"] = json!(source);
                }
                if let Some(code) = &diagnostic.code {
                    payload["code"] = json!(code);
                }
                if let Some(data) = &diagnostic.action_data {
                    payload["data"] = data.clone();
                }
                Some(payload)
            })
            .take(MAX_ACTION_DIAGNOSTICS)
            .collect::<Vec<_>>();

        let mut context =
            json!({"diagnostics": diagnostics, "triggerKind": if automatic {2} else {1}});
        if let Some(kind) = only {
            context["only"] = json!([kind]);
        }
        self.send_request(
            "textDocument/codeAction",
            json!({"textDocument":{"uri":uri},"range":range,"context":context}),
            true,
        )
        .map(Some)
    }

    pub fn code_action_list(&self, response: Value) -> Result<Value, String> {
        let entries = match response {
            Value::Null => Vec::new(),
            Value::Array(entries) => entries,
            _ => return Err("invalid code action list".into()),
        };
        let mut bytes_left = MAX_ACTION_LIST_BYTES;
        let items = entries
            .into_iter()
            .take(MAX_CODE_ACTIONS)
            .filter_map(|action| {
                let title = action["title"].as_str().filter(|title| !title.is_empty())?;
                let serialized = serde_json::to_string(&action).ok()?;
                if serialized.len() > bytes_left.min(MAX_CODE_ACTION_BYTES) {
                    return None;
                }
                bytes_left -= serialized.len();
                Some(json!({
                    "title": title,
                    "kind": action["kind"].as_str(),
                    "preferred": action["isPreferred"] == true,
                    "disabled": action.pointer("/disabled/reason").and_then(Value::as_str),
                    "action": serialized,
                }))
            })
            .collect::<Vec<_>>();
        Ok(json!(items))
    }

    pub fn code_action_requires_resolve(&self, action: &Value) -> bool {
        self.code_action_provider() == Some(true)
            && action["disabled"].is_null()
            && !action["command"].is_string()
            && action["edit"].is_null()
            && (action["command"].is_null() || !action["data"].is_null())
    }

    pub fn code_action_resolve_async(&self, action: Value) -> Result<LspPendingRequest, String> {
        self.send_request("codeAction/resolve", action, true)
    }

    /// Normalize the selected action's edit before exposing it to the workbench.
    pub fn code_action_result(&self, action: Value) -> Result<Value, String> {
        if serde_json::to_vec(&action).map_or(true, |bytes| bytes.len() > MAX_CODE_ACTION_BYTES) {
            return Err("code action result is too large".into());
        }
        if !action["title"].is_string() {
            return Err("invalid code action".into());
        }
        if let Some(disabled) = action.get("disabled").filter(|value| value.is_object()) {
            return Err(disabled["reason"]
                .as_str()
                .unwrap_or("code action is disabled")
                .into());
        }
        let command = if action["command"].is_string() {
            Some(json!({"command":action["command"],"arguments":action["arguments"]}))
        } else {
            action
                .get("command")
                .filter(|value| value.is_object())
                .cloned()
        };
        let edit = self.rename_edit_utf16(action["edit"].clone())?;
        Ok(json!({"edit": edit, "command": command}))
    }

    pub fn execute_code_action_command(
        &self,
        command: &str,
        arguments: Vec<Value>,
    ) -> Result<LspPendingRequest, String> {
        self.send_language_command(command, arguments, true)
    }
}
