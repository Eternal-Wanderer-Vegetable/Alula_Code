//! The bundled Emmet worker has its own service owner so syntax expansion can
//! coexist with TS, HTML, CSS, and other language providers on the same document.
use super::*;
use crate::language_services::ServiceFamily;

const MAX_REQUEST_BYTES: usize = 128 * 1024;
const MAX_DOCUMENT_UTF16: usize = 1024 * 1024;
const MAX_SELECTIONS: usize = 64;

#[derive(Serialize, Deserialize)]
struct Selection {
    start: usize,
    end: usize,
    #[serde(default)]
    reversed: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AbbreviationRequest {
    doc: u64,
    version: u64,
    mode: AbbreviationMode,
    language: String,
    selections: Vec<Selection>,
    settings: Value,
    #[serde(default)]
    input: Option<String>,
    #[serde(default)]
    symbols: Vec<String>,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
enum AbbreviationMode {
    Complete,
    Expand,
    WrapWithAbbreviation,
    UpdateTag,
    RemoveTag,
    SplitJoinTag,
    MergeLines,
    ToggleComment,
    MatchTag,
    BalanceIn,
    BalanceOut,
    PrevEditPoint,
    NextEditPoint,
    SelectPrevItem,
    SelectNextItem,
    EvaluateMathExpression,
    UpdateImageSize,
    #[serde(rename = "reflectCSSValue")]
    ReflectCssValue,
}

/// Manage the bundled abbreviation provider separately from a document's
/// primary language server.
///
/// # Safety
/// Both strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_emmet_workspace(
    id: u64,
    root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    super::html::scoped_workspace_action(id, root, request, ServiceFamily::Emmet)
}

/// Query the worker using a bounded snapshot of the current Rust document.
/// Runs on the background isolate.
///
/// # Safety
/// The request must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn alula_lsp_emmet_abbreviation(
    id: u64,
    request: *const c_char,
) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        let input = match read_c_str(request) {
            Ok(text) if text.len() <= MAX_REQUEST_BYTES => text,
            Ok(_) => return err_json("InvalidArgument", json!("Emmet settings exceed the limit")),
            Err(error) => return error,
        };
        let request = match serde_json::from_str::<AbbreviationRequest>(input) {
            Ok(request) => request,
            Err(error) => return err_json("InvalidArgument", json!(error.to_string())),
        };
        let empty = || to_c_ptr(json!({"ok": true, "items": []}).to_string());
        if request.selections.is_empty()
            || request.selections.len() > MAX_SELECTIONS
            || request
                .input
                .as_ref()
                .is_some_and(|input| input.len() > 4096)
        {
            return empty();
        }
        let (server, source) = {
            let registry = registry_lock();
            let Some(document) = registry.text_buffer(request.doc) else {
                return empty();
            };
            if document.version() != request.version || document.len_utf16() > MAX_DOCUMENT_UTF16 {
                return empty();
            }
            if request.selections.iter().any(|selection| {
                selection.start > selection.end
                    || document.line_col_utf16(selection.start).is_none()
                    || document.line_col_utf16(selection.end).is_none()
            }) {
                return empty();
            }
            let Some(server) = registry.lsp_of(id) else {
                return empty();
            };
            (server, document.text())
        };

        let payload = json!({
            "mode": request.mode,
            "input": request.input,
            "language": request.language,
            "selections": request.selections,
            "settings": request.settings,
            "symbols": request.symbols,
            "source": source,
        });
        let result = server.request("alula/emmetAbbreviation", payload, 1500);
        let registry = registry_lock();
        if registry.version_of(request.doc) != Some(request.version)
            || registry
                .lsp_of(id)
                .is_none_or(|current| !Arc::ptr_eq(&server, &current))
        {
            return empty();
        }
        match result {
            Ok(items) => to_c_ptr(json!({"ok": true, "items": items}).to_string()),
            Err(error) => err_json("EmmetUnavailable", json!(error)),
        }
    }))
    .unwrap_or_else(|_| err_json("Internal", json!("panic in alula_lsp_emmet_abbreviation")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tag_actions_use_the_bounded_emmet_request() {
        for mode in [
            "wrapWithAbbreviation",
            "updateTag",
            "removeTag",
            "splitJoinTag",
            "mergeLines",
            "toggleComment",
            "matchTag",
            "balanceIn",
            "balanceOut",
            "prevEditPoint",
            "nextEditPoint",
            "selectPrevItem",
            "selectNextItem",
            "evaluateMathExpression",
            "updateImageSize",
            "reflectCSSValue",
        ] {
            let message = json!({
                "doc": 12, "version": 1, "language": "html", "mode": mode,
                "settings": {}, "input": "span", "selections": [{"start": 3, "end": 5, "reversed": true}]
            });
            let request: AbbreviationRequest = serde_json::from_value(message).unwrap();
            assert!(request.selections[0].reversed);
            assert_eq!(json!(request.mode), mode);
            assert_eq!(request.input.as_deref(), Some("span"));
        }
        assert!(serde_json::from_value::<AbbreviationMode>(json!("unknown")).is_err());
    }
}
