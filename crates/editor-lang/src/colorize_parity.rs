use super::{compile_declaration, Catalog};
use crate::{TextMateDocument, Token};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{collections::BTreeMap, env, fs};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Reference {
    source_ref: String,
    cases: BTreeMap<String, Option<Case>>,
}

#[derive(Deserialize)]
struct Case {
    root: String,
    source: String,
    tokens: Vec<Value>,
}

#[test]
fn collect_colorize_tokens() {
    let reference: Reference =
        serde_json::from_str(&match env::var_os("ALULA_COLORIZE_REFERENCE") {
            Some(path) => fs::read_to_string(path).unwrap(),
            None => include_str!("../../../app/test/fixtures/parity_lng_02_colors.json").into(),
        })
        .unwrap();
    let catalog_json = include_str!("../../../app/assets/bundled_grammars/catalog.json");
    let catalog: Catalog = serde_json::from_str(catalog_json).unwrap();
    let source_ref = serde_json::from_str::<Value>(catalog_json).unwrap()["sourceRef"].clone();
    assert_eq!(source_ref, reference.source_ref);
    let declarations: BTreeMap<_, _> = catalog
        .grammars
        .iter()
        .map(|entry| {
            (
                format!(
                    "{}#/contributes/grammars/{}",
                    entry.manifest_path, entry.declaration_index
                ),
                entry,
            )
        })
        .collect();
    assert_eq!(declarations.len(), catalog.grammars.len());
    let output = env::var_os("ALULA_COLORIZE_RUST_OUTPUT");
    let mut results = BTreeMap::new();
    for (id, case) in reference.cases {
        assert!(declarations.contains_key(&id), "{id}");
        let Some(case) = case else { continue };
        let root = declarations[&case.root];
        let actual = match compile_declaration(root.scope_name, None, Some(root.registration_index))
        {
            Some(bundle) => {
                match TextMateDocument::with_bundle(&bundle).update(&case.source, || false) {
                    Ok((tokens, _)) => {
                        json!({ "tokens": tokens.into_iter().map(colorize_token).collect::<Vec<_>>() })
                    }
                    Err(error) => json!({ "error": format!("{error:?}") }),
                }
            }
            None => json!({ "error": "Grammar did not compile" }),
        };
        if output.is_none() {
            let expected: Vec<_> = case
                .tokens
                .into_iter()
                .map(|mut token| {
                    token.as_object_mut().unwrap().remove("themes");
                    token
                })
                .collect();
            assert_eq!(actual["tokens"], json!(expected), "{id}");
        }
        results.insert(id, actual);
    }
    assert!(!results.is_empty());
    if let Some(path) = output {
        fs::write(
            path,
            serde_json::to_vec(&json!({
                "sourceRef": source_ref,
                "cases": results,
            }))
            .unwrap(),
        )
        .unwrap();
    }
}

fn colorize_token(token: Token) -> Value {
    json!({
        "start": token.start_utf16,
        "end": token.end_utf16,
        "scopes": token.scopes,
        "language": token.language_id,
    })
}
