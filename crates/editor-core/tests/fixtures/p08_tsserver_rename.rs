use super::*;

fn scoped(doc: &Document, version: u64, command: &str, arguments: Value) -> Value {
    let input = encoded(json!({
        "version":version,"command":command,"arguments":arguments,
        "rename_options":{
            "format_options":{"newLineCharacter":"\n"},
            "preferences":{
                "allowRenameOfImportPath":true,
                "providePrefixAndSuffixTextForRename":true,
            }
        }
    }));
    let sent = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    let generation = sent["generation"].as_u64().unwrap();
    let seq = sent["seq"].as_u64().unwrap();
    wait(|| {
        let result = &reply(alula_tsserver_poll(doc.0, generation, version, seq))["result"];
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
fn native_rename_distinguishes_aliases_and_subdirectory_moves() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("改名😀");
    let write = |file: &str, text: &str| {
        let path = root.join(file);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, text).unwrap();
        path
    };
    write(
        "tsconfig.json",
        r#"{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","paths":{"@old/*":["./src/*"],"@new/*":["./new/*"]},"strict":true},"exclude":["excluded"]}"#,
    );
    let declaration = "/** API. */\r\nexport const count = 4;\r\n";
    let exported = write("src/math.ts", &format!("\u{feff}{declaration}"));
    let disk_caller = "import { count as current } from \"@old/math\";\r\n";
    let caller = write("consumer/main.ts", disk_caller);
    write(
        "consumer/other.ts",
        "import { count } from \"../src/math\";\r\nconsole.log(count);\r\n",
    );
    write("src/index.ts", "export { count } from \"./math\";\r\n");
    let excluded = write(
        "excluded/omit.ts",
        "import { count } from \"../src/math\";\nconsole.log(count);\n",
    );
    let moved = root.join("new/math.ts");
    std::fs::create_dir_all(moved.parent().unwrap()).unwrap();
    let draft = format!("{disk_caller}/* 😀 */ const draft = current;\r\n");
    let symbol = Document(434_000);
    let consumer = Document(434_001);
    let open = |doc: &Document, text: &str| {
        let text = CString::new(text).unwrap();
        reply(unsafe { ffi::alula_doc_open(doc.0, text.as_ptr()) })["version"]
            .as_u64()
            .unwrap()
    };
    let owner = alula_tsserver_new_owner();
    let version = open(&symbol, declaration);
    let caller_version = open(&consumer, &draft);
    attach(&consumer, owner, &root, &caller, "typescript");
    attach(&symbol, owner, &root, &exported, "typescript");
    let result = scoped(
        &symbol,
        version,
        "rename",
        json!({"line":2,"offset":16,"findInComments":false,"findInStrings":false}),
    );
    assert_eq!(result["info"]["canRename"], true);
    assert_eq!(result["info"]["triggerSpan"]["start"]["offset"], 14);
    let bindings = result["locs"].as_array().unwrap();
    assert_eq!(bindings.len(), 4);
    assert!(bindings.iter().any(|binding| {
        binding["file"].as_str().unwrap().ends_with("/src/index.ts")
            && binding["locs"][0]["suffixText"] == " as count"
    }));
    let local = scoped(
        &consumer,
        caller_version,
        "rename",
        json!({"line":2,"offset":27,"findInComments":false,"findInStrings":false}),
    );
    assert_eq!(local["info"]["displayName"], "current");
    assert_eq!(local["locs"].as_array().unwrap().len(), 1);
    assert_eq!(local["locs"][0]["locs"].as_array().unwrap().len(), 2);
    assert_eq!(local["info"]["triggerSpan"]["start"]["offset"], 24);
    let edits = scoped(
        &symbol,
        version,
        "getEditsForFileRename",
        json!({"oldFilePath":exported,"newFilePath":moved}),
    );
    assert_eq!(edits.as_array().unwrap().len(), 3);
    for (suffix, replacement) in [
        ("/consumer/main.ts", "@new/math"),
        ("/consumer/other.ts", "../new/math"),
        ("/src/index.ts", "../new/math"),
    ] {
        let edit = edits
            .as_array()
            .unwrap()
            .iter()
            .find(|edit| edit["fileName"].as_str().unwrap().ends_with(suffix))
            .unwrap();
        assert_eq!(edit["textChanges"][0]["newText"], replacement);
    }
    assert!(exported.exists() && !moved.exists() && excluded.exists());
    assert_eq!(std::fs::read_to_string(caller).unwrap(), disk_caller);
}
