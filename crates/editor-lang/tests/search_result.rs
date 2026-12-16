use editor_lang::TextMateDocument;

#[test]
fn search_result_uses_pinned_grammar() {
    let mut document = TextMateDocument::bundled("text.searchResult").unwrap();
    let text = "# Query: 😀\r\n\r\n样本.txt:\r\n  1  before\r\n  2: 😀\r\n";
    let (tokens, _) = document.update(text, || false).unwrap();
    for (needle, scope) in [
        ("# Query", "meta.header.search"),
        ("样本", "meta.path.search"),
        (
            "1  before",
            "meta.resultLinePrefix.contextLinePrefix.search",
        ),
        ("2: 😀", "meta.resultLinePrefix.matchLinePrefix.search"),
    ] {
        let offset = text.split_once(needle).unwrap().0.encode_utf16().count();
        let token = tokens
            .iter()
            .find(|t| t.start_utf16 <= offset && offset < t.end_utf16)
            .unwrap();
        assert_eq!(token.scopes[0], "text.searchResult");
        assert!(
            token.scopes.iter().any(|s| s == scope),
            "{needle} {token:?}"
        );
    }
}
