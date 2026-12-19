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
    edited: Option<EditedCase>,
}

#[derive(Deserialize)]
struct EditedCase {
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
                let mut incremental = TextMateDocument::with_bundle(&bundle);
                match incremental.update(&case.source, || false) {
                    Ok((tokens, _)) => {
                        let original = colorize_tokens(tokens);
                        if let Some(edited) = &case.edited {
                            let (changed, changed_lines) =
                                incremental.update(&edited.source, || false).unwrap();
                            let (fresh, full_lines) = TextMateDocument::with_bundle(&bundle)
                                .update(&edited.source, || false)
                                .unwrap();
                            assert!(
                                changed_lines > 0 && changed_lines < full_lines,
                                "{id}: editing should reuse unchanged lines ({changed_lines}/{full_lines})"
                            );
                            let changed = colorize_tokens(changed);
                            assert_eq!(changed, colorize_tokens(fresh), "{id}: fresh after edit");
                            assert_eq!(
                                changed,
                                expected_scopes(&edited.tokens),
                                "{id}: pinned after edit"
                            );

                            let (restored, restored_lines) =
                                incremental.update(&case.source, || false).unwrap();
                            let (fresh_original, full_lines) =
                                TextMateDocument::with_bundle(&bundle)
                                    .update(&case.source, || false)
                                    .unwrap();
                            assert!(
                                restored_lines < full_lines,
                                "{id}: undo should reuse unchanged lines ({restored_lines}/{full_lines})"
                            );
                            let restored = colorize_tokens(restored);
                            assert_eq!(
                                restored,
                                colorize_tokens(fresh_original),
                                "{id}: fresh after undo"
                            );
                            assert_eq!(restored, original, "{id}: undo");
                        }
                        json!({ "tokens": original })
                    }
                    Err(error) => json!({ "error": format!("{error:?}") }),
                }
            }
            None => json!({ "error": "Grammar did not compile" }),
        };
        if output.is_none() {
            assert_eq!(
                actual["tokens"],
                json!(expected_scopes(&case.tokens)),
                "{id}"
            );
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

fn colorize_tokens(tokens: Vec<Token>) -> Vec<Value> {
    tokens
        .into_iter()
        .map(|token| {
            json!({
                "start": token.start_utf16,
                "end": token.end_utf16,
                "scopes": token.scopes,
                "language": token.language_id,
            })
        })
        .collect()
}

fn expected_scopes(tokens: &[Value]) -> Vec<Value> {
    tokens
        .iter()
        .cloned()
        .map(|mut token| {
            token.as_object_mut().unwrap().remove("themes");
            token
        })
        .collect()
}

#[test]
fn compiled_editor_roots_follow_pinned_registration() {
    use crate::TextMateRoot;

    let mut reference: Reference = serde_json::from_str(include_str!(
        "../../../app/test/fixtures/parity_lng_02_colors.json"
    ))
    .unwrap();
    // The original fixture exercises cpp_embedded_latex through a LaTeX
    // host. The same source also has a separate direct-association baseline.
    let direct: Reference = serde_json::from_str(include_str!(
        "../tests/fixtures/parity-lng-02-cpp-root.json"
    ))
    .unwrap();
    assert_eq!(direct.source_ref, reference.source_ref);
    reference.cases.extend(direct.cases);
    let mut roots = BTreeMap::new();
    for entry in &super::catalog().unwrap().grammars {
        if let Some(language) = entry.language {
            roots.insert(language, entry);
        } else {
            assert!(TextMateRoot::for_language(entry.scope_name).is_none());
        }
    }
    assert_eq!(roots.len(), 72);
    for unsupported in ["plaintext", "juliamarkdown", "jsx-tags", "unknown"] {
        assert!(TextMateRoot::for_language(unsupported).is_none());
    }
    for (language, entry) in roots {
        let root = TextMateRoot::for_language(language).unwrap();
        let mut document = root.document().unwrap_or_else(|| panic!("{language}"));
        let id = format!(
            "{}#/contributes/grammars/{}",
            entry.manifest_path, entry.declaration_index
        );
        let case = reference.cases[&id].as_ref().unwrap();
        let (tokens, _) = document.update(&case.source, || false).unwrap();
        assert!(!tokens.is_empty(), "{language}");
        assert!(
            tokens.iter().all(|t| t.scopes[0] == entry.scope_name),
            "{language}"
        );
        assert_eq!(case.root, id);
        assert_eq!(
            colorize_tokens(tokens),
            expected_scopes(&case.tokens),
            "{language}"
        );
    }
}
