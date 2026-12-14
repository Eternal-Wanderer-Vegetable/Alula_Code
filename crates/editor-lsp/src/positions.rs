//! Convert positions at the server boundary. Backend and FFI callers use UTF-16.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::Read;
use std::path::PathBuf;

use editor_buffer::{PositionEncoding, TextBuffer};
use percent_encoding::percent_decode_str;
use serde_json::Value;

use crate::document_sync::{Position, Range};
use crate::{
    normalize_uri, DefinitionTarget, DefinitionTargetRange, LspServer, Shared,
    WorkspaceSymbolLocation,
};

const MAX_FILE_BYTES: usize = 2 * 1024 * 1024;
const MAX_FILES_PER_RESPONSE: usize = 16;
const MAX_REFERENCE_DISK_FILES: usize = 512;
const MAX_REFERENCE_DISK_BYTES: usize = 32 * 1024 * 1024;

fn file_path(uri: &str) -> Option<PathBuf> {
    let file_uri = uri.strip_prefix("file://")?;
    let (host, path) = file_uri.split_once('/')?;
    if !host.is_empty() && !host.eq_ignore_ascii_case("localhost") {
        return None;
    }
    let path = path.split(['?', '#']).next()?;
    let path = format!("/{}", percent_decode_str(path).decode_utf8().ok()?);
    #[cfg(windows)]
    let path = {
        // Remote UNC authorities are never fetched just to decode a range.
        let bytes = path.as_bytes();
        if !matches!(bytes, [b'/', drive, b':', b'/', ..] if drive.is_ascii_alphabetic()) {
            return None;
        }
        path[1..].replace('/', "\\")
    };
    #[cfg(not(windows))]
    if path.starts_with("//") {
        return None;
    }
    let path = PathBuf::from(path);
    path.is_absolute().then_some(path)
}

fn read_target(uri: &str) -> Option<TextBuffer> {
    let mut bytes_left = MAX_FILE_BYTES;
    read_target_bounded(uri, &mut bytes_left)
}

fn read_target_bounded(uri: &str, bytes_left: &mut usize) -> Option<TextBuffer> {
    let max_bytes = MAX_FILE_BYTES.min(*bytes_left);
    let path = file_path(uri)?;
    let metadata = path.metadata().ok()?;
    if !metadata.is_file() || metadata.len() > max_bytes as u64 {
        return None;
    }
    let mut data = Vec::new();
    let read = File::open(path)
        .ok()?
        .take(max_bytes as u64 + 1)
        .read_to_end(&mut data);
    *bytes_left = bytes_left.saturating_sub(data.len());
    if read.is_err() || data.len() > max_bytes {
        return None;
    }
    let text = editor_doc::decode_file(&data, None).ok()?.text;
    Some(TextBuffer::open(&text))
}

pub(crate) fn convert_position(
    document: &TextBuffer,
    position: Position,
    from: PositionEncoding,
    to: PositionEncoding,
) -> Option<Position> {
    let offset = document.offset_at_encoded_position(position.line, position.character, from)?;
    let (line, character) = document.encoded_position(offset, to)?;
    Some(Position { line, character })
}

pub(crate) struct PositionResolver<'a> {
    shared: &'a Shared,
    encoding: PositionEncoding,
    files: HashMap<String, Option<TextBuffer>>,
}

impl<'a> PositionResolver<'a> {
    pub(crate) fn new(shared: &'a Shared) -> Self {
        Self {
            shared,
            encoding: shared.protocol.get().copied().unwrap_or_default().encoding,
            files: HashMap::new(),
        }
    }

    fn document(&mut self, uri: &str) -> Option<TextBuffer> {
        let uri = normalize_uri(uri);
        if let Some(open) = self.shared.documents.lock().ok()?.get(&uri) {
            return Some(open.buffer.clone());
        }
        if let Some(cached) = self.files.get(&uri) {
            return cached.clone();
        }
        if self.files.len() >= MAX_FILES_PER_RESPONSE {
            return None;
        }
        let document = read_target(&uri);
        self.files.insert(uri, document.clone());
        document
    }

    fn range(
        &mut self,
        uri: &str,
        range: Range,
        from: PositionEncoding,
        to: PositionEncoding,
    ) -> Option<Range> {
        if from == to {
            return Some(range);
        }
        let document = self.document(uri)?;
        let start = convert_position(&document, range.start, from, to)?;
        let end = convert_position(&document, range.end, from, to)?;
        ((start.line, start.character) <= (end.line, end.character)).then_some(Range { start, end })
    }

    pub(crate) fn utf16_range(&mut self, uri: &str, range: Range) -> Option<Range> {
        self.range(uri, range, self.encoding, PositionEncoding::Utf16)
    }

    pub(crate) fn item(&mut self, item: &mut Value, to_utf16: bool) -> Option<()> {
        if self.encoding == PositionEncoding::Utf16 {
            return Some(());
        }
        let uri = item["uri"].as_str()?.to_owned();
        let (from, to) = if to_utf16 {
            (self.encoding, PositionEncoding::Utf16)
        } else {
            (PositionEncoding::Utf16, self.encoding)
        };
        let range = self.range(
            &uri,
            serde_json::from_value(item["range"].clone()).ok()?,
            from,
            to,
        )?;
        let selection = self.range(
            &uri,
            serde_json::from_value(item["selectionRange"].clone()).ok()?,
            from,
            to,
        )?;
        item["range"] = serde_json::to_value(range).ok()?;
        item["selectionRange"] = serde_json::to_value(selection).ok()?;
        Some(())
    }
}

impl LspServer {
    pub(crate) fn encode_request_position(&self, params: &mut Value) -> Result<(), String> {
        let encoding = self.position_encoding();
        let (Some(uri), Some(position)) = (
            params.pointer("/textDocument/uri").and_then(Value::as_str),
            params.get("position"),
        ) else {
            return Ok(());
        };
        if encoding == PositionEncoding::Utf16 {
            return Ok(());
        }
        let document = self
            .document_snapshot(uri)
            .ok_or("document is not synchronized")?;
        let position = serde_json::from_value(position.clone()).map_err(|e| e.to_string())?;
        let position = convert_position(&document, position, PositionEncoding::Utf16, encoding)
            .ok_or("request position does not land on a character boundary")?;
        params["position"] = serde_json::to_value(position).map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn definition_targets_utf16(&self, targets: &mut Vec<DefinitionTarget>) {
        let mut resolver = PositionResolver::new(&self.shared);
        targets.retain_mut(|target| {
            let Some(range) = resolver.utf16_range(
                &target.uri,
                Range {
                    start: Position {
                        line: target.line,
                        character: target.character,
                    },
                    end: Position {
                        line: target.end_line,
                        character: target.end_character,
                    },
                },
            ) else {
                return false;
            };
            (target.line, target.character) = (range.start.line, range.start.character);
            (target.end_line, target.end_character) = (range.end.line, range.end.character);
            target.target_range = target.target_range.and_then(|extent| {
                let converted = resolver.utf16_range(
                    &target.uri,
                    Range {
                        start: Position {
                            line: extent.line,
                            character: extent.character,
                        },
                        end: Position {
                            line: extent.end_line,
                            character: extent.end_character,
                        },
                    },
                )?;
                Some(DefinitionTargetRange {
                    line: converted.start.line,
                    character: converted.start.character,
                    end_line: converted.end.line,
                    end_character: converted.end.character,
                })
            });
            true
        });
    }

    /// Resolve references file by file while keeping the provider's result order.
    /// The bounded disk path retains at most one decoded file at a time.
    pub fn reference_targets_utf16(&self, targets: &mut Vec<DefinitionTarget>) {
        let encoding = self.position_encoding();
        if encoding == PositionEncoding::Utf16 {
            return;
        }
        let mut by_file: Vec<_> = std::mem::take(targets).into_iter().enumerate().collect();
        by_file.sort_unstable_by(|(_, a), (_, b)| a.uri.cmp(&b.uri));
        let mut current_uri = String::new();
        let mut buffer = None;
        let mut files_left = MAX_REFERENCE_DISK_FILES;
        let mut bytes_left = MAX_REFERENCE_DISK_BYTES;
        by_file.retain_mut(|(_, target)| {
            let uri = &target.uri;
            if &current_uri != uri {
                current_uri.clone_from(uri);
                buffer = self.document_snapshot(uri).or_else(|| {
                    if files_left == 0 || bytes_left == 0 {
                        return None;
                    }
                    files_left -= 1;
                    read_target_bounded(&normalize_uri(uri), &mut bytes_left)
                });
            }
            let Some(document) = buffer.as_ref() else {
                return false;
            };
            let convert = |line, character| {
                convert_position(
                    document,
                    Position { line, character },
                    encoding,
                    PositionEncoding::Utf16,
                )
            };
            let Some(start) = convert(target.line, target.character) else {
                return false;
            };
            let Some(end) = convert(target.end_line, target.end_character) else {
                return false;
            };
            (target.line, target.character) = (start.line, start.character);
            (target.end_line, target.end_character) = (end.line, end.character);
            true
        });
        by_file.sort_unstable_by_key(|(index, _)| *index);
        targets.extend(by_file.into_iter().map(|(_, target)| target));
    }

    pub fn rename_edit_utf16(&self, mut response: Value) -> Result<Value, String> {
        if response.is_null() {
            return Ok(response);
        }
        let encoding = self.position_encoding();
        if encoding == PositionEncoding::Utf16 {
            return Ok(response);
        }
        let mut resolver = PositionResolver::new(&self.shared);
        let mut converted_targets = HashSet::new();
        let mut convert = |uri: &str, edits: &mut Vec<Value>| -> Result<(), String> {
            if edits.is_empty() {
                return Ok(());
            }
            let key = file_path(uri).ok_or("invalid rename target URI")?;
            let key = key.to_str().ok_or("invalid rename target path")?;
            let key = if cfg!(windows) {
                key.to_lowercase()
            } else {
                key.to_owned()
            };
            if !converted_targets.insert(key) {
                return Err("cannot decode successive rename edits to the same file".into());
            }
            let document = resolver.document(uri).ok_or("cannot read rename target")?;
            for edit in edits {
                let range: Range = serde_json::from_value(edit["range"].clone())
                    .map_err(|_| "invalid rename edit range")?;
                let convert_point = |point: Position| {
                    let converted =
                        convert_position(&document, point, encoding, PositionEncoding::Utf16)?;
                    let original =
                        convert_position(&document, converted, PositionEncoding::Utf16, encoding)?;
                    (original.line == point.line && original.character == point.character)
                        .then_some(converted)
                };
                let start = convert_point(range.start).ok_or("invalid rename start position")?;
                let end = convert_point(range.end).ok_or("invalid rename end position")?;
                edit["range"] = serde_json::json!(Range { start, end });
            }
            Ok(())
        };
        if let Some(changes) = response.get_mut("documentChanges") {
            let changes = changes
                .as_array_mut()
                .ok_or("invalid rename documentChanges")?;
            let mut has_resource_change = false;
            for change in changes {
                if change["kind"].is_string() {
                    has_resource_change = true;
                    continue;
                }
                if has_resource_change
                    && change["edits"]
                        .as_array()
                        .is_some_and(|edits| !edits.is_empty())
                {
                    // The workbench resolves resource options in order. Its staged files
                    // may differ from the disk or LSP snapshot used for position conversion.
                    return Err("cannot decode rename text ranges after resource changes".into());
                }
                let uri = change["textDocument"]["uri"]
                    .as_str()
                    .ok_or("invalid rename document URI")?
                    .to_owned();
                convert(
                    &uri,
                    change["edits"]
                        .as_array_mut()
                        .ok_or("invalid text edit list")?,
                )?;
            }
        } else if let Some(changes) = response.get_mut("changes") {
            for (uri, edits) in changes.as_object_mut().ok_or("invalid rename changes")? {
                convert(uri, edits.as_array_mut().ok_or("invalid text edit list")?)?;
            }
        }
        Ok(response)
    }

    pub fn workspace_symbols_utf16(&self, symbols: &mut Vec<WorkspaceSymbolLocation>) {
        let mut resolver = PositionResolver::new(&self.shared);
        symbols.retain_mut(|symbol| {
            let Some(range) = symbol.range.as_mut() else {
                return true;
            };
            let Some(converted) = resolver.utf16_range(
                &symbol.uri,
                Range {
                    start: Position {
                        line: range.line,
                        character: range.character,
                    },
                    end: Position {
                        line: range.end_line,
                        character: range.end_character,
                    },
                },
            ) else {
                return false;
            };
            (range.line, range.character) = (converted.start.line, converted.start.character);
            (range.end_line, range.end_character) = (converted.end.line, converted.end.character);
            true
        });
    }
}
