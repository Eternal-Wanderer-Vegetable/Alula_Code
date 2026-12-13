use serde::Serialize;
use serde_json::Value;

use crate::document_sync::Range;

const MAX_PARTS: usize = 12;
const MAX_PART_BYTES: usize = 16 * 1024;
const MAX_BYTES: usize = 48 * 1024;

#[derive(Serialize)]
#[serde(rename_all = "lowercase")]
pub enum HoverFormat {
    Plaintext,
    Markdown,
    Code,
}

#[derive(Serialize)]
pub struct HoverContent<'a> {
    pub format: HoverFormat,
    pub text: &'a str,
    pub language: Option<&'a str>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HoverRange {
    pub start_utf16: usize,
    pub end_utf16: usize,
}

#[derive(Serialize)]
pub struct HoverResult<'a> {
    pub contents: Vec<HoverContent<'a>>,
    pub range: Option<HoverRange>,
}

fn text_within(text: &str, limit: usize) -> &str {
    let mut end = text.len().min(limit);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    &text[..end]
}

fn hover_content(item: &Value, remaining: usize) -> Option<HoverContent<'_>> {
    let (format, text, language) = if let Some(markdown) = item.as_str() {
        (HoverFormat::Markdown, markdown, None)
    } else {
        let value = item.get("value")?.as_str()?;
        match item.get("kind").and_then(Value::as_str) {
            Some("markdown") => (HoverFormat::Markdown, value, None),
            Some("plaintext") => (HoverFormat::Plaintext, value, None),
            None => (
                HoverFormat::Code,
                value,
                Some(text_within(item.get("language")?.as_str()?, 64)),
            ),
            _ => return None,
        }
    };
    let text = text_within(text, remaining.min(MAX_PART_BYTES));
    (!text.trim().is_empty()).then_some(HoverContent {
        format,
        text,
        language,
    })
}

pub fn extract_hover(
    response: &Value,
    offset: impl Fn(u64, u64) -> Option<usize>,
) -> Option<HoverResult<'_>> {
    let contents = response.get("contents")?;
    let items = contents
        .as_array()
        .map_or_else(|| std::slice::from_ref(contents), Vec::as_slice);
    let mut remaining = MAX_BYTES;
    let contents: Vec<_> = items
        .iter()
        .take(MAX_PARTS * 2)
        .filter_map(|item| {
            let part = hover_content(item, remaining)?;
            remaining -= part.text.len();
            Some(part)
        })
        .take(MAX_PARTS)
        .collect();
    if contents.is_empty() {
        return None;
    }
    let range = response
        .get("range")
        .and_then(|range| serde_json::from_value::<Range>(range.clone()).ok())
        .and_then(|range| {
            let start = offset(range.start.line, range.start.character)?;
            let end = offset(range.end.line, range.end.character)?;
            (start <= end).then_some(HoverRange {
                start_utf16: start,
                end_utf16: end,
            })
        });
    Some(HoverResult { contents, range })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn contents_keep_markup_code_and_only_valid_ranges() {
        let valid = json!({
            "contents":[
                " **Markdown** ",
                {"language":"rust","value":"let value = 1;"},
                {"kind":"plaintext","value":"plain *text*"},
                {"kind":"unsupported","value":"omit"},
                "\n  "
            ],
            "range":{"start":{"line":1,"character":2},"end":{"line":1,"character":7}}
        });
        let offset = |line, column| (line == 1).then_some(column as usize + 5);
        let parsed = json!(extract_hover(&valid, offset));
        assert_eq!(parsed["contents"].as_array().unwrap().len(), 3);
        assert_eq!(parsed["contents"][0]["format"], "markdown");
        assert_eq!(parsed["contents"][1]["language"], "rust");
        assert_eq!(parsed["contents"][2]["text"], "plain *text*");
        assert_eq!(parsed["range"], json!({"startUtf16":7,"endUtf16":12}));
        let invalid = json!({
            "contents": "docs",
            "range":{"start":{"line":8,"character":0},"end":{"line":8,"character":5}}
        });
        assert!(extract_hover(&invalid, offset).unwrap().range.is_none());
        assert!(extract_hover(&Value::Null, offset).is_none());
    }

    #[test]
    fn hover_output_is_bounded_and_preserves_scalar_boundaries() {
        let text = format!("{}😀", "x".repeat(MAX_PART_BYTES - 1));
        let result = json!({"contents": vec![text; 40]});
        let contents = extract_hover(&result, |_, _| None).unwrap().contents;
        assert!(contents.len() <= MAX_PARTS);
        assert!(contents
            .iter()
            .all(|part| part.text.len() <= MAX_PART_BYTES));
        assert!(contents.iter().map(|part| part.text.len()).sum::<usize>() <= MAX_BYTES);
        assert!(!contents[0].text.ends_with('😀'));
    }
}
