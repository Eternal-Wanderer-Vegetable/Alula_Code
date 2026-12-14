use std::sync::OnceLock;

use editor_buffer::{PositionEncoding, TextBuffer};
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::{
    document_sync::{Position, Range},
    normalize_uri, LspPendingRequest, LspServer,
};

const MAX_COLORS: usize = 5000;
const MAX_PRESENTATIONS: usize = 24;
const MAX_PRESENTATION_BYTES: usize = 32 * 1024;
const MAX_PRESENTATION_EDITS: usize = 64;

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
pub struct DocumentColor {
    pub red: f64,
    pub green: f64,
    pub blue: f64,
    pub alpha: f64,
}

impl DocumentColor {
    pub fn is_valid(self) -> bool {
        [self.red, self.green, self.blue, self.alpha]
            .into_iter()
            .all(|channel| (0.0..=1.0).contains(&channel))
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ColorOccurrence {
    start_utf16: usize,
    end_utf16: usize,
    color: DocumentColor,
}

impl LspServer {
    pub fn supports_document_colors(&self) -> bool {
        self.shared
            .server_capabilities
            .lock()
            .ok()
            .is_some_and(|capabilities| {
                capabilities
                    .as_ref()
                    .and_then(|reply| reply.pointer("/capabilities/colorProvider"))
                    .is_some_and(|provider| provider.is_object() || *provider == true)
            })
    }

    pub fn document_colors_async(&self, uri: &str) -> Result<Option<LspPendingRequest>, String> {
        if !self.supports_document_colors() {
            return Ok(None);
        }
        self.send_request(
            "textDocument/documentColor",
            json!({"textDocument":{"uri":normalize_uri(uri)}}),
            true,
        )
        .map(Some)
    }

    pub fn color_presentations_async(
        &self,
        uri: &str,
        start: usize,
        end: usize,
        color: DocumentColor,
    ) -> Result<Option<LspPendingRequest>, String> {
        if !self.supports_document_colors() {
            return Ok(None);
        }
        if start >= end || !color.is_valid() {
            return Err("invalid color or color range".into());
        }
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        let position = |offset| {
            buffer
                .encoded_position(offset, self.position_encoding())
                .map(|(line, character)| Position { line, character })
                .ok_or("invalid color position")
        };
        let range = Range {
            start: position(start)?,
            end: position(end)?,
        };
        self.send_request(
            "textDocument/colorPresentation",
            json!({"textDocument":{"uri":normalize_uri(uri)}, "range":range, "color":color}),
            true,
        )
        .map(Some)
    }

    pub fn document_colors_utf16(&self, uri: &str, value: Value) -> Result<Value, String> {
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        normalize_colors(&buffer, self.position_encoding(), value)
    }

    pub fn color_presentations_utf16(&self, uri: &str, value: Value) -> Result<Value, String> {
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        normalize_presentations(&buffer, self.position_encoding(), value)
    }
}

fn offset(buffer: &TextBuffer, encoding: PositionEncoding, position: Position) -> Option<usize> {
    let value = buffer.offset_at_encoded_position(position.line, position.character, encoding)?;
    (buffer.encoded_position(value, encoding)? == (position.line, position.character))
        .then_some(value)
}

fn offsets(
    buffer: &TextBuffer,
    encoding: PositionEncoding,
    range: &Value,
) -> Option<(usize, usize)> {
    let range = serde_json::from_value::<Range>(range.clone()).ok()?;
    let start = offset(buffer, encoding, range.start)?;
    let end = offset(buffer, encoding, range.end)?;
    (start <= end).then_some((start, end))
}

fn normalize_colors(
    buffer: &TextBuffer,
    encoding: PositionEncoding,
    value: Value,
) -> Result<Value, String> {
    // Null allows the client to consult the default provider.
    if value.is_null() {
        return Ok(Value::Null);
    }
    let items = value.as_array().ok_or("invalid document color list")?;
    let colors: Vec<_> = items
        .iter()
        .take(MAX_COLORS)
        .filter_map(|item| {
            let color: DocumentColor = serde_json::from_value(item["color"].clone()).ok()?;
            let (start_utf16, end_utf16) = offsets(buffer, encoding, &item["range"])?;
            (color.is_valid() && start_utf16 < end_utf16).then_some(ColorOccurrence {
                start_utf16,
                end_utf16,
                color,
            })
        })
        .collect();
    Ok(json!(colors))
}

fn normalize_edit(buffer: &TextBuffer, encoding: PositionEncoding, edit: &Value) -> Option<Value> {
    let (start, end) = offsets(buffer, encoding, &edit["range"])?;
    let position = |offset| {
        buffer
            .encoded_position(offset, PositionEncoding::Utf16)
            .map(|(line, character)| Position { line, character })
    };
    let range = Range {
        start: position(start)?,
        end: position(end)?,
    };
    let text = edit["newText"].as_str()?;
    (text.len() <= MAX_PRESENTATION_BYTES).then(|| json!({"range":range, "newText":text}))
}

fn normalize_presentations(
    buffer: &TextBuffer,
    encoding: PositionEncoding,
    value: Value,
) -> Result<Value, String> {
    if value.is_null() {
        return Ok(json!([]));
    }
    let items = value.as_array().ok_or("invalid color presentation list")?;
    let presentations: Vec<_> = items
        .iter()
        .take(MAX_PRESENTATIONS)
        .filter_map(|item| {
            if serde_json::to_vec(item).ok()?.len() > MAX_PRESENTATION_BYTES {
                return None;
            }
            let label = item["label"].as_str()?;
            if label.is_empty() || label.len() > 2048 {
                return None;
            }
            let mut converted = json!({"label":label});
            if let Some(edit) = item.get("textEdit") {
                converted["textEdit"] = normalize_edit(buffer, encoding, edit)?;
            }
            if let Some(edits) = item.get("additionalTextEdits") {
                let edits = edits.as_array()?;
                if edits.len() > MAX_PRESENTATION_EDITS {
                    return None;
                }
                converted["additionalTextEdits"] = json!(edits
                    .iter()
                    .map(|edit| normalize_edit(buffer, encoding, edit))
                    .collect::<Option<Vec<_>>>()?);
            }
            Some(converted)
        })
        .collect();
    Ok(json!(presentations))
}

pub fn default_document_colors(text: &str, complete: bool) -> Vec<ColorOccurrence> {
    static COLORS: OnceLock<Regex> = OnceLock::new();
    let matcher = COLORS.get_or_init(|| {
        Regex::new(r"(?i:#[0-9a-f]{3,8}\b|\b(?:rgba?|hsla?)\([0-9.,%/ \t]{1,96}\))")
            .expect("static CSS color expression")
    });
    let mut cursor = 0;
    let mut offset = 0;
    matcher
        .find_iter(text)
        .filter_map(|matched| {
            let preceding = text[..matched.start()].chars().next_back();
            if matched.end() == text.len() && !complete
                || preceding.is_some_and(|ch| ch.is_alphanumeric() || ch == '_' || ch == '#')
            {
                return None;
            }
            let color = parse_css_color(matched.as_str())?;
            offset += text[cursor..matched.start()].encode_utf16().count();
            let start_utf16 = offset;
            offset += matched.as_str().encode_utf16().count();
            cursor = matched.end();
            Some(ColorOccurrence {
                start_utf16,
                end_utf16: offset,
                color,
            })
        })
        .take(MAX_COLORS)
        .collect()
}

fn parse_css_color(text: &str) -> Option<DocumentColor> {
    if let Some(hex) = text.strip_prefix('#') {
        if !matches!(hex.len(), 3 | 4 | 6 | 8) {
            return None;
        }
        let width = if hex.len() <= 4 { 1 } else { 2 };
        let channel = |index| {
            let start = index * width;
            let value = u8::from_str_radix(hex.get(start..start + width)?, 16).ok()?;
            Some(f64::from(value) / if width == 1 { 15.0 } else { 255.0 })
        };
        return Some(DocumentColor {
            red: channel(0)?,
            green: channel(1)?,
            blue: channel(2)?,
            alpha: channel(3).unwrap_or(1.0),
        });
    }
    let (name, args) = text.strip_suffix(')')?.split_once('(')?;
    let values: Vec<_> = args
        .split(|ch: char| ch == ',' || ch == '/' || ch.is_ascii_whitespace())
        .filter(|part| !part.is_empty())
        .collect();
    if !matches!(values.len(), 3 | 4) || name.len() == 4 && values.len() != 4 {
        return None;
    }
    let number = |value: &str, maximum| {
        let n = value.parse::<f64>().ok()?;
        (0.0..=maximum).contains(&n).then_some(n / maximum)
    };
    let percent = |value: &str| number(value.strip_suffix('%')?, 100.0);
    let byte = |value: &str| percent(value).or_else(|| number(value, 255.0));
    let alpha = match values.get(3) {
        Some(value) => percent(value).or_else(|| number(value, 1.0))?,
        None => 1.0,
    };
    let (red, green, blue) = if name[..3].eq_ignore_ascii_case("hsl") {
        let hue = number(values[0], 360.0)? * 12.0;
        let saturation = percent(values[1])?;
        let light = percent(values[2])?;
        let spread = saturation * light.min(1.0 - light);
        let channel = |phase: f64| {
            let k = (phase + hue) % 12.0;
            light - spread * (k - 3.0_f64).min(9.0 - k).clamp(-1.0, 1.0)
        };
        (channel(0.0), channel(8.0), channel(4.0))
    } else {
        (byte(values[0])?, byte(values[1])?, byte(values[2])?)
    };
    Some(DocumentColor {
        red,
        green,
        blue,
        alpha,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn css_colors_track_utf16_and_keep_alpha() {
        let source = "\u{feff}😀 #1A28\r\n rgba(255 0 127 / 50%) hsl(240, 100%, 50%) #abcde";
        let colors = default_document_colors(source, true);
        assert_eq!(colors.len(), 3);
        assert_eq!(colors[0].start_utf16, 4);
        assert_eq!(colors[0].end_utf16, 9);
        assert_eq!(colors[0].color.alpha, 8.0 / 15.0);
        assert_eq!(colors[1].color.alpha, 0.5);
        assert_eq!(colors[2].color.blue, 1.0);
        assert!(default_document_colors("#abcdef", false).is_empty());
    }

    #[test]
    fn color_ranges_and_edits_decode_utf8_after_surrogates() {
        let buffer = TextBuffer::open("😀 #fff\r\n#fff");
        let range = json!({"start":{"line":0,"character":5},"end":{"line":0,"character":9}});
        let truncated = json!({"start":{"line":0,"character":2},"end":{"line":0,"character":9}});
        let color = json!({"red":1,"green":1,"blue":1,"alpha":0.4});
        let colors = normalize_colors(
            &buffer,
            PositionEncoding::Utf8,
            json!([
                {"range":range,"color":color},
                {"range":truncated,"color":color},
                {"range":range,"color":{"red":2,"green":1,"blue":1,"alpha":1}},
            ]),
        )
        .unwrap();
        assert_eq!(colors.as_array().unwrap().len(), 1);
        assert_eq!(colors[0]["startUtf16"], 3);
        assert_eq!(colors[0]["endUtf16"], 7);

        let presentations = normalize_presentations(
            &buffer,
            PositionEncoding::Utf8,
            json!([
                {"label":"rgba(...)", "textEdit":{"range":range,"newText":"rgba(...)"}},
                {"label":"bad", "additionalTextEdits":[{"range":truncated,"newText":"bad"}]},
            ]),
        )
        .unwrap();
        assert_eq!(presentations.as_array().unwrap().len(), 1);
        assert_eq!(
            presentations[0]["textEdit"]["range"]["start"]["character"],
            3
        );
    }
}
