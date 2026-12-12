use editor_lang::{TextMateDocument, TextMateStop, Token};
use serde::Deserialize;

#[derive(Deserialize)]
struct Fixture {
    external: std::collections::BTreeMap<String, serde_json::Value>,
    cases: Vec<Case>,
}

#[derive(Deserialize)]
struct Case {
    scope: String,
    source: String,
    tokens: Vec<(usize, usize, Vec<String>)>,
}

fn fixture() -> Fixture {
    serde_json::from_str(include_str!("fixtures/parity-lng-02-token.json")).unwrap()
}

fn ranges(tokens: &[Token]) -> Vec<(usize, usize, Vec<String>)> {
    tokens
        .iter()
        .map(|token| {
            (
                token.start_utf16,
                token.end_utf16,
                token.scopes.iter().map(ToString::to_string).collect(),
            )
        })
        .collect()
}

#[test]
fn complete_utf16_scope_stacks_match_pinned_code_oss() {
    let Fixture { external, cases } = fixture();
    let mut registry = syntactic::Registry::new();
    for grammar in external.values() {
        registry.add_json(&grammar.to_string()).unwrap();
    }
    for case in cases {
        let mut document = TextMateDocument::bundled(&case.scope)
            .unwrap_or_else(|| TextMateDocument::new(registry.grammar(&case.scope).unwrap()));
        let (tokens, _) = document.update(&case.source, || false).unwrap();
        assert_eq!(ranges(&tokens), case.tokens, "{}", case.scope);
    }
}

#[test]
fn inserted_and_deleted_regions_refresh_until_the_rule_stack_converges() {
    for (scope, start, end, body) in [
        ("source.rust", "/*\r\n", "*/\r\n", "/* nested 🦀 */"),
        ("source.rust", "r##\"\r\n", "\"##;\r\n", "string body 🦀"),
        (
            "source.json.comments",
            "/*\r\n",
            "*/\r\n",
            "\"key\": \"🦀\"",
        ),
    ] {
        let before = format!("\u{feff}\r\n{body}\r\n{body}\r\n \r\n \r\n \r\n");
        let after = format!("\u{feff}\r\n{start}{body}\r\n{end}{body}\r\n \r\n \r\n \r\n");
        let mut document = TextMateDocument::bundled(scope).unwrap();
        document.update(&before, || false).unwrap();
        for text in [&after, &before] {
            let (incremental, parsed) = document.update(text, || false).unwrap();
            let (full, all_lines) = TextMateDocument::bundled(scope)
                .unwrap()
                .update(text, || false)
                .unwrap();
            assert_eq!(ranges(&incremental), ranges(&full));
            assert!(
                parsed > 0 && parsed < all_lines,
                "{scope}: {parsed}/{all_lines}"
            );
            assert_eq!(document.update(text, || false).unwrap().1, 0);
        }
    }
}

#[test]
fn long_lines_degrade_and_cancelled_or_deep_updates_do_not_publish() {
    let mut document = TextMateDocument::bundled("source.json.comments").unwrap();
    let long = "🦀".repeat(10_001);
    let source = format!("/*\r\n{long}\r\n*/ true\r\n");
    let (tokens, _) = document.update(&source, || false).unwrap();
    assert!(tokens
        .iter()
        .all(|token| token.end_utf16 <= 4 || token.start_utf16 >= 6 + long.encode_utf16().count()));
    assert!(tokens.iter().any(|token| token
        .scopes
        .iter()
        .any(|s| s.as_ref() == "comment.block.json.comments")));

    let deep = format!("{}0{}", "[".repeat(96), "]".repeat(96));
    assert!(matches!(
        document.update(&deep, || false),
        Err(TextMateStop::BudgetExceeded)
    ));
    let mut checks = 0;
    assert!(matches!(
        document.update("true\nfalse\nnull\n", || {
            checks += 1;
            checks == 3
        }),
        Err(TextMateStop::Cancelled)
    ));
    assert_eq!(document.update(&source, || false).unwrap().1, 0);

    let (switched, _) = TextMateDocument::bundled("source.rust")
        .unwrap()
        .update("fn demo() {}", || false)
        .unwrap();
    assert!(switched
        .iter()
        .all(|token| token.scopes[0] == "source.rust"));
}
