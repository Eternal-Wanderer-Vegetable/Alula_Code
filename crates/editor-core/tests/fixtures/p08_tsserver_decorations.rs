use super::*;

fn editor_feature(
    doc: &Document,
    version: u64,
    command: &str,
    arguments: Value,
    options: Option<Value>,
) -> Value {
    let mut input = json!({"version": version, "command": command, "arguments": arguments});
    if let Some(options) = options {
        input["editor_feature_options"] = options;
    }
    let input = encoded(input);
    let sent = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    let generation = sent["generation"].as_u64().unwrap();
    let seq = sent["seq"].as_u64().unwrap();
    wait(|| {
        let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
        let result = &result["result"];
        if result["status"] == "pending" {
            return None;
        }
        assert_eq!(result["status"], "completed", "{result}");
        assert_eq!(result["response"]["success"], true, "{result}");
        Some(result["response"]["body"].clone())
    })
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_formatting_classification_lenses_and_hints_keep_protocol_coordinates() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("装饰😀");
    std::fs::create_dir(&root).unwrap();
    std::fs::write(
        root.join("tsconfig.json"),
        r#"{"compilerOptions":{"strict":true}}"#,
    )
    .unwrap();
    let text = concat!(
        "export interface Shape { size(): number; }\n",
        "export class Circle implements Shape {size(){return 5}}\n",
        "export function distance(radius:number,scale:number){return radius*scale}\n",
        "export const measure=/* 😀 */distance(4,2)\n",
        "export const current: Shape=new Circle()\n",
    );
    let file = root.join("decor.ts");
    std::fs::write(&file, format!("\u{feff}{}", text.replace('\n', "\r\n"))).unwrap();
    let document = Document(437_001);
    let source = CString::new(text).unwrap();
    let opened = reply(unsafe { ffi::alula_doc_open(document.0, source.as_ptr()) });
    let version = opened["version"].as_u64().unwrap();
    attach(
        &document,
        alula_tsserver_new_owner(),
        &root,
        &file,
        "typescript",
    );
    let format_options = json!({
        "preferences": {},
        "format_options": {
            "tabSize":2,"indentSize":2,"convertTabsToSpaces":true,"newLineCharacter":"\n",
            "insertSpaceAfterCommaDelimiter":false,"insertSpaceBeforeAndAfterBinaryOperators":true,
            "insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces":true,"semicolons":"insert",
        },
    });
    let format = editor_feature(
        &document,
        version,
        "format",
        json!({"line":2,"offset":1,"endLine":5,"endOffset":1}),
        Some(format_options.clone()),
    );
    let format = format.as_array().unwrap();
    assert!(format
        .iter()
        .all(|edit| edit["start"]["line"].as_i64().unwrap() >= 2));
    let punctuation: Vec<_> = format
        .iter()
        .filter(|edit| edit["start"] == json!({"line": 2, "offset": 54}))
        .map(|edit| edit["newText"].as_str().unwrap())
        .collect();
    assert_eq!(punctuation, [";", " "]);
    let on_type = editor_feature(
        &document,
        version,
        "formatonkey",
        json!({"line":2,"offset":56,"key":"}"}),
        Some(format_options),
    );
    assert!(on_type
        .as_array()
        .unwrap()
        .iter()
        .any(|edit| edit["newText"] == ";"));

    let length = text.encode_utf16().count();
    let semantic = editor_feature(
        &document,
        version,
        "encodedSemanticClassifications-full",
        json!({"start":0,"length":length,"format":"2020"}),
        None,
    );
    let distance = text[..text.rfind("distance(").unwrap()]
        .encode_utf16()
        .count();
    let (spans, remainder) = semantic["spans"].as_array().unwrap().as_chunks::<3>();
    assert!(remainder.is_empty());
    assert!(spans
        .iter()
        .any(|span| *span == [json!(distance), json!(8), json!(2816)]));

    let hints = editor_feature(
        &document,
        version,
        "provideInlayHints",
        json!({"start":0,"length":length}),
        Some(json!({
            "format_options": {},
            "preferences": {
                "includeInlayParameterNameHints":"all","includeInlayVariableTypeHints":true,
                "includeInlayFunctionLikeReturnTypeHints":true,"interactiveInlayHints":true,
            }
        })),
    );
    let items = hints.as_array().unwrap();
    let radius = items
        .iter()
        .find(|hint| hint["displayParts"][0]["text"] == "radius")
        .unwrap();
    assert_eq!(radius["position"], json!({"line":4,"offset":39}));
    assert_eq!(
        radius["displayParts"][0]["span"]["start"],
        json!({"line":3,"offset":26})
    );
    assert!(items.iter().any(|hint| {
        hint["kind"] == "Type" && hint["position"] == json!({"line":4,"offset":21})
    }));

    let tree = editor_feature(&document, version, "navtree", json!({}), None);
    let shape = tree["childItems"]
        .as_array()
        .unwrap()
        .iter()
        .find(|node| node["text"] == "Shape")
        .unwrap();
    assert_eq!(shape["nameSpan"]["start"], json!({"line":1,"offset":18}));
    let implementations = editor_feature(
        &document,
        version,
        "implementation",
        json!({"line":1,"offset":18}),
        None,
    );
    assert_eq!(implementations[0]["start"], json!({"line":2,"offset":14}));
    let references = editor_feature(
        &document,
        version,
        "references",
        json!({"line":3,"offset":17}),
        None,
    );
    let references = references["refs"].as_array().unwrap();
    assert_eq!(
        references
            .iter()
            .filter(|item| item["isDefinition"] == false)
            .count(),
        1
    );
    assert_eq!(references[1]["start"], json!({"line":4,"offset":30}));
}
