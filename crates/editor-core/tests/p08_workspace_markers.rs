use alula_core::{ffi, lsp_start_for_workspace};
use editor_lsp::{path_to_uri, LspServer};
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};

const LEFT: u64 = 82_525;
const RIGHT: u64 = 82_526;
const TEXT: &str = "\u{feff}😀 abc\r\n";
static LEFT_SIGNALS: AtomicUsize = AtomicUsize::new(0);
static RIGHT_SIGNALS: AtomicUsize = AtomicUsize::new(0);

extern "C" fn left_changed() {
    LEFT_SIGNALS.fetch_add(1, Ordering::Relaxed);
}

extern "C" fn right_changed() {
    RIGHT_SIGNALS.fetch_add(1, Ordering::Relaxed);
}

fn c(text: &str) -> CString {
    CString::new(text).unwrap()
}

fn take(raw: *mut c_char) -> Value {
    let reply = unsafe { CStr::from_ptr(raw) }.to_bytes().to_vec();
    unsafe { ffi::alula_string_free(raw) };
    serde_json::from_slice(&reply).unwrap()
}

fn command(root: &Path) -> Vec<String> {
    vec![
        env!("CARGO_BIN_EXE_async_completion_fake_lsp").into(),
        root.join("wire.log").to_str().unwrap().into(),
        "0".into(),
        "marker-owners".into(),
    ]
}

fn start(id: u64, root: &Path) -> std::sync::Arc<LspServer> {
    let args = command(root);
    let path = root.to_str().unwrap();
    let reply = take(unsafe {
        ffi::alula_lsp_start(id, c(path).as_ptr(), c(&json!(args).to_string()).as_ptr())
    });
    assert_eq!(reply["attached"], true, "{reply}");
    lsp_start_for_workspace(path, &args).unwrap()
}

fn stop(root: &Path) -> bool {
    take(unsafe { ffi::alula_lsp_shutdown_workspace(c(root.to_str().unwrap()).as_ptr()) })
        ["stopped"]
        == true
}

fn publish(server: &LspServer, uri: &str, version: i64, markers: Vec<Value>) {
    assert_eq!(
        server
            .request(
                "test/publishMarkers",
                json!({
                    "uri":uri, "version":version, "diagnostics":markers,
                }),
                3000
            )
            .unwrap(),
        true
    );
}

fn marker(message: &str, source: &str, related: &str, severity: u32, bom: bool) -> Value {
    let start = if bom { 8 } else { 5 };
    json!({
        "range": {"start":{"line":0,"character":start},"end":{"line":0,"character":start+3}},
        "message":message,"source":source,"severity":severity,"code":"MARKER",
        "tags":[1,2,999],
        "relatedInformation":[{"location":{
            "uri": related,
            "range":{"start":{"line":0,"character":5},"end":{"line":0,"character":8}}
        },"message":"related location"}],
    })
}

fn page(
    open_uri: &str,
    version: u64,
    limit: usize,
    cursor: Option<Value>,
    known: Option<Value>,
) -> Value {
    let request = json!({
        "ownerDocumentIds":[LEFT,RIGHT],
        "openUris":[open_uri],
        "openVersions":{open_uri:version},
        "limit":limit,
        "cursor":cursor,
        "knownSnapshot":known,
    });
    let response = take(unsafe {
        ffi::alula_lsp_unopened_diagnostics_page(LEFT, c(&request.to_string()).as_ptr())
    });
    assert_eq!(response["ok"], true, "{response}");
    response["page"].clone()
}

#[test]
fn workspace_markers_keep_two_owners_and_filter_late_publications() {
    let scratch = tempfile::tempdir().unwrap();
    let left = scratch.path().join("left");
    let right = scratch.path().join("right");
    std::fs::create_dir(&left).unwrap();
    std::fs::create_dir(&right).unwrap();
    let opened = left.join("open 😀.rs");
    let unopened = left.join("unopened.rs");
    std::fs::write(&opened, TEXT).unwrap();
    std::fs::write(&unopened, "😀 abc\r\n").unwrap();
    let open_uri = path_to_uri(opened.to_str().unwrap()).unwrap();
    let unopened_uri = path_to_uri(unopened.to_str().unwrap()).unwrap();

    let open = |id, text| {
        take(unsafe { ffi::alula_doc_open(id, c(text).as_ptr()) })["version"]
            .as_u64()
            .unwrap()
    };
    let mut version = open(LEFT, TEXT);
    open(RIGHT, "");
    assert_eq!(
        take(unsafe { ffi::alula_doc_set_uri(LEFT, c(&open_uri).as_ptr()) })["known"],
        true
    );
    let left_server = start(LEFT, &left);
    let right_server = start(RIGHT, &right);
    assert_eq!(
        take(unsafe { ffi::alula_lsp_did_open(LEFT, c("rust").as_ptr()) })["ok"],
        true
    );
    let left_subscription =
        unsafe { ffi::alula_lsp_diagnostics_subscribe(LEFT, Some(left_changed)) };
    let right_subscription =
        unsafe { ffi::alula_lsp_diagnostics_subscribe(RIGHT, Some(right_changed)) };
    assert!(!left_subscription.is_null() && !right_subscription.is_null());

    let group = |source, count| {
        (0..count)
            .map(|index| marker(&format!("row {index:03}"), source, &unopened_uri, 2, false))
            .collect()
    };
    publish(
        &left_server,
        &open_uri,
        version as i64,
        vec![marker("same message", "left", &unopened_uri, 1, true)],
    );
    publish(
        &right_server,
        &open_uri,
        version as i64,
        vec![marker("same message", "right", &unopened_uri, 1, true)],
    );
    publish(&left_server, &unopened_uri, 2, group("left", 137));
    publish(&right_server, &unopened_uri, 3, group("right", 163));

    assert_eq!(LEFT_SIGNALS.load(Ordering::Relaxed), 1);
    assert_eq!(RIGHT_SIGNALS.load(Ordering::Relaxed), 1);
    let initial = page(&open_uri, version, 128, None, None);
    assert_eq!(initial["openCounts"]["errors"], 2);
    let opened = initial["openItems"].as_array().unwrap();
    assert_eq!(opened.len(), 2);
    let left_owner = &opened[0]["diagnostic"]["owner"];
    let right_owner = &opened[1]["diagnostic"]["owner"];
    assert_ne!(left_owner, right_owner);
    assert_eq!(opened[0]["diagnostic"]["character"], 4);
    assert_eq!(opened[0]["diagnostic"]["documentVersion"], version);
    assert_eq!(opened[0]["diagnostic"]["code"], "MARKER");
    assert_eq!(opened[0]["diagnostic"]["tags"], json!([1, 2]));
    assert_eq!(
        opened[0]["diagnostic"]["relatedInformation"][0]["location"]["range"]["start"]["character"],
        3
    );
    assert_eq!(
        opened[0]["diagnostic"]["relatedInformation"][0]["message"],
        "related location"
    );
    assert_eq!(initial["counts"]["warnings"], 300);
    assert_eq!(initial["items"].as_array().unwrap().len(), 128);
    let second = page(
        &open_uri,
        version,
        128,
        Some(initial["nextCursor"].clone()),
        None,
    );
    let last = page(
        &open_uri,
        version,
        128,
        Some(second["nextCursor"].clone()),
        None,
    );
    assert_eq!(second["items"].as_array().unwrap().len(), 128);
    assert_eq!(last["items"].as_array().unwrap().len(), 44);
    assert_eq!(second["items"][8]["diagnostic"]["owner"], *left_owner);
    assert_eq!(second["items"][9]["diagnostic"]["owner"], *right_owner);
    assert_eq!(
        page(
            &open_uri,
            version,
            128,
            None,
            Some(initial["snapshot"].clone())
        )["status"],
        "unchanged"
    );

    unsafe {
        ffi::alula_lsp_diagnostics_resume(left_subscription);
        ffi::alula_lsp_diagnostics_resume(right_subscription);
    }
    publish(&left_server, &unopened_uri, 4, Vec::new());
    assert_eq!(LEFT_SIGNALS.load(Ordering::Relaxed), 2);
    assert_eq!(RIGHT_SIGNALS.load(Ordering::Relaxed), 1);
    publish(&left_server, &unopened_uri, 2, group("stale", 137));
    let remaining = page(&open_uri, version, 128, None, None);
    assert_eq!(remaining["counts"]["warnings"], 163);
    assert_eq!(remaining["items"][0]["diagnostic"]["source"], "right");
    assert_eq!(
        page(
            &open_uri,
            version,
            128,
            Some(initial["nextCursor"].clone()),
            None
        )["status"],
        "stale"
    );
    publish(&left_server, &unopened_uri, 5, group("replacement", 1));
    assert_eq!(
        page(&open_uri, version, 128, None, None)["counts"]["warnings"],
        164
    );

    let ops = c(r#"[{"type":"insert","offset_utf16":7,"text":"!"}]"#);
    let old_version = version;
    version = take(unsafe { ffi::alula_doc_apply(LEFT, version, ops.as_ptr()) })["version"]
        .as_u64()
        .unwrap();
    publish(&left_server, &open_uri, old_version as i64, Vec::new());
    publish(
        &left_server,
        &open_uri,
        version as i64,
        vec![marker("edited", "left", &unopened_uri, 1, true)],
    );
    let edited = page(&open_uri, version, 128, None, None);
    assert_eq!(edited["openCounts"]["errors"], 1);
    assert_eq!(edited["openItems"][0]["diagnostic"]["message"], "edited");
    let unchanged = edited["snapshot"].clone();
    publish(&left_server, &open_uri, old_version as i64, Vec::new());
    assert_eq!(
        page(&open_uri, version, 128, None, Some(unchanged))["status"],
        "unchanged"
    );

    assert_eq!(
        take(unsafe {
            ffi::alula_ws_rename_entry(
                c(unopened.to_str().unwrap()).as_ptr(),
                c("renamed.rs").as_ptr(),
            )
        })["ok"],
        true
    );
    let renamed_uri = path_to_uri(left.join("renamed.rs").to_str().unwrap()).unwrap();
    publish(&left_server, &unopened_uri, 9, group("late renamed", 1));
    publish(
        &right_server,
        &renamed_uri,
        1,
        vec![marker("renamed", "right", &renamed_uri, 2, false)],
    );
    let renamed = page(&open_uri, version, 128, None, None);
    assert_eq!(renamed["counts"]["warnings"], 1);
    assert_eq!(renamed["items"][0]["uri"], renamed_uri);
    assert_eq!(
        take(unsafe {
            ffi::alula_ws_rename_entry(
                c(left.join("renamed.rs").to_str().unwrap()).as_ptr(),
                c("renamed.rs").as_ptr(),
            )
        })["ok"],
        true
    );
    assert_eq!(
        page(
            &open_uri,
            version,
            128,
            None,
            Some(renamed["snapshot"].clone())
        )["status"],
        "unchanged"
    );

    unsafe {
        ffi::alula_lsp_diagnostics_unsubscribe(left_subscription);
        ffi::alula_lsp_diagnostics_unsubscribe(right_subscription);
    }
    assert!(stop(&left));
    let closed = page(&open_uri, version, 128, None, None);
    assert_eq!(closed["counts"]["warnings"], 1);
    assert_eq!(closed["openCounts"]["errors"], 0);
    let restarted = start(LEFT, &left);
    assert_eq!(
        page(&open_uri, version, 128, None, None)["counts"]["warnings"],
        1
    );
    publish(
        &restarted,
        &renamed_uri,
        1,
        vec![marker("new connection", "left", &renamed_uri, 1, false)],
    );
    let fresh = page(&open_uri, version, 128, None, None);
    assert_eq!(fresh["counts"]["errors"], 1);
    assert_eq!(fresh["items"][1]["diagnostic"]["message"], "new connection");
    assert_ne!(fresh["items"][1]["diagnostic"]["owner"], *left_owner);
    assert!(stop(&left));
    assert!(stop(&right));
    assert_eq!(take(ffi::alula_doc_close(LEFT))["removed"], true);
    assert_eq!(take(ffi::alula_doc_close(RIGHT))["removed"], true);
}
