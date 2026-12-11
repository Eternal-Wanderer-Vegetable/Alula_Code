//! Tokenize the packaged JSON with Comments grammar for the editor view.

use std::borrow::Cow;
use std::sync::{Arc, OnceLock};

use syntactic::{Grammar, Registry, Tokenizer};

use crate::Token;

const JSONC: &str =
    include_str!("../../../app/assets/bundled_grammars/json--syntaxes--JSONC.tmLanguage.json");
const MAX_TOKENS: usize = 8192;
static GRAMMAR: OnceLock<Result<Arc<Grammar>, syntactic::Error>> = OnceLock::new();

/// This slice does whole-document tokenization on demand. Bound the snapshot
/// before copying it and bound the number of scope stacks sent to the caller.
pub const MAX_JSONC_UTF16: usize = 64 * 1024;

pub fn jsonc_tokens(text: &str) -> Result<Vec<Token>, String> {
    let grammar = GRAMMAR
        .get_or_init(|| {
            let mut registry = Registry::new();
            let scope = registry.add_json(JSONC)?;
            registry.grammar(&scope)
        })
        .as_ref()
        .map_err(ToString::to_string)?;

    let mut tokenizer = Tokenizer::new(Arc::clone(grammar));
    let mut previous = None;
    let mut tokens = Vec::new();
    let mut line_start_utf16 = 0;
    for raw in text.split_inclusive('\n') {
        let line = match raw.strip_suffix('\n') {
            Some(content) => content.strip_suffix('\r').unwrap_or(content),
            None => raw,
        };
        let result = tokenizer.tokenize_line(line, previous.as_ref());
        previous = Some(result.state);
        let mut byte_end = 0;
        let mut utf16_end = line_start_utf16;
        for token in result.tokens {
            if token.end <= token.start {
                continue;
            }
            let start_utf16 = utf16_end + line[byte_end..token.start].encode_utf16().count();
            let end_utf16 = start_utf16 + line[token.start..token.end].encode_utf16().count();
            byte_end = token.end;
            utf16_end = end_utf16;
            if tokens.len() == MAX_TOKENS {
                return Ok(Vec::new());
            }
            tokens.push(Token {
                start_utf16,
                end_utf16,
                kind: "textmate".to_owned(),
                scopes: token
                    .scopes
                    .to_vec()
                    .into_iter()
                    .map(|scope| Cow::Owned(scope.to_owned()))
                    .collect(),
            });
        }
        line_start_utf16 = utf16_end + raw[byte_end..].encode_utf16().count();
    }

    Ok(tokens)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn packaged_jsonc_keeps_utf16_offsets_with_bom_crlf_and_surrogate_pair() {
        let text = "\u{feff}{\r\n  /* 🦀 */ \"name\": \"🌕\\n\"\r\n}\r\n";
        let tokens = jsonc_tokens(text).unwrap();
        let escape = text.find("\\n").unwrap();
        let start = text[..escape].encode_utf16().count();
        let token = tokens
            .iter()
            .find(|token| token.start_utf16 == start)
            .unwrap();
        assert_eq!(token.end_utf16, start + 2);
        assert_eq!(
            token.scopes.last().map(|scope| scope.as_ref()),
            Some("constant.character.escape.json.comments")
        );
        assert!(tokens
            .windows(2)
            .all(|pair| pair[0].end_utf16 <= pair[1].start_utf16));
    }
}
