use std::borrow::Cow;

use editor_buffer::{PositionEncoding, TextBuffer};
use serde::Serialize;
use serde_json::{json, Value};

use crate::{document_sync::Range, positions::convert_position};

const MAX_ITEMS: usize = 512;
const MAX_ITEM_BYTES: usize = 16 * 1024;

#[derive(Clone, Copy)]
pub enum CompletionTrigger<'a> {
    Invoked,
    Character(&'a str),
    Incomplete,
}

impl CompletionTrigger<'_> {
    pub(crate) fn json(self) -> Value {
        match self {
            Self::Invoked => json!({"triggerKind": 1}),
            Self::Character(character) => {
                json!({"triggerKind": 2, "triggerCharacter": character})
            }
            Self::Incomplete => json!({"triggerKind": 3}),
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompletionCandidate<'a> {
    pub label: &'a str,
    pub insert_text: &'a str,
    pub metadata: Cow<'a, Value>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CompletionCandidates<'a> {
    pub candidates: Vec<CompletionCandidate<'a>>,
    pub is_incomplete: bool,
}

fn items(result: &Value) -> &[Value] {
    result
        .as_array()
        .or_else(|| result.get("items").and_then(Value::as_array))
        .map_or(&[], Vec::as_slice)
}

fn insertion(item: &Value) -> Option<&str> {
    item.get("textEdit")
        .and_then(|edit| edit.get("newText"))
        .and_then(Value::as_str)
        .or_else(|| item.get("insertText").and_then(Value::as_str))
        .or_else(|| item.get("label").and_then(Value::as_str))
}

pub fn extract_completion_labels(result: &Value) -> Vec<String> {
    items(result)
        .iter()
        .filter_map(insertion)
        .map(str::to_owned)
        .collect()
}

/// Retain the provider's candidate metadata, including sort/filter text,
/// labels, preselection and its opaque resolve data, within fixed limits.
pub fn completion_candidates<'a>(
    result: &'a Value,
    document: &TextBuffer,
    encoding: PositionEncoding,
) -> CompletionCandidates<'a> {
    let defaults = result.get("itemDefaults").and_then(Value::as_object);
    let defaults_too_large = defaults.is_some_and(|defaults| {
        serde_json::to_vec(defaults).is_ok_and(|bytes| bytes.len() > MAX_ITEM_BYTES)
    });
    let candidates = items(result)
        .iter()
        .filter(|_| !defaults_too_large)
        .filter_map(|metadata| {
            let label = metadata.get("label")?.as_str()?;
            let insert_text = insertion(metadata)?;
            if serde_json::to_vec(metadata).ok()?.len() > MAX_ITEM_BYTES {
                return None;
            }
            let insert_text = if metadata.get("textEdit").is_none()
                && defaults.is_some_and(|defaults| defaults.contains_key("editRange"))
            {
                metadata
                    .get("textEditText")
                    .and_then(Value::as_str)
                    .unwrap_or(insert_text)
            } else {
                insert_text
            };
            let metadata =
                completion_metadata(metadata, defaults, insert_text, document, encoding)?;
            if matches!(metadata, Cow::Owned(_))
                && serde_json::to_vec(&*metadata).ok()?.len() > MAX_ITEM_BYTES
            {
                return None;
            }
            Some(CompletionCandidate {
                label,
                insert_text,
                metadata,
            })
        })
        .take(MAX_ITEMS)
        .collect();
    CompletionCandidates {
        candidates,
        is_incomplete: result
            .get("isIncomplete")
            .and_then(Value::as_bool)
            .unwrap_or(false),
    }
}

fn completion_metadata<'a>(
    original: &'a Value,
    defaults: Option<&serde_json::Map<String, Value>>,
    insert_text: &str,
    document: &TextBuffer,
    encoding: PositionEncoding,
) -> Option<Cow<'a, Value>> {
    if encoding == PositionEncoding::Utf16 && defaults.is_none() {
        return Some(Cow::Borrowed(original));
    }
    let mut metadata = original.clone();
    let item = metadata.as_object_mut()?;
    if let Some(defaults) = defaults {
        for field in ["commitCharacters", "insertTextFormat", "data"] {
            if let Some(value) = defaults.get(field) {
                item.entry(field).or_insert_with(|| value.clone());
            }
        }
        if let Some(range) = defaults.get("editRange") {
            item.entry("textEdit").or_insert_with(|| {
                if let (Some(insert), Some(replace)) = (range.get("insert"), range.get("replace")) {
                    json!({"insert": insert, "replace": replace, "newText": insert_text})
                } else {
                    json!({"range": range, "newText": insert_text})
                }
            });
        }
    }
    convert_item_ranges(item, document, encoding, PositionEncoding::Utf16)?;
    Some(Cow::Owned(metadata))
}

pub(crate) fn completion_resolve_item(
    mut item: Value,
    document: &TextBuffer,
    encoding: PositionEncoding,
) -> Option<Value> {
    convert_item_ranges(
        item.as_object_mut()?,
        document,
        PositionEncoding::Utf16,
        encoding,
    )?;
    Some(item)
}

fn convert_item_ranges(
    item: &mut serde_json::Map<String, Value>,
    document: &TextBuffer,
    from: PositionEncoding,
    to: PositionEncoding,
) -> Option<()> {
    if from == to {
        return Some(());
    }
    if item
        .get_mut("textEdit")
        .is_some_and(|edit| !convert_edit_ranges(edit, document, from, to))
    {
        return None;
    }
    if let Some(edits) = item.get_mut("additionalTextEdits") {
        let edits = edits.as_array_mut()?;
        if !edits
            .iter_mut()
            .all(|edit| convert_edit_ranges(edit, document, from, to))
        {
            return None;
        }
    }
    Some(())
}

fn convert_edit_ranges(
    edit: &mut Value,
    document: &TextBuffer,
    from: PositionEncoding,
    to: PositionEncoding,
) -> bool {
    let fields: &[&str] = if edit.get("range").is_some() {
        &["range"]
    } else {
        &["insert", "replace"]
    };
    fields.iter().all(|field| {
        let Some(range) = edit.get_mut(*field) else {
            return false;
        };
        let Ok(wire) = serde_json::from_value::<Range>(range.clone()) else {
            return false;
        };
        let Some(start) = convert_position(document, wire.start, from, to) else {
            return false;
        };
        let Some(end) = convert_position(document, wire.end, from, to) else {
            return false;
        };
        if (start.line, start.character) > (end.line, end.character) {
            return false;
        }
        *range = json!(Range { start, end });
        true
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn completion_payload_keeps_source_fields_and_duplicate_labels() {
        let result = json!({
            "isIncomplete":true,
            "items":[
                {"label":"same","sortText":"01","filterText":"first","preselect":true,"kind":3,
                 "textEdit":{"newText":"one"},"data":{"resolve":"a"}},
                {"label":"same","sortText":"02","detail":"other","insertText":"two"},
                {"label":false}
            ]
        });
        let response =
            completion_candidates(&result, &TextBuffer::open(""), PositionEncoding::Utf16);
        assert!(response.is_incomplete);
        assert_eq!(response.candidates.len(), 2);
        assert_eq!(response.candidates[0].label, "same");
        assert_eq!(response.candidates[1].label, "same");
        assert_eq!(response.candidates[0].insert_text, "one");
        assert_eq!(response.candidates[1].insert_text, "two");
        assert_eq!(response.candidates[0].metadata["preselect"], true);
        assert_eq!(response.candidates[0].metadata["data"]["resolve"], "a");
        assert_eq!(extract_completion_labels(&result), ["one", "two"]);
        assert!(
            !completion_candidates(&Value::Null, &TextBuffer::open(""), PositionEncoding::Utf16)
                .is_incomplete
        );
    }

    #[test]
    fn invalid_additional_range_discards_the_structured_completion() {
        let document = TextBuffer::open("\u{feff}😀\r\n🦊test");
        let result = json!({
            "items": [{
                "label": "test",
                "textEdit": {
                    "range": {"start":{"line":1,"character":4},"end":{"line":1,"character":8}},
                    "newText": "replacement"
                },
                "additionalTextEdits": [{
                    "range": {"start":{"line":1,"character":1},"end":{"line":1,"character":4}},
                    "newText": "must not partially apply"
                }]
            }]
        });
        let response = completion_candidates(&result, &document, PositionEncoding::Utf8);
        assert!(response.candidates.is_empty());
        assert_eq!(extract_completion_labels(&result), ["replacement"]);
    }
}
