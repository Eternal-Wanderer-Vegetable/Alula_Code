//! Negotiated text synchronization for each document published to a server.

use std::collections::HashMap;

use editor_buffer::{PositionEncoding, TextBuffer, TextOp};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::{normalize_uri, LspServer};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum SyncKind {
    #[default]
    None,
    Full,
    Incremental,
}

#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct DocumentProtocol {
    pub(crate) encoding: PositionEncoding,
    change: SyncKind,
    open_close: bool,
    save: Option<bool>,
}

impl DocumentProtocol {
    pub(crate) fn from_initialize(result: &Value) -> Result<Self, String> {
        let encoding = match result.pointer("/capabilities/positionEncoding") {
            None => PositionEncoding::Utf16,
            Some(value) => match value.as_str() {
                Some("utf-8") => PositionEncoding::Utf8,
                Some("utf-16") => PositionEncoding::Utf16,
                Some("utf-32") => PositionEncoding::Utf32,
                _ => return Err("server selected an unsupported position encoding".into()),
            },
        };
        let sync = &result["capabilities"]["textDocumentSync"];
        let kind = |value: &Value| match value.as_u64() {
            Some(1) => SyncKind::Full,
            Some(2) => SyncKind::Incremental,
            _ => SyncKind::None,
        };
        if sync.is_number() {
            let change = kind(sync);
            // Numeric capabilities predate individual open, close and save
            // flags. Continue sending them to these servers.
            let enabled = change != SyncKind::None;
            return Ok(Self {
                encoding,
                change,
                open_close: enabled,
                save: enabled.then_some(false),
            });
        }
        let save = match &sync["save"] {
            Value::Bool(true) => Some(false),
            Value::Object(_) => Some(sync["save"]["includeText"] == true),
            _ => None,
        };
        Ok(Self {
            encoding,
            change: kind(&sync["change"]),
            open_close: sync["openClose"] == true,
            save,
        })
    }
}

pub(crate) type Documents = HashMap<String, SyncedDocument>;

#[derive(Clone)]
pub(crate) struct SyncedDocument {
    pub(crate) version: i64,
    pub(crate) buffer: TextBuffer,
    language: String,
}

fn snapshot(buffer: &TextBuffer) -> TextBuffer {
    let mut copy = buffer.clone();
    // Only the synchronized text is needed. Drop the editor's disk baseline.
    copy.mark_saved();
    copy
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
pub(crate) struct Position {
    pub(crate) line: u64,
    pub(crate) character: u64,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
pub(crate) struct Range {
    pub(crate) start: Position,
    pub(crate) end: Position,
}

fn wire_position(
    buffer: &TextBuffer,
    offset: usize,
    encoding: PositionEncoding,
) -> Option<Position> {
    let (line, character) = buffer.encoded_position(offset, encoding)?;
    Some(Position { line, character })
}

#[derive(Serialize)]
struct Change<'a> {
    #[serde(skip_serializing_if = "Option::is_none")]
    range: Option<Range>,
    text: &'a str,
}

fn incremental_changes<'a>(
    mut before: TextBuffer,
    ops: &'a [TextOp],
    encoding: PositionEncoding,
) -> Option<Vec<Change<'a>>> {
    let mut changes = Vec::with_capacity(ops.len());
    for op in ops {
        let (start, end, text) = match op {
            TextOp::Insert { offset_utf16, text } => (*offset_utf16, *offset_utf16, text.as_str()),
            TextOp::Delete {
                offset_utf16,
                len_utf16,
            } => (*offset_utf16, offset_utf16.checked_add(*len_utf16)?, ""),
        };
        changes.push(Change {
            range: Some(Range {
                start: wire_position(&before, start, encoding)?,
                end: wire_position(&before, end, encoding)?,
            }),
            text,
        });
        before.apply(op).ok()?;
    }
    Some(changes)
}

impl LspServer {
    pub fn position_encoding(&self) -> PositionEncoding {
        self.shared
            .protocol
            .get()
            .copied()
            .unwrap_or_default()
            .encoding
    }

    pub(crate) fn document_snapshot(&self, uri: &str) -> Option<TextBuffer> {
        self.shared
            .documents
            .lock()
            .ok()?
            .get(&normalize_uri(uri))
            .map(|document| document.buffer.clone())
    }

    /// Publish the full current version when the client opens or reopens a
    /// document. The snapshot shares its Rope with the authoritative buffer.
    pub fn did_open_buffer(
        &self,
        uri: &str,
        language: &str,
        buffer: &TextBuffer,
    ) -> Result<(), String> {
        let version = i64::try_from(buffer.version()).map_err(|error| error.to_string())?;
        self.open_document(uri, language, version, buffer)
    }

    pub(crate) fn open_document(
        &self,
        uri: &str,
        language: &str,
        version: i64,
        buffer: &TextBuffer,
    ) -> Result<(), String> {
        let uri = normalize_uri(uri);
        let protocol = self.shared.protocol.get().copied().unwrap_or_default();
        let _update = self
            .shared
            .document_updates
            .lock()
            .map_err(|_| "document update lock poisoned")?;
        let current = self
            .shared
            .documents
            .lock()
            .map_err(|_| "document sync lock poisoned")?
            .get(&uri)
            .cloned();
        if let Some(current) = current {
            if current.language == language
                && current.version == version
                && current.buffer.same_text(buffer)
            {
                return Ok(());
            }
            self.forget_semantic_tokens(&uri);
            if protocol.open_close {
                self.close_notification(&uri)?;
            }
            self.shared
                .documents
                .lock()
                .map_err(|_| "document sync lock poisoned")?
                .remove(&uri);
        }
        if let Ok(mut diagnostics) = self.shared.diagnostics.lock() {
            diagnostics.reopen(&uri);
        }
        self.shared
            .documents
            .lock()
            .map_err(|_| "document sync lock poisoned")?
            .insert(
                uri.clone(),
                SyncedDocument {
                    version,
                    buffer: snapshot(buffer),
                    language: language.to_string(),
                },
            );
        if protocol.open_close {
            let sent = self.send_message(&json!({
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": {"textDocument": {
                    "uri": uri, "languageId": language, "version": version, "text": buffer.text(),
                }},
            }));
            if sent.is_err() {
                self.shared
                    .documents
                    .lock()
                    .map_err(|_| "document sync lock poisoned")?
                    .remove(&uri);
            }
            sent?;
        }
        Ok(())
    }

    /// Emit edits against the version the server last received. A failed
    /// notification leaves that version intact for a later full resync.
    pub fn did_change_document(
        &self,
        uri: &str,
        previous_version: u64,
        buffer: &TextBuffer,
        ops: &[TextOp],
    ) -> Result<(), String> {
        let version = i64::try_from(buffer.version()).map_err(|error| error.to_string())?;
        let previous_version =
            i64::try_from(previous_version).map_err(|error| error.to_string())?;
        self.change_document(uri, version, buffer, Some((previous_version, ops)))
    }

    pub(crate) fn change_document(
        &self,
        uri: &str,
        version: i64,
        buffer: &TextBuffer,
        delta: Option<(i64, &[TextOp])>,
    ) -> Result<(), String> {
        let uri = normalize_uri(uri);
        let protocol = self.shared.protocol.get().copied().unwrap_or_default();
        let _update = self
            .shared
            .document_updates
            .lock()
            .map_err(|_| "document update lock poisoned")?;
        let previous = self
            .shared
            .documents
            .lock()
            .map_err(|_| "document sync lock poisoned")?
            .get(&uri)
            .cloned();
        let Some(previous) = previous else {
            return Ok(());
        };
        if version <= previous.version {
            return Ok(());
        }
        let updated = SyncedDocument {
            version,
            buffer: snapshot(buffer),
            language: previous.language.clone(),
        };
        // The reader can receive diagnostics as soon as the notification
        // arrives. Publish the matching snapshot before writing and never
        // hold the snapshot lock during a pipe write.
        self.shared
            .documents
            .lock()
            .map_err(|_| "document sync lock poisoned")?
            .insert(uri.clone(), updated);
        let sent = (|| match protocol.change {
            SyncKind::None => Ok(()),
            SyncKind::Full => self.change_notification(
                &uri,
                version,
                &[Change {
                    range: None,
                    text: &buffer.text(),
                }],
            ),
            SyncKind::Incremental => {
                if let Some(changes) = delta
                    .filter(|(base, _)| *base == previous.version)
                    .and_then(|(_, ops)| {
                        incremental_changes(previous.buffer.clone(), ops, protocol.encoding)
                    })
                {
                    return self.change_notification(&uri, version, &changes);
                }
                let end = wire_position(
                    &previous.buffer,
                    previous.buffer.len_utf16(),
                    protocol.encoding,
                )
                .ok_or("cannot convert the previous document end")?;
                self.change_notification(
                    &uri,
                    version,
                    &[Change {
                        range: Some(Range {
                            start: Position {
                                line: 0,
                                character: 0,
                            },
                            end,
                        }),
                        text: &buffer.text(),
                    }],
                )
            }
        })();
        if sent.is_err() {
            self.shared
                .documents
                .lock()
                .map_err(|_| "document sync lock poisoned")?
                .insert(uri, previous);
        }
        sent
    }

    fn change_notification(
        &self,
        uri: &str,
        version: i64,
        changes: &[Change<'_>],
    ) -> Result<(), String> {
        self.send_message(&json!({
            "jsonrpc": "2.0", "method": "textDocument/didChange",
            "params": {"textDocument": {"uri": uri, "version": version}, "contentChanges": changes},
        }))
    }

    pub(crate) fn save_document(&self, uri: &str) -> Result<(), String> {
        let uri = normalize_uri(uri);
        let protocol = self.shared.protocol.get().copied().unwrap_or_default();
        let Some(include_text) = protocol.save else {
            return Ok(());
        };
        let _update = self
            .shared
            .document_updates
            .lock()
            .map_err(|_| "document update lock poisoned")?;
        let Some(document) = self.document_snapshot(&uri) else {
            return Ok(());
        };
        let mut params = json!({"textDocument": {"uri": uri}});
        if include_text {
            params["text"] = json!(document.text());
        }
        self.send_message(&json!({
            "jsonrpc": "2.0", "method": "textDocument/didSave", "params": params,
        }))
    }

    pub(crate) fn close_document(&self, uri: &str) -> Result<(), String> {
        let uri = normalize_uri(uri);
        let protocol = self.shared.protocol.get().copied().unwrap_or_default();
        let _update = self
            .shared
            .document_updates
            .lock()
            .map_err(|_| "document update lock poisoned")?;
        let removed = self
            .shared
            .documents
            .lock()
            .map_err(|_| "document sync lock poisoned")?
            .remove(&uri);
        self.forget_semantic_tokens(&uri);
        if let (Some(document), Ok(mut cache)) = (&removed, self.shared.diagnostics.lock()) {
            cache.close(&uri, document.version);
        }
        if removed.is_some() && protocol.open_close {
            self.close_notification(&uri)?;
        }
        Ok(())
    }

    fn close_notification(&self, uri: &str) -> Result<(), String> {
        self.send_message(&json!({
            "jsonrpc": "2.0", "method": "textDocument/didClose",
            "params": {"textDocument": {"uri": uri}},
        }))
    }
}
