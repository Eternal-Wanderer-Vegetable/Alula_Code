use editor_buffer::{BufferError, MAX_READ_RANGE_UTF16};

use crate::{ApplyError, DocRegistry};

const LINK_PREFIXES: [(&[u8], bool); 3] =
    [(b"file://", false), (b"https://", true), (b"http://", true)];

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct DocumentLink {
    pub(crate) uri: String,
    pub(crate) is_web: bool,
    pub(crate) start_utf16: usize,
    pub(crate) end_utf16: usize,
}

pub(crate) fn link_at_utf16(
    documents: &DocRegistry,
    id: u64,
    offset_utf16: usize,
) -> Result<(u64, Option<DocumentLink>), ApplyError> {
    let version = documents.version_of(id).ok_or(ApplyError::UnknownDoc)?;
    let (line_number, column) = documents
        .line_col(id, offset_utf16)
        .ok_or(BufferError::InvalidUtf16Offset { offset_utf16 })?;
    let column = column as usize;
    let lines = documents
        .read_lines(
            id,
            line_number as usize,
            1,
            column.saturating_sub(MAX_READ_RANGE_UTF16 / 2),
            MAX_READ_RANGE_UTF16,
            MAX_READ_RANGE_UTF16,
        )
        .ok_or(ApplyError::UnknownDoc)??;
    let Some(line) = lines.lines.first() else {
        return Ok((version, None));
    };
    let includes_line_end = if line.end_utf16 == lines.total_utf16_length {
        true
    } else {
        let after = documents
            .read_range(id, line.end_utf16, 2)
            .ok_or(ApplyError::UnknownDoc)??;
        after.text.starts_with('\n') || after.text.starts_with("\r\n")
    };
    let link = scan_link(
        &line.text,
        line.start_utf16,
        offset_utf16,
        line.start_utf16 == offset_utf16 - column,
        includes_line_end,
    );
    Ok((version, link))
}

fn scan_link(
    text: &str,
    start_utf16: usize,
    caret_utf16: usize,
    includes_line_start: bool,
    includes_line_end: bool,
) -> Option<DocumentLink> {
    let mut consumed = 0;
    let mut consumed_utf16 = start_utf16;
    while let Some((start, prefix_len, is_web, wrapper)) =
        text[consumed..]
            .char_indices()
            .find_map(|(index, candidate)| {
                if !matches!(candidate, 'f' | 'F' | 'h' | 'H') {
                    return None;
                }
                let start = consumed + index;
                let wrapper = text[..start].chars().next_back();
                if (start == 0 && !includes_line_start)
                    || wrapper.is_some_and(|ch| ch.is_alphanumeric() || ch == '_')
                {
                    return None;
                }
                let tail = &text.as_bytes()[start..];
                LINK_PREFIXES.iter().find_map(|&(prefix, is_web)| {
                    tail.get(..prefix.len())
                        .filter(|head| head.eq_ignore_ascii_case(prefix))
                        .map(|_| (start, prefix.len(), is_web, wrapper))
                })
            })
    {
        let link_start_utf16 = consumed_utf16 + text[consumed..start].encode_utf16().count();
        if caret_utf16 < link_start_utf16 {
            return None;
        }
        let tail = &text[start..];
        let token_end = prefix_len + link_token_end(&tail[prefix_len..], wrapper);
        let uri = tail[..token_end].trim_end_matches(['.', ',', ';', ':']);
        let link_end_utf16 = link_start_utf16 + uri.encode_utf16().count();
        if caret_utf16 <= link_end_utf16 {
            return (uri.len() > prefix_len && (token_end < tail.len() || includes_line_end)).then(
                || DocumentLink {
                    uri: uri.to_owned(),
                    is_web,
                    start_utf16: link_start_utf16,
                    end_utf16: link_end_utf16,
                },
            );
        }
        consumed = start + token_end;
        consumed_utf16 = link_start_utf16 + tail[..token_end].encode_utf16().count();
    }
    None
}

fn link_token_end(tail: &str, wrapper: Option<char>) -> usize {
    let mut closers = Vec::new();
    let mut square_depth = 0;
    for (index, ch) in tail.char_indices() {
        match ch {
            '"' | '\'' | '\u{60}'
                if wrapper == Some(ch) || !matches!(wrapper, Some('"' | '\'' | '\u{60}')) =>
            {
                return index;
            }
            '*' if wrapper == Some('*') => return index,
            ' ' if square_depth > 0 => {}
            ch if ch.is_whitespace()
                || ch.is_control()
                || "<>、。｡､，．：；‘’“”〈〉「」『』〔〕（）［］｛｝｢｣｀～…|".contains(ch) =>
            {
                return index;
            }
            '(' => closers.push(')'),
            '[' => {
                closers.push(']');
                square_depth += 1;
            }
            '{' => closers.push('}'),
            ')' | ']' | '}' if closers.last() != Some(&ch) => return index,
            ')' | ']' | '}' => {
                closers.pop();
                if ch == ']' {
                    square_depth -= 1;
                }
            }
            _ => {}
        }
    }
    tail.len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn web_links_handle_wrapping_and_keep_url_punctuation() {
        for (text, expected) in [
            (
                "(https://example.invalid/a(b)).",
                "https://example.invalid/a(b)",
            ),
            ("[http://[::1]:8080/a]", "http://[::1]:8080/a"),
            (
                r#""https://example.invalid/O'Brien""#,
                "https://example.invalid/O'Brien",
            ),
            (
                "*https://example.invalid/a?*.",
                "https://example.invalid/a?",
            ),
            ("https://example.invalid/a!…", "https://example.invalid/a!"),
            (
                "https://example.invalid/q%3F#L2,;:",
                "https://example.invalid/q%3F#L2",
            ),
        ] {
            let start = text.find(expected).unwrap();
            let link = scan_link(text, 0, start + 9, true, true).unwrap();
            assert_eq!(link.uri, expected);
            assert_eq!(link.start_utf16, start);
            assert_eq!(link.end_utf16, start + expected.len());
            assert!(link.is_web);
        }
    }

    #[test]
    fn bare_paths_and_other_schemes_are_not_detected() {
        for text in [
            "src/main.rs:3:5",
            "/tmp/main.rs",
            r"C:\app\main.rs:2:7",
            "www.example.invalid",
            "mailto:dev@example.invalid",
            "ftp://example.invalid",
            "command:workbench.action.openSettings",
            "https://   ",
        ] {
            assert_eq!(scan_link(text, 0, 4, true, true), None, "{text}");
        }
    }

    #[test]
    fn reports_utf16_coordinates_with_bom_crlf_and_wrapped_paths() {
        let prefix = "\u{feff}前🦊\r\n查看 (";
        let uri = "FILE:///tmp/with%20space(a).txt";
        let text = format!("{prefix}{uri}).\r\nnext");
        let mut docs = DocRegistry::new();
        let version = docs.open(3, &text);
        let start = prefix.encode_utf16().count();
        let end = start + uri.encode_utf16().count();
        let (actual_version, link) = link_at_utf16(&docs, 3, start + 9).unwrap();
        assert_eq!(actual_version, version);
        assert_eq!(
            link,
            Some(DocumentLink {
                uri: uri.into(),
                is_web: false,
                start_utf16: start,
                end_utf16: end,
            }),
        );
        assert_eq!(link_at_utf16(&docs, 3, end + 1).unwrap().1, None);
    }

    #[test]
    fn selects_only_the_link_under_the_caret() {
        let text = "notafile:///tmp/ignored rust and file:///tmp/one, file:///tmp/two.";
        let mut docs = DocRegistry::new();
        docs.open(3, text);
        let first = text.find("file:///tmp/ignored").unwrap();
        assert_eq!(link_at_utf16(&docs, 3, first + 9).unwrap().1, None);
        let second = text.find("file:///tmp/two").unwrap();
        assert_eq!(
            link_at_utf16(&docs, 3, second + 9).unwrap().1.unwrap().uri,
            "file:///tmp/two",
        );
    }

    #[test]
    fn reads_near_the_caret_and_declines_truncated_paths() {
        let prefix = format!("{} ", "a".repeat(MAX_READ_RANGE_UTF16 + 10));
        let text = format!("{prefix}file:///tmp/keep.txt");
        let mut docs = DocRegistry::new();
        docs.open(3, &text);
        assert_eq!(
            link_at_utf16(&docs, 3, prefix.len() + 9)
                .unwrap()
                .1
                .unwrap()
                .uri,
            "file:///tmp/keep.txt",
        );

        let too_long = format!("file:///tmp/{}", "a".repeat(MAX_READ_RANGE_UTF16));
        docs.open(3, &too_long);
        assert_eq!(link_at_utf16(&docs, 3, 12).unwrap().1, None);
    }
}
