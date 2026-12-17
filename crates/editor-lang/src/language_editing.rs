use serde::{Deserialize, Serialize};
use std::ops::Range;

/// Aggregate inspection budget. The document reader keeps its smaller page size.
pub const MAX_EDITING_UTF16: usize = 256 * 1024;
const MAX_DELIMITER_UTF16: usize = 64;
const MAX_DELIMITER_RULES: usize = 128;

#[derive(Debug, Clone, Deserialize)]
pub struct DelimiterPair {
    pub open: String,
    pub close: String,
}

#[derive(Debug, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct EditingRules {
    pub line_comment: Option<String>,
    pub block_comment: Option<DelimiterPair>,
    pub quotes: Vec<DelimiterPair>,
    pub brackets: Vec<DelimiterPair>,
}

impl EditingRules {
    pub fn is_bounded(&self) -> bool {
        fn bounded(delimiter: &str) -> bool {
            !delimiter.is_empty() && delimiter.encode_utf16().count() <= MAX_DELIMITER_UTF16
        }
        self.line_comment.as_deref().is_none_or(bounded)
            && self.quotes.len() <= MAX_DELIMITER_RULES
            && self.brackets.len() <= MAX_DELIMITER_RULES
            && self
                .block_comment
                .iter()
                .chain(&self.quotes)
                .chain(&self.brackets)
                .all(|pair| bounded(&pair.open) && bounded(&pair.close))
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum EditingTokenKind {
    Code,
    String,
    Comment,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MatchedBrackets {
    pub open: [usize; 2],
    pub close: [usize; 2],
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EditingInspection {
    pub contexts: Vec<Option<EditingTokenKind>>,
    pub matching_brackets: Option<MatchedBrackets>,
}

struct Literal {
    open: Vec<u16>,
    close: Vec<u16>,
}

impl From<&DelimiterPair> for Literal {
    fn from(pair: &DelimiterPair) -> Self {
        Self {
            open: pair.open.encode_utf16().collect(),
            close: pair.close.encode_utf16().collect(),
        }
    }
}

struct ContextSpan {
    range: Range<usize>,
    inclusive_end: bool,
    kind: EditingTokenKind,
}

impl ContextSpan {
    fn contains(&self, offset: usize) -> bool {
        self.range.contains(&offset) || (self.inclusive_end && self.range.end == offset)
    }
}

struct BracketToken {
    range: Range<usize>,
    mate: Option<usize>,
}

pub fn inspect_editing(
    text: &str,
    rules: &EditingRules,
    offsets: &[usize],
    bracket_offset: Option<usize>,
) -> Option<EditingInspection> {
    if !rules.is_bounded() {
        return None;
    }
    let input: Vec<_> = text.encode_utf16().take(MAX_EDITING_UTF16 + 1).collect();
    if input.len() > MAX_EDITING_UTF16 {
        return None;
    }
    let valid_offset = |offset| {
        offset <= input.len()
            && input
                .get(offset)
                .is_none_or(|unit| !(0xdc00..=0xdfff).contains(unit))
    };
    let mut skip = Vec::new();
    if let Some(line) = &rules.line_comment {
        skip.push((
            Literal {
                open: line.encode_utf16().collect(),
                close: vec![b'\n' as u16],
            },
            EditingTokenKind::Comment,
        ));
    }
    if let Some(block) = &rules.block_comment {
        skip.push((Literal::from(block), EditingTokenKind::Comment));
    }
    for quote in &rules.quotes {
        skip.push((Literal::from(quote), EditingTokenKind::String));
    }
    skip.sort_by_key(|(literal, _)| std::cmp::Reverse(literal.open.len()));
    let mut brackets = Vec::new();
    if bracket_offset.is_some_and(valid_offset) {
        for (id, pair) in rules.brackets.iter().enumerate() {
            if pair.open != pair.close {
                let literal = Literal::from(pair);
                brackets.push((literal.open, id, true));
                brackets.push((literal.close, id, false));
            }
        }
        brackets.sort_by_key(|(token, _, _)| std::cmp::Reverse(token.len()));
    }

    let mut spans = Vec::new();
    let mut tokens: Vec<BracketToken> = Vec::new();
    let mut stack = Vec::new();
    let mut pos = 0;
    let deadline = std::time::Instant::now() + std::time::Duration::from_millis(500);
    let mut checkpoint = 2048;
    while pos < input.len() {
        if pos >= checkpoint {
            if std::time::Instant::now() >= deadline {
                return None;
            }
            checkpoint = pos + 2048;
        }
        let rest = &input[pos..];
        if let Some((literal, kind)) = skip.iter().find(|(rule, _)| rest.starts_with(&rule.open)) {
            let content = pos + literal.open.len();
            let close = literal_end(
                &input,
                content,
                &literal.close,
                *kind == EditingTokenKind::String,
            );
            let end = close.map_or(input.len(), |start| start + literal.close.len());
            spans.push(ContextSpan {
                range: (pos + 1)..end,
                inclusive_end: close.is_none(),
                kind: *kind,
            });
            pos = end;
            continue;
        }
        if let Some((literal, id, opening)) = brackets
            .iter()
            .find(|(token, _, _)| rest.starts_with(token))
        {
            let index = tokens.len();
            let end = pos + literal.len();
            let mate = if *opening {
                stack.push((*id, index));
                None
            } else if stack.last().is_some_and(|&(open_id, _)| open_id == *id) {
                let (_, open) = stack.pop().unwrap();
                tokens[open].mate = Some(index);
                Some(open)
            } else {
                None
            };
            tokens.push(BracketToken {
                range: pos..end,
                mate,
            });
            pos = end;
        } else {
            pos += 1;
        }
    }
    let contexts = offsets
        .iter()
        .map(|&offset| {
            if !valid_offset(offset) {
                return None;
            }
            let span = spans.partition_point(|span| span.range.start <= offset);
            Some(
                span.checked_sub(1)
                    .and_then(|index| spans.get(index))
                    .filter(|span| span.contains(offset))
                    .map_or(EditingTokenKind::Code, |span| span.kind),
            )
        })
        .collect();

    let matching_brackets = bracket_offset.and_then(|offset| {
        if !valid_offset(offset) {
            return None;
        }
        let right = tokens.partition_point(|token| token.range.end <= offset);
        let token = tokens
            .get(right)
            .filter(|token| token.range.contains(&offset))
            .or_else(|| {
                right
                    .checked_sub(1)
                    .and_then(|index| tokens.get(index))
                    .filter(|token| token.range.end == offset)
            })
            .filter(|token| token.mate.is_some())
            .or_else(|| {
                tokens[..right].iter().rev().find(|token| {
                    token
                        .mate
                        .is_some_and(|mate| tokens[mate].range.start >= offset)
                })
            })
            .or_else(|| tokens.get(right))?;
        let mate = &tokens[token.mate?];
        let (open, close) = if token.range.start < mate.range.start {
            (&token.range, &mate.range)
        } else {
            (&mate.range, &token.range)
        };
        Some(MatchedBrackets {
            open: [open.start, open.end],
            close: [close.start, close.end],
        })
    });
    Some(EditingInspection {
        contexts,
        matching_brackets,
    })
}

fn literal_end(input: &[u16], start: usize, close: &[u16], escaped: bool) -> Option<usize> {
    let mut pos = start;
    while pos < input.len() {
        if escaped && input[pos] == b'\\' as u16 {
            pos += 2;
        } else if input[pos..].starts_with(close) {
            return Some(pos);
        } else {
            pos += 1;
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn long_bracket_pair_ignores_comments_and_rejects_oversized_input() {
        let rules = EditingRules {
            brackets: vec![DelimiterPair {
                open: "(".into(),
                close: ")".into(),
            }],
            block_comment: Some(DelimiterPair {
                open: "/*".into(),
                close: "*/".into(),
            }),
            ..EditingRules::default()
        };
        let text = format!("({}/* ) */😀)", "x".repeat(65534));
        let len = text.encode_utf16().count();
        for caret in [0, len - 1, len] {
            let result = inspect_editing(&text, &rules, &[], Some(caret)).unwrap();
            assert_eq!(result.matching_brackets.unwrap().close, [len - 1, len]);
        }
        let too_long = " ".repeat(MAX_EDITING_UTF16 + 1);
        assert!(inspect_editing(&too_long, &rules, &[], Some(0)).is_none());
    }

    #[test]
    fn match_brackets_and_classify_utf16_boundaries() {
        let pair = |open: &str, close: &str| DelimiterPair {
            open: open.into(),
            close: close.into(),
        };
        let rules = EditingRules {
            line_comment: Some("//".into()),
            block_comment: Some(pair("<!--", "-->")),
            quotes: vec![pair("\"", "\"")],
            brackets: vec![pair("{{", "}}")],
        };
        let text = "\u{feff}😀{{\"}}\" // }}\r\n<!-- }} --> real }}";
        let inspection = inspect_editing(
            text,
            &rules,
            &[2, 7, 13, 22, text.encode_utf16().count()],
            Some(3),
        )
        .unwrap();
        assert_eq!(
            inspection.contexts,
            [
                None,
                Some(EditingTokenKind::String),
                Some(EditingTokenKind::Comment),
                Some(EditingTokenKind::Comment),
                Some(EditingTokenKind::Code),
            ]
        );
        let close = text.encode_utf16().count();
        assert_eq!(
            inspection.matching_brackets,
            Some(MatchedBrackets {
                open: [3, 5],
                close: [close - 2, close]
            })
        );
    }
}
