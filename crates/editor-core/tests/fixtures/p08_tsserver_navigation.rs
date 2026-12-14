use super::*;

const API: &str = "\u{feff}/** Number overload. */\r\n\
export function render(value: number, pad: number): string;\r\n\
/** Text overload. @param style label style. */\r\n\
export function render(value: string, style: boolean): string;\r\n\
export function render(value: string | number, style: boolean | number) { return String(value); }\r\n";
const DISK: &str = "import { render as label } from '@api';\r\n\
import marker from 'types-only';\r\n\
import { declared } from 'with-js';\r\n\
export const disk = label(1, 3);\r\n";
const UNSAVED: &str = "/* 😀 */ export const draft = label('draft', true);\r\n\
function shadow() { const label = (local: boolean) => local; return label(true); }\r\n\
console.log(marker, declared);\r\n";

fn include(root: &Path, relative: &str, text: &str) -> std::path::PathBuf {
    let file = root.join(relative);
    std::fs::create_dir_all(file.parent().unwrap()).unwrap();
    std::fs::write(&file, text).unwrap();
    file
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_navigation_resolves_aliases_overloads_and_scoped_symbols() {
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path().join("导航😀");
    std::fs::create_dir(&root).unwrap();
    write_config(
        &root.join("tsconfig.json"),
        json!({
            "compilerOptions":{
                "paths":{"@api":["./src/index.ts"]},
                "module":"Preserve","moduleResolution":"Bundler","strict":true,
            },
            "exclude":["other","node_modules"],
        }),
    );
    let api = include(&root, "src/api.ts", API);
    let barrel = include(&root, "src/index.ts", "export { render } from './api';\r\n");
    include(
        &root,
        "node_modules/types-only/package.json",
        r#"{"name":"types-only","types":"index.d.ts"}"#,
    );
    include(
        &root,
        "node_modules/types-only/index.d.ts",
        "declare const marker: string; export default marker;",
    );
    include(
        &root,
        "node_modules/with-js/package.json",
        r#"{"name":"with-js","types":"index.d.ts","main":"index.js"}"#,
    );
    include(
        &root,
        "node_modules/with-js/index.d.ts",
        "export declare const declared: number;",
    );
    include(
        &root,
        "node_modules/with-js/index.js",
        "exports.declared = 42;\n",
    );
    include(
        &root,
        "other/tsconfig.json",
        r#"{"include":["./program.ts"]}"#,
    );
    let owner = alula_tsserver_new_owner();
    let entry = root.join("entry.ts");
    let (doc, version, _) = project_doc(431_001, owner, &root, &entry, "typescript", DISK);
    let (other, other_version, _) = project_doc(
        431_002,
        owner,
        &root,
        &root.join("other/program.ts"),
        "typescript",
        "export const otherProjectMarker = 1;\n",
    );
    assert!(project_info(&other, other_version)["configFileName"]
        .as_str()
        .unwrap()
        .ends_with("/other/tsconfig.json"));
    let inserted = encoded(json!([{
        "type":"insert","offset_utf16":DISK.encode_utf16().count(),"text":UNSAVED,
    }]));
    let edited = reply(unsafe { ffi::alula_doc_apply(doc.0, version, inserted.as_ptr()) });
    let version = edited["version"].as_u64().unwrap();
    assert_eq!(std::fs::read_to_string(&entry).unwrap(), DISK);
    let position = json!({"line":5,"offset":31});
    let definition = project_reply(&doc, version, "definitionAndBoundSpan", position.clone());
    assert_eq!(definition["textSpan"]["start"], position);
    assert_eq!(definition["definitions"][0]["file"], project_path(&api));
    assert_eq!(
        definition["definitions"][0]["start"],
        json!({"line":4,"offset":17})
    );
    let references = project_reply(&doc, version, "references", position.clone());
    assert_eq!(
        references["refs"]
            .as_array()
            .unwrap()
            .iter()
            .map(|entry| entry["start"]["line"].as_u64().unwrap())
            .collect::<Vec<_>>(),
        [1, 4, 5],
    );
    let hover = project_reply(&doc, version, "quickinfo", position.clone());
    assert!(hover["displayString"]
        .as_str()
        .unwrap()
        .contains("style: boolean"));
    assert_eq!(hover["documentation"], "Text overload.");
    let shadow = project_reply(&doc, version, "quickinfo", json!({"line":6,"offset":69}));
    assert!(shadow["displayString"]
        .as_str()
        .unwrap()
        .contains("local: boolean"));
    let signature = project_reply(
        &doc,
        version,
        "signatureHelp",
        json!({"line":5,"offset":47,"triggerReason":{"kind":"invoked"}}),
    );
    assert_eq!(signature["selectedItemIndex"], 1);
    assert_eq!(signature["argumentIndex"], 1);
    assert_eq!(
        signature["items"][1]["parameters"][1]["documentation"][0]["text"],
        "label style."
    );
    let symbols = project_reply(&doc, version, "navtree", json!({}));
    assert!(symbols["childItems"]
        .as_array()
        .unwrap()
        .iter()
        .any(|item| item["text"] == "draft"));

    let marker = json!({"line":7,"offset":13});
    let declared = json!({"line":7,"offset":21});
    for (current, package) in [(&marker, "types-only"), (&declared, "with-js")] {
        let location = project_reply(&doc, version, "definitionAndBoundSpan", current.clone());
        assert!(location["definitions"][0]["file"]
            .as_str()
            .unwrap()
            .ends_with(&format!("/{package}/index.d.ts")));
    }
    assert_eq!(
        project_reply(&doc, version, "findSourceDefinition", marker),
        json!([])
    );
    assert!(
        project_reply(&doc, version, "findSourceDefinition", declared)[0]["file"]
            .as_str()
            .unwrap()
            .ends_with("/with-js/index.js")
    );

    let (barrel_doc, barrel_version, _) = project_doc(
        431_003,
        owner,
        &root,
        &barrel,
        "typescript",
        "export { render } from './api';\r\n",
    );
    let file_refs = project_reply(&barrel_doc, barrel_version, "fileReferences", json!({}));
    assert_eq!(file_refs["refs"][0]["file"], project_path(&entry));
    assert_eq!(file_refs["refs"][0]["start"]["line"], 1);
    let symbols_for = |query, all, exclude| {
        let request = encoded(json!({
            "version":version,"command":"navto",
            "arguments":{"searchValue":query,"maxResultCount":32},
            "workspace_symbol_options":{"all_projects":all,"exclude_libraries":exclude},
        }));
        let sent = reply(unsafe { alula_tsserver_request(doc.0, request.as_ptr()) });
        let generation = sent["generation"].as_u64().unwrap();
        let seq = sent["seq"].as_u64().unwrap();
        wait(|| {
            let reply = reply(alula_tsserver_poll(doc.0, generation, version, seq));
            if reply["result"]["status"] == "pending" {
                return None;
            }
            assert_eq!(reply["result"]["response"]["success"], true, "{reply}");
            Some(reply["result"]["response"]["body"].clone())
        })
    };
    assert_eq!(symbols_for("otherProjectMarker", false, true), json!([]));
    assert_eq!(
        symbols_for("otherProjectMarker", true, true)[0]["name"],
        "otherProjectMarker"
    );
    assert_eq!(symbols_for("HTMLCanvasElement", false, true), json!([]));
    assert!(symbols_for("HTMLCanvasElement", false, false)
        .as_array()
        .unwrap()
        .iter()
        .any(|item| item["name"] == "HTMLCanvasElement"));

    let (generation, seq) = request(&doc, version, "references", position);
    let edit = encoded(json!([{"type":"insert","offset_utf16":0,"text":"// newer\r\n"}]));
    reply(unsafe { ffi::alula_doc_apply(doc.0, version, edit.as_ptr()) });
    assert_eq!(
        reply(alula_tsserver_poll(doc.0, generation, version, seq))["result"]["status"],
        "stale"
    );
    println!("Verified unsaved UTF-16 ranges, redirected sources, overload, project-scoped symbols and stale cancellation");
}
