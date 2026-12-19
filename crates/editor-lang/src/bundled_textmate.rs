//! Resolve pinned TextMate contributions using the same registration order as Code-OSS.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::{Arc, LazyLock, OnceLock};

use regex::Regex;
use serde::Deserialize;
use syntactic::{Grammar, Registry};

use crate::TextMateDocument;

include!(concat!(env!("OUT_DIR"), "/textmate_assets.rs"));

pub(super) const HTML: &str = "text.html.derivative";
pub(super) const MARKDOWN: &str = "text.html.markdown";
static SEARCH_GRAMMAR: OnceLock<Option<Bundle>> = OnceLock::new();
static HTML_GRAMMAR: OnceLock<Option<Bundle>> = OnceLock::new();
static MARKDOWN_GRAMMAR: OnceLock<Option<Bundle>> = OnceLock::new();

#[derive(Deserialize)]
struct Catalog<'a> {
    #[serde(borrow)]
    grammars: Vec<Declaration<'a>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Declaration<'a> {
    scope_name: &'a str,
    language: Option<&'a str>,
    #[cfg(test)]
    manifest_path: &'a str,
    #[cfg(test)]
    declaration_index: usize,
    asset: &'a str,
    registration_index: usize,
    #[serde(borrow)]
    includes: Vec<&'a str>,
    #[serde(borrow, default)]
    capture_only_includes: Vec<&'a str>,
    #[serde(borrow)]
    inject_to: Vec<&'a str>,
    #[serde(borrow)]
    embedded_languages: HashMap<&'a str, &'a str>,
    #[serde(borrow)]
    token_types: BTreeMap<&'a str, TokenType>,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum TokenType {
    Other,
    Comment,
    String,
    Regex,
}

impl TokenType {
    fn label(self) -> &'static str {
        match self {
            Self::Other => "Other",
            Self::Comment => "Comment",
            Self::String => "String",
            Self::Regex => "RegEx",
        }
    }
}

pub(super) struct Bundle {
    pub grammar: Arc<Grammar>,
    pub metadata: Arc<Metadata>,
}

pub(super) fn bundled(scope: &str) -> Option<&'static Bundle> {
    let cache = match scope {
        HTML => &HTML_GRAMMAR,
        MARKDOWN => &MARKDOWN_GRAMMAR,
        "text.searchResult" => &SEARCH_GRAMMAR,
        _ => return None,
    };
    cache.get_or_init(|| compile(scope, None)).as_ref()
}

fn compile(scope: &str, missing: Option<&str>) -> Option<Bundle> {
    compile_declaration(scope, missing, None)
}

fn catalog() -> Option<&'static Catalog<'static>> {
    static CATALOG: LazyLock<Option<Catalog<'static>>> = LazyLock::new(|| {
        let mut catalog: Catalog<'static> = serde_json::from_str(include_str!(
            "../../../app/assets/bundled_grammars/catalog.json"
        ))
        .ok()?;
        catalog
            .grammars
            .sort_by_key(|entry| entry.registration_index);
        Some(catalog)
    });
    CATALOG.as_ref()
}

/// Direct editor roots are selected by language, not by scope. Several
/// languages share the same grammar file but have distinct root metadata.
pub struct TextMateRoot {
    pub language: &'static str,
    declaration: &'static Declaration<'static>,
}

impl TextMateRoot {
    pub fn for_language(language: &str) -> Option<Self> {
        let declaration = catalog()?
            .grammars
            .iter()
            .rev()
            .find(|entry| entry.language == Some(language))?;
        Some(Self {
            language: declaration.language?,
            declaration,
        })
    }

    /// Reuse the existing shared roots. Other compiled grammars live only
    /// as long as the active document's bounded line cache.
    pub fn document(&self) -> Option<TextMateDocument> {
        let entry = self.declaration;
        if let Some(bundle) = bundled(entry.scope_name) {
            return Some(TextMateDocument::with_bundle(bundle));
        }
        let bundle = compile_declaration(entry.scope_name, None, Some(entry.registration_index))?;
        Some(TextMateDocument::with_bundle(&bundle))
    }
}

fn compile_declaration(
    scope: &str,
    missing: Option<&str>,
    registration_index: Option<usize>,
) -> Option<Bundle> {
    let catalog = catalog()?;
    let mut by_scope: HashMap<_, _> = catalog
        .grammars
        .iter()
        .map(|entry| (entry.scope_name, entry))
        .collect();
    let root = match registration_index {
        Some(index) => catalog
            .grammars
            .get(index)
            .filter(|entry| entry.registration_index == index && entry.scope_name == scope)?,
        None => by_scope.get(scope)?,
    };
    let root_language = match registration_index {
        Some(_) => root.language.unwrap_or(root.scope_name),
        None => root.language?,
    };
    by_scope.insert(scope, root);
    let mut embedded = root.embedded_languages.clone();
    let mut injections = Vec::new();
    let mut pending = vec![root.scope_name];
    for entry in &catalog.grammars {
        for target in &entry.inject_to {
            if scope_matches(scope, target) {
                injections.push((target.len(), entry.scope_name));
                pending.push(entry.scope_name);
            }
            // The pinned factory inherits injection rules from scope prefixes.
            // Its embedded-language maps are merged only for the exact root.
            if scope == *target {
                embedded.extend(&entry.embedded_languages);
            }
        }
    }

    let mut registry = Registry::new();
    let mut visited = HashSet::new();
    while let Some(scope) = pending.pop() {
        if Some(scope) == missing || !visited.insert(scope) {
            continue;
        }
        let Some(entry) = by_scope.get(scope) else {
            continue;
        };
        let name = entry.asset.rsplit('/').next()?;
        let Some((_, source)) = ASSETS.iter().find(|(asset, _)| *asset == name) else {
            continue;
        };
        let loaded = if scope == "text.git-commit" {
            // Match vscode-textmate's end-of-input anchor on synthetic line
            // breaks so the verbose commit diff stays open across lines.
            registry.add_json(&source.replacen(
                r#""end": "\\z""#,
                r#""end": "$(?!\\n)(?<!\\n)""#,
                1,
            ))
        } else if name.ends_with(".json") {
            registry.add_json(source)
        } else {
            registry.add_plist(source)
        };
        if loaded.is_ok_and(|loaded_scope| loaded_scope == scope) {
            pending.extend(
                entry
                    .includes
                    .iter()
                    // The fixed dependency walker discovers external rules
                    // through patterns. Capture rules can use a grammar
                    // already registered by another path.
                    .filter(|include| !entry.capture_only_includes.contains(include))
                    .map(|include| include.split_once('#').map_or(*include, |(scope, _)| scope)),
            );
        }
    }
    // At equal prefix depth, preserve the contribution order for selector ties.
    injections.sort_by_key(|(depth, _)| *depth);
    for (_, injector) in injections {
        registry.inject(injector, scope);
    }
    let grammar = registry.grammar(scope).ok()?;
    let metadata = Arc::new(Metadata {
        root_language,
        embedded,
        token_types: root
            .token_types
            .iter()
            .map(|(selector, kind)| (selector.split_ascii_whitespace().collect(), *kind))
            .collect(),
    });
    Some(Bundle { grammar, metadata })
}

pub(super) struct Metadata {
    root_language: &'static str,
    embedded: HashMap<&'static str, &'static str>,
    // The pinned HTML overrides are ordered paths of scope prefixes.
    token_types: Vec<(Vec<&'static str>, TokenType)>,
}

impl Metadata {
    pub(super) fn for_scopes(&self, scopes: &[&str]) -> (&'static str, &'static str) {
        static STANDARD_TYPE: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(r"(?-u:\b(comment|string|regex|meta\.embedded)\b)").unwrap()
        });

        let mut language = self.root_language;
        let mut kind = TokenType::Other;
        for scope in scopes {
            let mut prefix = *scope;
            loop {
                if let Some(id) = self.embedded.get(prefix) {
                    language = id;
                    break;
                }
                let Some((parent, _)) = prefix.rsplit_once('.') else {
                    break;
                };
                prefix = parent;
            }
            if let Some(matched) = STANDARD_TYPE.find(scope) {
                kind = match matched.as_str() {
                    "comment" => TokenType::Comment,
                    "string" => TokenType::String,
                    "regex" => TokenType::Regex,
                    _ => TokenType::Other,
                };
            }
        }
        for (selector, override_kind) in &self.token_types {
            let mut remaining = scopes.iter();
            if selector
                .iter()
                .all(|prefix| remaining.any(|scope| scope_matches(scope, prefix)))
            {
                kind = *override_kind;
            }
        }
        (language, kind.label())
    }
}

fn scope_matches(scope: &str, prefix: &str) -> bool {
    scope == prefix
        || scope
            .strip_prefix(prefix)
            .is_some_and(|rest| rest.starts_with('.'))
}

#[cfg(test)]
#[path = "colorize_parity.rs"]
mod colorize_parity;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::TextMateDocument;

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Fixture {
        groups: Vec<Group>,
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Group {
        scope: String,
        missing_scope: Option<String>,
        cases: Vec<Case>,
    }

    #[derive(Deserialize)]
    struct Case {
        name: String,
        source: String,
        tokens: Vec<ExpectedToken>,
    }

    type ExpectedToken = (usize, usize, Vec<String>, String, String);

    #[test]
    fn injection_scopes_and_metadata_match_fixed_code_oss() {
        let fixture: Fixture =
            serde_json::from_str(include_str!("../tests/fixtures/parity-lng-02-inject.json"))
                .unwrap();
        for group in fixture.groups {
            let missing_bundle = group
                .missing_scope
                .as_deref()
                .map(|missing| compile(&group.scope, Some(missing)).unwrap());
            let document = || {
                if let Some(bundle) = &missing_bundle {
                    TextMateDocument::with_bundle(bundle)
                } else {
                    TextMateDocument::bundled(&group.scope).unwrap()
                }
            };
            let mut incremental = document();
            for case in group.cases {
                let (tokens, parsed) = incremental.update(&case.source, || false).unwrap();
                let (_, full_lines) = document().update(&case.source, || false).unwrap();
                let actual: Vec<ExpectedToken> = tokens
                    .into_iter()
                    .map(|token| {
                        (
                            token.start_utf16,
                            token.end_utf16,
                            token.scopes.into_iter().map(|s| s.into_owned()).collect(),
                            token.language_id.unwrap().to_owned(),
                            token.token_type.unwrap().to_owned(),
                        )
                    })
                    .collect();
                assert_eq!(actual.len(), case.tokens.len(), "{}", case.name);
                for (actual, expected) in actual.iter().zip(case.tokens) {
                    assert_eq!(actual, &expected, "{}", case.name);
                }
                if matches!(case.name.as_str(), "script-opener-edit" | "restored-math") {
                    assert!(
                        parsed > 0 && parsed < full_lines,
                        "{}: {parsed}/{full_lines}",
                        case.name
                    );
                }
                assert_eq!(incremental.update(&case.source, || false).unwrap().1, 0);
            }
        }
    }
}
