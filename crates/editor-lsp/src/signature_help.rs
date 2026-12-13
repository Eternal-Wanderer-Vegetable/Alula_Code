use serde_json::{json, Value};

const MAX_SIGNATURES: usize = 16;
const MAX_PARAMETERS: usize = 32;
const MAX_LABEL_BYTES: usize = 4096;
const MAX_DOC_BYTES: usize = 4096;
const MAX_TEXT_BYTES: usize = 32 * 1024;

fn take_text<'a>(text: &'a str, limit: usize, remaining: &mut usize) -> &'a str {
    let mut end = text.len().min(limit).min(*remaining);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    *remaining -= end;
    &text[..end]
}

fn documentation(value: &Value, remaining: &mut usize) -> Option<Value> {
    let (kind, value) = if let Some(text) = value.as_str() {
        ("plaintext", text)
    } else {
        let kind = value.get("kind")?.as_str()?;
        if !matches!(kind, "plaintext" | "markdown") {
            return None;
        }
        (kind, value.get("value")?.as_str()?)
    };
    let value = take_text(value, MAX_DOC_BYTES, remaining);
    (!value.is_empty()).then(|| json!({ "kind": kind, "value": value }))
}

fn parameter_label(parameter: &Value, label: &str, remaining: &mut usize) -> Value {
    let value = &parameter["label"];
    if let Some(text) = value.as_str() {
        return json!(take_text(text, MAX_LABEL_BYTES, remaining));
    }
    if let Some(offsets) = value.as_array() {
        if let [start, end] = offsets.as_slice() {
            if let (Some(start), Some(end)) = (start.as_u64(), end.as_u64()) {
                let is_boundary = |point| {
                    label
                        .chars()
                        .scan(0_u64, |offset, ch| {
                            *offset += ch.len_utf16() as u64;
                            Some(*offset)
                        })
                        .any(|offset| offset == point)
                };
                if start < end && (start == 0 || is_boundary(start)) && is_boundary(end) {
                    return json!([start, end]);
                }
            }
        }
    }
    json!("")
}

fn with_documentation(output: &mut Value, input: &Value, remaining: &mut usize) {
    if let Some(docs) = documentation(&input["documentation"], remaining) {
        output["documentation"] = docs;
    }
}

pub fn extract_signature_help(response: &Value) -> Option<Value> {
    let input = response.get("signatures")?.as_array()?;
    let selected = response["activeSignature"].as_u64().unwrap_or(0);
    let mut active = 0;
    let mut remaining = MAX_TEXT_BYTES;
    let mut signatures = Vec::new();
    for (index, candidate) in input.iter().take(MAX_SIGNATURES).enumerate() {
        let Some(label) = candidate["label"].as_str() else {
            continue;
        };
        let label = take_text(label, MAX_LABEL_BYTES, &mut remaining);
        if label.is_empty() {
            continue;
        }
        if index as u64 == selected {
            active = signatures.len();
        }
        let mut output = json!({ "label": label });
        with_documentation(&mut output, candidate, &mut remaining);
        let parameters: Vec<Value> = candidate["parameters"]
            .as_array()
            .into_iter()
            .flatten()
            .take(MAX_PARAMETERS)
            .map(|parameter| {
                let mut output =
                    json!({ "label": parameter_label(parameter, label, &mut remaining) });
                with_documentation(&mut output, parameter, &mut remaining);
                output
            })
            .collect();
        if let Some(index) = candidate["activeParameter"].as_u64() {
            output["activeParameter"] = json!(index);
        }
        output["parameters"] = json!(parameters);
        signatures.push(output);
    }
    if signatures.is_empty() {
        return None;
    }
    let mut output = json!({ "activeSignature": active, "signatures": signatures });
    if let Some(index) = response["activeParameter"].as_u64() {
        output["activeParameter"] = json!(index);
    }
    Some(output)
}

pub fn signature_help_context(input: &Value) -> Option<Value> {
    let kind = input["triggerKind"].as_u64()?;
    let retrigger = input["isRetrigger"].as_bool()?;
    let mut context = json!({ "triggerKind": kind, "isRetrigger": retrigger });
    match kind {
        2 => {
            let character = input["triggerCharacter"].as_str()?;
            if character.chars().take(2).count() != 1 {
                return None;
            }
            context["triggerCharacter"] = json!(character);
        }
        1 | 3 => {}
        _ => return None,
    }
    if retrigger {
        if let Some(active) = extract_signature_help(&input["activeSignatureHelp"]) {
            context["activeSignatureHelp"] = active;
        }
    }
    Some(context)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signature_offsets_and_docs_remain_protocol_values() {
        let help = extract_signature_help(&json!({
            "activeSignature": 1,
            "activeParameter": 0,
            "signatures": [
                {"label":"empty()"},
                {"label":"f(x: 😀, x?: int)", "activeParameter":1,
                 "documentation":{"kind":"markdown","value":"**docs**"},
                 "parameters":[{"label":[5,6]},{"label":[9,16],"documentation":"optional"}]}
            ]
        }))
        .unwrap();
        assert_eq!(help["activeSignature"], 1);
        assert_eq!(help["signatures"][1]["activeParameter"], 1);
        assert_eq!(help["signatures"][1]["parameters"][0]["label"], "");
        assert_eq!(
            help["signatures"][1]["parameters"][1]["label"],
            json!([9, 16])
        );
        assert_eq!(
            help["signatures"][1]["parameters"][1]["documentation"]["value"],
            "optional"
        );
        assert!(extract_signature_help(&json!({"signatures":[]})).is_none());
        let context = signature_help_context(&json!({
            "triggerKind": 2, "triggerCharacter": ",", "isRetrigger": true,
            "activeSignatureHelp": help,
        }))
        .unwrap();
        assert_eq!(context["activeSignatureHelp"]["activeSignature"], 1);
        assert!(signature_help_context(&json!({
            "triggerKind": 2, "triggerCharacter": ",,", "isRetrigger": true,
        }))
        .is_none());
    }

    #[test]
    fn signature_output_stays_bounded() {
        let doc = format!("{}😀", "x".repeat(MAX_DOC_BYTES - 1));
        let signature = json!({
            "label": "f(x)",
            "documentation": doc,
            "parameters": vec![json!({"label":"x", "documentation":doc}); 60],
        });
        let help = extract_signature_help(&json!({"signatures":vec![signature; 90]})).unwrap();
        assert!(help["signatures"].as_array().unwrap().len() <= MAX_SIGNATURES);
        assert!(
            help["signatures"][0]["parameters"]
                .as_array()
                .unwrap()
                .len()
                <= MAX_PARAMETERS
        );
        assert_eq!(
            help["signatures"][0]["documentation"]["value"]
                .as_str()
                .unwrap()
                .len(),
            MAX_DOC_BYTES - 1
        );
        assert!(help.to_string().len() < 60 * 1024);
    }
}
