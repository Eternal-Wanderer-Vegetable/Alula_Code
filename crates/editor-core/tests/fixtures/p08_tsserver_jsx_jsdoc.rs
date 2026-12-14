use super::*;

fn file_request(
    doc: &Document,
    version: u64,
    command: &str,
    line: usize,
    offset: usize,
    preferences: Option<Value>,
) -> Value {
    let mut input = json!({
        "version": version, "command": command, "arguments": {"line": line, "offset": offset, "includeInsertTextCompletions": true},
    });
    if let Some(preferences) = preferences {
        input["completion_options"] = json!({
            "format_options": {
                "newLineCharacter": "\n", "tabSize": 2, "indentSize": 2, "convertTabsToSpaces": true,
            },
            "preferences": preferences,
        });
    }
    let input = encoded(input);
    let response = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    let generation = response["generation"].as_u64().unwrap();
    let seq = response["seq"].as_u64().unwrap();
    wait(|| {
        let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
        match result["result"]["status"].as_str() {
            Some("pending") => None,
            Some("completed") => Some(result["result"]["response"].clone()),
            other => panic!("Unexpected request state {other:?}: {result}"),
        }
    })
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_jsx_and_jsdoc_use_the_script_kind_and_configured_template_preferences() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("组件😀");
    std::fs::create_dir(&root).unwrap();
    std::fs::write(
        root.join("tsconfig.json"),
        r#"{"compilerOptions":{"jsx":"preserve","allowJs":true,"checkJs":true,"strict":true}}"#,
    )
    .unwrap();
    let owner = alula_tsserver_new_owner();
    let open = |id, name: &str, text: &str, language| {
        let path = root.join(name);
        std::fs::write(&path, format!("\u{feff}{text}")).unwrap();
        let doc = Document(id);
        let input = CString::new(text).unwrap();
        let opened = reply(unsafe { ffi::alula_doc_open(id, input.as_ptr()) });
        let version = opened["version"].as_u64().unwrap();
        attach(&doc, owner, &root, &path, language);
        (doc, version)
    };

    let card = "function Card(p: { title: string; count?: number }) { return null; }\r\n";
    let line = r#"export const element = /* 😀 */ <Card title="ok">"#;
    let offset = line.encode_utf16().count() + 1;
    let (tsx, version) = open(
        436_001,
        "closing.tsx",
        &format!("{card}{line}"),
        "typescriptreact",
    );
    let tag = file_request(&tsx, version, "jsxClosingTag", 2, offset, None);
    assert_eq!(tag["body"], json!({"newText":"</Card>","caretOffset":0}));

    let generic = "export const identity = <T,>(x: T) => x;";
    let offset = generic.find('>').unwrap() + 2;
    let (tsx, version) = open(436_002, "generic.tsx", generic, "typescriptreact");
    let ambiguity = file_request(&tsx, version, "jsxClosingTag", 1, offset, None);
    assert!(ambiguity["body"].is_null(), "{ambiguity}");

    let incomplete = "export const element = <Card title=\"";
    let (tsx, version) = open(436_007, "incomplete.tsx", incomplete, "typescriptreact");
    let tag = file_request(
        &tsx,
        version,
        "jsxClosingTag",
        1,
        incomplete.len() + 1,
        None,
    );
    assert!(tag["body"].is_null(), "{tag}");

    let fragment = "export const element = <>";
    let (jsx, version) = open(436_003, "fragment.jsx", fragment, "javascriptreact");
    let tag = file_request(&jsx, version, "jsxClosingTag", 1, fragment.len() + 1, None);
    assert_eq!(tag["body"]["newText"], "</>");

    let line = "export const element = <Card ti />;";
    let (tsx, version) = open(
        436_004,
        "props.tsx",
        &format!("{card}{line}"),
        "typescriptreact",
    );
    let offset = line.find("ti ").unwrap() + 3;
    for (style, expected) in [
        ("auto", json!("title=\"$1\"")),
        ("braces", json!("title={$1}")),
        ("none", Value::Null),
    ] {
        let completion = file_request(
            &tsx,
            version,
            "completionInfo",
            2,
            offset,
            Some(
                json!({"jsxAttributeCompletionStyle": style, "includeCompletionsWithSnippetText": true}),
            ),
        );
        let property = completion["body"]["entries"]
            .as_array()
            .unwrap()
            .iter()
            .find(|item| item["name"] == "title")
            .unwrap();
        assert_eq!(property["kind"], "property");
        assert_eq!(property["insertText"], expected, "{style}");
    }

    let line = r#"export const element = <Card title="ok" />;"#;
    let (tsx, version) = open(
        436_005,
        "hover.tsx",
        &format!("{card}{line}"),
        "typescriptreact",
    );
    let hover = file_request(
        &tsx,
        version,
        "quickinfo",
        2,
        line.find("title").unwrap() + 2,
        None,
    );
    assert_eq!(hover["body"]["displayString"], "(property) title: string");

    let js = "/** */\r\nexport function add(left, right) { return left + right; }\r\n";
    let (js, version) = open(436_006, "add.js", js, "javascript");
    let template = file_request(
        &js,
        version,
        "docCommentTemplate",
        1,
        4,
        Some(json!({"generateReturnInDocTemplate": true})),
    );
    assert_eq!(
        template["body"]["newText"],
        "/**\n * \n * @param {any} left\n * @param {any} right\n * @returns\n */"
    );
    let template = file_request(
        &js,
        version,
        "docCommentTemplate",
        1,
        4,
        Some(json!({"generateReturnInDocTemplate": false})),
    );
    assert_eq!(
        template["body"]["newText"],
        "/**\n * \n * @param {any} left\n * @param {any} right\n */"
    );
}
