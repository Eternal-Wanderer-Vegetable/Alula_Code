use super::*;

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_completion_preserves_source_identity_and_import_preferences() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("补全😀");
    let write = |name: &str, text: &str| {
        let file = root.join(name);
        std::fs::create_dir_all(file.parent().unwrap()).unwrap();
        std::fs::write(&file, text).unwrap();
        file
    };
    write(
        "tsconfig.json",
        r#"{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","paths":{"@lib/*":["./src/*"]},"verbatimModuleSyntax":true},"include":["**/*.ts"]}"#,
    );
    write(
        "package.json",
        r#"{"name":"fixture","dependencies":{"sample-pkg":"1.0.0"}}"#,
    );
    write(
        "node_modules/sample-pkg/package.json",
        r#"{"name":"sample-pkg","exports":{"./feature":{"types":"./public.d.ts"}}}"#,
    );
    write(
        "node_modules/sample-pkg/public.d.ts",
        "export declare function packageFeature(): number;\n",
    );
    write(
        "src/alpha.ts",
        "export const alpha = 1;\n/** Alpha export. */\nexport function duplicate() { return 1; }\nexport type PublicShape = { a: number };\n",
    );
    write(
        "src/beta.ts",
        "/** Beta export. */\nexport function duplicate() { return 'b'; }\n",
    );
    let text = concat!(
        "\u{feff}import { alpha } from \"@lib/alpha\";\r\n",
        "/* 😀 */ const result = dup;\r\n",
        "let record: PublicSh;\r\n",
        "const feature = packageFeat;\r\n",
        "import { beta } from \"./src/be\";\r\n",
        "import { dup as lib } from \"@lib/al\";\r\n",
        "import { packageFeature as p } from \"sample-pkg/fea\";\r\n",
    );
    let file = write("app.ts", text);
    let document = Document(432_000);
    let input = CString::new(text).unwrap();
    let opened = reply(unsafe { ffi::alula_doc_open(document.0, input.as_ptr()) });
    let version = opened["version"].as_u64().unwrap();
    attach(
        &document,
        alula_tsserver_new_owner(),
        &root,
        &file,
        "typescript",
    );

    let complete =
        |command: &str, line: usize, token: &str, auto: bool, identity: Option<Value>| {
            let prefix = text
                .trim_start_matches('\u{feff}')
                .lines()
                .nth(line - 1)
                .unwrap();
            let prefix = &prefix[..prefix.find(token).unwrap() + token.len()];
            let mut arguments = json!({
                "line":line, "offset":prefix.encode_utf16().count() + 1,
            });
            if let Some(identity) = identity {
                arguments["entryNames"] = json!([identity]);
            } else {
                arguments["includeExternalModuleExports"] = json!(auto);
                arguments["includeInsertTextCompletions"] = json!(true);
            }
            let input = encoded(json!({
                "version":version,"command":command,"arguments":arguments,
                "completion_options":{
                    "format_options":{"newLineCharacter":"\r\n"},
                    "preferences":{
                        "includeCompletionsForModuleExports":auto,
                        "importModuleSpecifierPreference":"non-relative",
                        "preferTypeOnlyAutoImports":true,
                        "quotePreference":"double",
                        "useLabelDetailsInCompletionEntries":true,
                    }
                }
            }));
            let result = reply(unsafe { alula_tsserver_request(document.0, input.as_ptr()) });
            let seq = result["seq"].as_u64().unwrap();
            let generation = result["generation"].as_u64().unwrap();
            wait(|| {
                let result = reply(alula_tsserver_poll(document.0, generation, version, seq));
                if result["result"]["status"] == "pending" {
                    return None;
                }
                let result = &result["result"];
                assert_eq!(result["status"], "completed", "{result}");
                assert_eq!(result["response"]["success"], true, "{result}");
                Some(result["response"]["body"].clone())
            })
        };
    let list = complete("completionInfo", 2, "dup", true, None);
    assert_eq!(
        list["optionalReplacementSpan"]["start"]["offset"], 25,
        "{list}"
    );
    let candidates = list["entries"].as_array().unwrap();
    let alpha = candidates
        .iter()
        .find(|item| item["name"] == "duplicate" && item["source"] == "@lib/alpha")
        .unwrap();
    let beta = candidates
        .iter()
        .find(|item| item["name"] == "duplicate" && item["source"] == "@lib/beta")
        .unwrap();
    assert_eq!(alpha["sortText"], beta["sortText"]);
    assert_ne!(alpha["data"], beta["data"]);
    let detail = |item: &Value, line, prefix| {
        complete(
            "completionEntryDetails",
            line,
            prefix,
            true,
            Some(json!({
                "name":item["name"],"source":item["source"],"data":item["data"],
            })),
        )
    };
    let alpha_detail = detail(alpha, 2, "dup");
    assert_eq!(alpha_detail[0]["documentation"][0]["text"], "Alpha export.");
    assert_eq!(
        alpha_detail[0]["codeActions"][0]["changes"][0]["textChanges"][0]["newText"],
        ", duplicate"
    );
    let beta_detail = detail(beta, 2, "dup");
    assert_eq!(beta_detail[0]["documentation"][0]["text"], "Beta export.");
    assert!(
        beta_detail[0]["codeActions"][0]["changes"][0]["textChanges"][0]["newText"]
            .as_str()
            .unwrap()
            .contains("\"@lib/beta\"")
    );
    let types = complete("completionInfo", 3, "PublicSh", true, None);
    let public_type = types["entries"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["name"] == "PublicShape")
        .unwrap();
    let type_detail = detail(public_type, 3, "PublicSh");
    assert_eq!(
        type_detail[0]["codeActions"][0]["changes"][0]["textChanges"][0]["newText"],
        ", type PublicShape"
    );
    let package = complete("completionInfo", 4, "packageFeat", true, None);
    assert!(package["entries"].as_array().unwrap().iter().any(|item| {
        item["name"] == "packageFeature" && item["source"] == "sample-pkg/feature"
    }));
    for (line, prefix, name) in [
        (5, "./src/be", "beta"),
        (6, "@lib/al", "alpha"),
        (7, "sample-pkg/fea", "feature"),
    ] {
        let paths = complete("completionInfo", line, prefix, true, None);
        assert!(
            paths["entries"]
                .as_array()
                .unwrap()
                .iter()
                .any(|item| { item["name"] == name && item["kind"] == "script" }),
            "{paths}"
        );
    }
    let disabled = complete("completionInfo", 2, "dup", false, None);
    assert!(disabled["entries"]
        .as_array()
        .unwrap()
        .iter()
        .all(|item| item["hasAction"] != true));
    reply(alula_tsserver_stop(document.0));
}
