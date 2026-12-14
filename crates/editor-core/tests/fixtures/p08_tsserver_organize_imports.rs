use super::*;

const ORIGINAL: &str = concat!(
    "/* 😀 header */\r\n",
    "import { zebra } from \"./b\"; // b comment\r\n",
    "import \"./effect\";\r\n",
    "import { unused } from \"./a\";\r\n",
    "import type { Shape } from \"./b\";\r\n",
    "import { a } from \"./a\"; // keep\r\n",
    "const x: Shape = {x: a + zebra};\r\nexport {x};\r\n",
);

fn javascript(text: &str) -> String {
    text.replace("import type { Shape } from \"./b\";\r\n", "")
        .replace("x: Shape", "x")
}

fn point(text: &str, value: &Value) -> usize {
    let count = value["line"].as_u64().unwrap() as usize - 1;
    let mut lines = text.split_inclusive('\n');
    let prefix: usize = lines.by_ref().take(count).map(str::len).sum();
    let mut remaining = value["offset"].as_u64().unwrap() as usize - 1;
    let mut offset = prefix;
    for ch in lines.next().unwrap_or("").chars() {
        if remaining == 0 {
            break;
        }
        remaining = remaining.checked_sub(ch.len_utf16()).unwrap();
        offset += ch.len_utf8();
    }
    assert_eq!(remaining, 0, "{value}");
    offset
}

fn apply(text: &str, body: &Value) -> String {
    let files = body.as_array().unwrap();
    assert_eq!(files.len(), 1, "{body}");
    let mut edits: Vec<_> = files[0]["textChanges"]
        .as_array()
        .unwrap()
        .iter()
        .map(|edit| {
            (
                point(text, &edit["start"]),
                point(text, &edit["end"]),
                edit["newText"].as_str().unwrap(),
            )
        })
        .collect();
    edits.sort_by_key(|edit| std::cmp::Reverse(edit.0));
    let mut after = text.to_owned();
    for (start, end, replacement) in edits {
        after.replace_range(start..end, replacement);
    }
    after
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_organize_imports_matches_exact_js_and_ts_text() {
    let scratch = tempfile::tempdir().unwrap();
    let root = scratch.path().join("整理😀");
    std::fs::create_dir(&root).unwrap();
    let write = |name: &str, text: &str| {
        let file = root.join(name);
        std::fs::write(&file, text).unwrap();
        file
    };
    write(
        "tsconfig.json",
        r#"{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","allowJs":true}}"#,
    );
    write("a.ts", "export const a = 1; export const unused = 2;\n");
    write(
        "b.ts",
        "export const zebra = 5; export type Shape = { x: number };\n",
    );
    write("effect.ts", "console.log('effect');\n");

    let expected = [
        (
            "All",
            concat!(
                "/* 😀 header */\r\n",
                "import { a } from \"./a\"; // keep\r\n",
                "import type { Shape } from \"./b\";\r\n",
                "import { zebra } from \"./b\"; // b comment\r\n",
                "import \"./effect\";\r\n",
                "const x: Shape = {x: a + zebra};\r\nexport { x };\r\n",
            ),
        ),
        (
            "SortAndCombine",
            concat!(
                "/* 😀 header */\r\n",
                "import { a, unused } from \"./a\";\r\n",
                "import type { Shape } from \"./b\";\r\n",
                "import { zebra } from \"./b\"; // b comment\r\n",
                "import \"./effect\";\r\n",
                "const x: Shape = {x: a + zebra};\r\nexport { x };\r\n",
            ),
        ),
        (
            "RemoveUnused",
            concat!(
                "/* 😀 header */\r\n",
                "import { zebra } from \"./b\"; // b comment\r\n",
                "import \"./effect\";\r\n",
                "import type { Shape } from \"./b\";\r\n",
                "import { a } from \"./a\"; // keep\r\n",
                "const x: Shape = {x: a + zebra};\r\nexport {x};\r\n",
            ),
        ),
    ];
    let owner = alula_tsserver_new_owner();
    for (index, (lang, extension)) in [("typescript", "ts"), ("javascript", "js")]
        .into_iter()
        .enumerate()
    {
        let text = if extension == "ts" {
            ORIGINAL.to_owned()
        } else {
            javascript(ORIGINAL)
        };
        let disk = format!("\u{feff}{text}");
        let file = write(&format!("entry.{extension}"), &disk);
        let doc = Document(433_000 + index as u64);
        let input = CString::new(text.as_str()).unwrap();
        let opened = reply(unsafe { ffi::alula_doc_open(doc.0, input.as_ptr()) });
        let version = opened["version"].as_u64().unwrap();
        attach(&doc, owner, &root, &file, lang);
        for (mode, expected) in expected {
            let input = encoded(json!({
                "version":version,"command":"organizeImports",
                "organize_imports_options":{
                    "mode":mode,
                    "configuration":{
                        "preferences":{"organizeImportsCollation":"ordinal","organizeImportsIgnoreCase":"auto"},
                        "format_options":{
                            "newLineCharacter":"\r\n",
                            "insertSpaceAfterCommaDelimiter":true,
                            "insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces":true,
                        }
                    }
                }
            }));
            let sent = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
            let generation = sent["generation"].as_u64().unwrap();
            let seq = sent["seq"].as_u64().unwrap();
            let body = wait(|| {
                let result = &reply(alula_tsserver_poll(doc.0, generation, version, seq))["result"];
                if result["status"] == "pending" {
                    return None;
                }
                assert_eq!(result["status"], "completed", "{result}");
                assert_eq!(result["response"]["success"], true, "{result}");
                Some(result["response"]["body"].clone())
            });
            let expected = if extension == "ts" {
                expected.to_owned()
            } else {
                javascript(expected)
            };
            assert_eq!(apply(&text, &body), expected, "{extension} {mode}");
            assert_eq!(std::fs::read_to_string(&file).unwrap(), disk);
        }
    }
}
