use serde_json::{json, Value};

use super::{normalize_uri, LspPendingRequest, LspServer};

const MAX_SYMBOLS: usize = 10_000;
const MAX_NAME_BYTES: usize = 4096;

impl LspServer {
    pub fn document_symbols_async(&self, uri: &str) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/documentSymbolProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.request_async(
            "textDocument/documentSymbol",
            json!({"textDocument": {"uri": normalize_uri(uri)}}),
        )
        .map(Some)
    }
}

/// Convert a provider response to a bounded, flat preorder wire representation.
/// A parent index preserves same-line nesting. Flat SymbolInformation is
/// accepted when its location belongs to the requested document.
pub fn extract_document_symbols(
    response: &Value,
    uri: &str,
    mut offset: impl FnMut(u64, u64) -> Option<usize>,
) -> Result<Vec<Value>, String> {
    if response.is_null() {
        return Ok(Vec::new());
    }
    let roots = response
        .as_array()
        .ok_or("document symbols must be an array")?;
    if roots.len() > MAX_SYMBOLS {
        return Err("document symbol result exceeds 10000 entries".into());
    }
    let mut pending: Vec<_> = roots.iter().rev().map(|node| (node, None)).collect();
    let mut count = pending.len();
    let mut symbols = Vec::new();
    let uri = normalize_uri(uri);
    while let Some((node, parent)) = pending.pop() {
        let Some(name) = node["name"]
            .as_str()
            .filter(|s| !s.trim().is_empty() && s.len() <= MAX_NAME_BYTES)
        else {
            continue;
        };
        let Some(kind) = node["kind"].as_u64().filter(|n| (1..=26).contains(n)) else {
            continue;
        };
        let location = node.get("location");
        let (range, selection) = if let Some(location) = location {
            if !location["uri"]
                .as_str()
                .is_some_and(|value| normalize_uri(value) == uri)
            {
                continue;
            }
            (&location["range"], &location["range"])
        } else {
            (&node["range"], &node["selectionRange"])
        };
        let mapped = (|| {
            let start = position(&range["start"])?;
            let end = position(&range["end"])?;
            let selection_start = position(&selection["start"])?;
            let selection_end = position(&selection["end"])?;
            if !(start <= selection_start
                && selection_start <= selection_end
                && selection_end <= end)
            {
                return None;
            }
            let range_start = offset(start.0, start.1)?;
            let range_end = offset(end.0, end.1)?;
            let start_utf16 = offset(selection_start.0, selection_start.1)?;
            offset(selection_end.0, selection_end.1)?;
            let line = start.0 + 1;
            let end_line = (end.0 + u64::from(end.1 > 0)).max(line);
            Some(json!({
                "name": name, "kind": kind, "parent_index": parent,
                "start_utf16": start_utf16, "range_start_utf16": range_start,
                "end_utf16": range_end, "line": line, "end_line": end_line,
            }))
        })();
        let Some(symbol) = mapped else { continue };
        let index = symbols.len();
        let mut symbol = symbol;
        if let Some(container) = node["containerName"]
            .as_str()
            .filter(|name| name.len() <= MAX_NAME_BYTES)
        {
            symbol["container_name"] = json!(container);
        }
        symbols.push(symbol);
        if let Some(children) = node["children"].as_array().filter(|_| location.is_none()) {
            count += children.len();
            if count > MAX_SYMBOLS {
                return Err("document symbol result exceeds 10000 entries".into());
            }
            pending.extend(children.iter().rev().map(|child| (child, Some(index))));
        }
    }
    Ok(symbols)
}

fn position(value: &Value) -> Option<(u64, u64)> {
    Some((value["line"].as_u64()?, value["character"].as_u64()?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_provider_hierarchy_and_maps_selection_and_full_range_separately() {
        let range = |start, end| {
            json!({
                "start": {"line": 1, "character": start},
                "end": {"line": 1, "character": end},
            })
        };
        let payload = json!([{
            "name": "Shape", "kind": 23, "range": range(0, 25),
            "selectionRange": range(7, 12),
            "children": [{
                "name": "field", "kind": 8, "range": range(15, 23),
                "selectionRange": range(15, 20),
            }, {
                "name": "outside", "kind": 8, "range": range(15, 23),
                "selectionRange": range(14, 20),
            }],
        }, {
            "name": "other", "kind": 12,
            "location": {"uri": "file:///other.rs", "range": range(0, 1)},
        }, {
            "name": "flat", "kind": 12, "containerName": "scope",
            "location": {"uri": "file:///lib.rs", "range": range(0, 1)},
        }]);
        // "// 🦀" and CRLF occupy seven UTF-16 units. A disk BOM is
        // metadata and is excluded from the authoritative buffer.
        let rows = extract_document_symbols(&payload, "file:///lib.rs", |line, col| {
            (line == 1 && col <= 25).then_some(7 + col as usize)
        })
        .unwrap();
        assert_eq!(rows.len(), 3);
        assert_eq!(rows[0]["start_utf16"], 14);
        assert_eq!(rows[0]["range_start_utf16"], 7);
        assert_eq!(rows[0]["end_utf16"], 32);
        assert_eq!(rows[1]["parent_index"], 0);
        assert_eq!(rows[1]["start_utf16"], 22);
        assert_eq!(rows[2]["name"], "flat");
        assert_eq!(rows[2]["container_name"], "scope");
        assert!(rows[2]["parent_index"].is_null());
    }

    #[test]
    fn distinguishes_empty_from_an_over_budget_result() {
        let map = |_, _| Some(0);
        assert!(
            extract_document_symbols(&Value::Null, "file:///lib.rs", map)
                .unwrap()
                .is_empty()
        );
        let oversized = Value::Array(vec![Value::Null; MAX_SYMBOLS + 1]);
        assert!(extract_document_symbols(&oversized, "file:///lib.rs", map).is_err());
    }
}
