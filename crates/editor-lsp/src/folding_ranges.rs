use editor_buffer::TextBuffer;
use serde_json::{json, Value};

use crate::{normalize_uri, LspPendingRequest, LspServer};

/// The editor.foldingMaximumRegions upper bound. A service may ignore rangeLimit.
pub const MAX_FOLDING_RANGES: usize = 65_000;

impl LspServer {
    pub fn folding_ranges_async(&self, uri: &str) -> Result<Option<LspPendingRequest>, String> {
        let supported = self
            .shared
            .server_capabilities
            .lock()
            .map_err(|_| "capabilities lock poisoned")?
            .as_ref()
            .and_then(|result| result.pointer("/capabilities/foldingRangeProvider"))
            .is_some_and(|provider| provider == true || provider.is_object());
        if !supported {
            return Ok(None);
        }
        self.send_request(
            "textDocument/foldingRange",
            json!({"textDocument": {"uri": normalize_uri(uri)}}),
            true,
        )
        .map(Some)
    }

    pub fn folding_ranges_utf16(
        &self,
        uri: &str,
        value: &Value,
        limit: usize,
    ) -> Result<Value, String> {
        let buffer = self.document_snapshot(uri).ok_or("document is closed")?;
        normalize(&buffer, value, limit)
    }
}

fn normalize(buffer: &TextBuffer, value: &Value, limit: usize) -> Result<Value, String> {
    // A null result permits indentation fallback. An empty list is authoritative.
    if value.is_null() {
        return Ok(Value::Null);
    }
    let items = value.as_array().ok_or("invalid folding range list")?;
    let line_count = buffer
        .line_offset_utf16(0)
        .map_err(|_| "missing document")?
        .line_count;
    let mut spans: Vec<_> = items
        .iter()
        .take(MAX_FOLDING_RANGES)
        .filter_map(|item| {
            let start = usize::try_from(item["startLine"].as_u64()?).ok()?;
            let end = usize::try_from(item["endLine"].as_u64()?).ok()?;
            let kind = item["kind"]
                .as_str()
                .filter(|kind| matches!(*kind, "comment" | "imports" | "region"));
            (start < end && end < line_count).then_some((start, end, kind))
        })
        .collect();
    spans.sort_by_key(|span| span.0);
    let mut ancestors = Vec::new();
    let mut regions = Vec::new();
    for (start, end, kind) in spans {
        while ancestors.last().is_some_and(|&(_, last)| last < start) {
            ancestors.pop();
        }
        if ancestors
            .last()
            .is_some_and(|&(first, last)| first == start || end > last)
        {
            continue;
        }
        regions.push((ancestors.len(), start, end, kind));
        ancestors.push((start, end));
    }
    // Keep shallower levels first, breaking ties by source order, then restore
    // source order for fold lookup. This also handles unsorted Markdown results.
    if regions.len() > limit {
        regions.select_nth_unstable_by_key(limit, |&(depth, start, _, _)| (depth, start));
        regions.truncate(limit);
        regions.sort_unstable_by_key(|region| region.1);
    }
    let ranges = regions.into_iter().filter_map(|(_, start, end, kind)| {
        let first = buffer.line_offset_utf16(start).ok()?;
        Some(json!({"startLine":start, "endLine":end, "startUtf16":first.offset_utf16, "kind":kind}))
    }).collect();
    Ok(Value::Array(ranges))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_line_ranges_and_keep_shallower_regions_before_nested_regions() {
        let buffer = TextBuffer::open("\u{feff}😀\r\n1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n9");
        let response = json!([
            {"startLine":7, "endLine":9, "kind":"region"},
            {"startLine":2, "endLine":3, "kind":"imports"},
            {"startLine":1, "endLine":4, "kind":"comment"},
            {"startLine":0, "endLine":6, "kind":"future-kind"},
            {"startLine":2, "endLine":4},
            {"startLine":3, "endLine":5},
            {"startLine":5, "endLine":5},
            {"startLine":8, "endLine":10},
            {"startLine":-1, "endLine":2}
        ]);
        let full = normalize(&buffer, &response, MAX_FOLDING_RANGES).unwrap();
        assert_eq!(
            full,
            json!([
                {"startLine":0, "endLine":6, "kind":null, "startUtf16":0},
                {"startLine":1, "endLine":4, "kind":"comment", "startUtf16":5},
                {"startLine":2, "endLine":3, "kind":"imports", "startUtf16":8},
                {"startLine":7, "endLine":9, "kind":"region", "startUtf16":23}
            ])
        );
        assert_eq!(
            normalize(&buffer, &response, 2).unwrap(),
            json!([full[0], full[3]])
        );
        assert_eq!(
            normalize(&buffer, &response, 3).unwrap(),
            json!([full[0], full[1], full[3]])
        );
        assert_eq!(normalize(&buffer, &Value::Null, 1).unwrap(), Value::Null);
        assert_eq!(normalize(&buffer, &json!([]), 1).unwrap(), json!([]));
        assert!(normalize(&buffer, &json!({}), 1).is_err());
    }
}
