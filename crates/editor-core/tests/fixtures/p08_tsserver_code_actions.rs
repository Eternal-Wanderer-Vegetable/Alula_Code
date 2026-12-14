use super::*;

fn code_action(doc: &Document, version: u64, command: &str, arguments: Value) -> Value {
    let input = encoded(json!({
        "version":version, "command":command, "arguments":arguments,
        "code_action_options":{
            "format_options":{
                "newLineCharacter":"\n","tabSize":2,"indentSize":2,"convertTabsToSpaces":true,
            },
            "preferences":{"provideRefactorNotApplicableReason":true,"quotePreference":"double"},
        }
    }));
    let sent = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    let generation = sent["generation"].as_u64().unwrap();
    let seq = sent["seq"].as_u64().unwrap();
    wait(|| {
        let reply = &reply(alula_tsserver_poll(doc.0, generation, version, seq))["result"];
        if reply["status"] == "pending" {
            return None;
        }
        assert_eq!(reply["status"], "completed", "{reply}");
        assert_eq!(reply["response"]["success"], true, "{reply}");
        Some(reply["response"]["body"].clone())
    })
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_quick_fixes_and_extraction_preserve_protocol_details() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("修复😀");
    std::fs::create_dir(&root).unwrap();
    std::fs::write(
        root.join("tsconfig.json"),
        r#"{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","strict":true}}"#,
    )
    .unwrap();
    let library = "export function materialize(x: number) { return x; }\r\nexport class Box {}\r\n";
    let lib = root.join("lib.ts");
    std::fs::write(&lib, library).unwrap();
    let source = concat!(
        "import { Box } from \"./lib\";\r\n",
        "/* 😀 */ materialize(2);\r\n",
        "materialize(3);\r\n",
        "const box = new Box();\r\n",
        "box.missing();\r\n",
        "export function calculate(left: number, right: number) {\r\n",
        "  return left + right;\r\n",
        "}\r\n",
    );
    let path = root.join("entry.ts");
    std::fs::write(&path, format!("\u{feff}{source}")).unwrap();
    let doc = Document(435_000);
    let input = CString::new(source).unwrap();
    let opened = reply(unsafe { ffi::alula_doc_open(doc.0, input.as_ptr()) });
    let version = opened["version"].as_u64().unwrap();
    attach(&doc, alula_tsserver_new_owner(), &root, &path, "typescript");
    let get_fixes = |line, start, end, code| {
        code_action(
            &doc,
            version,
            "getCodeFixes",
            json!({
                "startLine":line,"startOffset":start,"endLine":line,"endOffset":end,
                "errorCodes":[code],
            }),
        )
    };
    let import_result = get_fixes(2, 10, 21, 2304);
    let add_import = import_result
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["fixName"] == "import")
        .unwrap();
    assert_eq!(add_import["fixAllDescription"], "Add all missing imports");
    let all_imports = code_action(
        &doc,
        version,
        "getCombinedCodeFix",
        json!({
            "fixId":add_import["fixId"],
            "scope":{"type":"file","args":{"file":lib}},
        }),
    );
    assert_eq!(all_imports["changes"].as_array().unwrap().len(), 1);
    assert!(all_imports["changes"][0]["fileName"]
        .as_str()
        .unwrap()
        .ends_with("/entry.ts"));
    assert_eq!(
        all_imports["changes"][0]["textChanges"][0]["newText"],
        ", materialize"
    );
    let member_result = get_fixes(5, 5, 12, 2339);
    let method = member_result
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["description"] == "Declare method 'missing'")
        .unwrap();
    let changes = method["changes"][0]["textChanges"].as_array().unwrap();
    assert_eq!(changes.len(), 2);
    assert_eq!(changes[0]["start"], changes[1]["start"]);
    assert!(changes[0]["newText"]
        .as_str()
        .unwrap()
        .contains("missing()"));
    assert_eq!(changes[1]["newText"], "\n");
    assert_eq!(std::fs::read_to_string(lib).unwrap(), library);

    let refactors = |line, start, end| {
        code_action(
            &doc,
            version,
            "getApplicableRefactors",
            json!({
                "startLine":line,"startOffset":start,"endLine":line,"endOffset":end,
                "triggerReason":"invoked","kind":"refactor.extract.function",
            }),
        )
    };
    let extract = refactors(7, 10, 22);
    assert!(extract.as_array().unwrap().iter().any(|group| {
        group["actions"]
            .as_array()
            .unwrap()
            .iter()
            .any(|act| act["name"] == "function_scope_0" && act["notApplicableReason"].is_null())
    }));
    let disabled = refactors(1, 1, 7);
    assert!(disabled.as_array().unwrap().iter().any(|group| {
        group["actions"]
            .as_array()
            .unwrap()
            .iter()
            .any(|act| act["notApplicableReason"] == "Statement or expression expected.")
    }));
    let edits = code_action(
        &doc,
        version,
        "getEditsForRefactor",
        json!({
            "startLine":7,"startOffset":10,"endLine":7,"endOffset":22,
            "refactor":"Extract Symbol","action":"function_scope_0",
        }),
    );
    assert_eq!(edits["renameLocation"], json!({"line":7,"offset":10}));
    assert_eq!(
        edits["edits"][0]["textChanges"][0]["newText"],
        "newFunction()"
    );
    assert!(edits["edits"][0]["textChanges"][1]["newText"]
        .as_str()
        .unwrap()
        .contains("return left + right;"));
}
