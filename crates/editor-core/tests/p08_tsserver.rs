#[path = "fixtures/p08_tsserver_navigation.rs"]
mod navigation;

#[path = "fixtures/p08_tsserver_completion.rs"]
mod completion;

#[path = "fixtures/p08_tsserver_organize_imports.rs"]
mod organize_imports;

#[path = "fixtures/p08_tsserver_rename.rs"]
mod rename;

#[path = "fixtures/p08_tsserver_code_actions.rs"]
mod code_actions;

#[path = "fixtures/p08_tsserver_jsx_jsdoc.rs"]
mod jsx_jsdoc;

#[path = "fixtures/p08_tsserver_decorations.rs"]
mod decorations;

#[path = "fixtures/p08_tsserver_ata.rs"]
mod ata;

use alula_core::ffi::{self, tsserver::*};
use serde_json::{json, Value};
use std::{
    ffi::{c_char, CStr, CString},
    path::Path,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

fn reply(raw: *mut c_char) -> Value {
    assert!(!raw.is_null());
    let parsed = unsafe { serde_json::from_slice(CStr::from_ptr(raw).to_bytes()) };
    unsafe { ffi::alula_string_free(raw) };
    let result: Value = parsed.unwrap();
    assert_eq!(result["ok"], true, "{result}");
    result
}

fn encoded(value: Value) -> CString {
    CString::new(value.to_string()).unwrap()
}

struct Document(u64);

impl Drop for Document {
    fn drop(&mut self) {
        reply(ffi::alula_doc_close(self.0));
    }
}

fn attach(doc: &Document, owner: u64, root: &Path, file: &Path, language: &str) -> Value {
    let runtime = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/native/tsserver");
    let input = encoded(json!({
        "owner":owner, "root":root, "file":file, "language":language, "runtime":runtime,
    }));
    reply(unsafe { alula_tsserver_attach(doc.0, input.as_ptr()) })["status"].clone()
}

fn request(doc: &Document, version: u64, command: &str, args: Value) -> (u64, u64) {
    let input = encoded(json!({"version":version,"command":command,"arguments":args}));
    let result = reply(unsafe { alula_tsserver_request(doc.0, input.as_ptr()) });
    (
        result["generation"].as_u64().unwrap(),
        result["seq"].as_u64().unwrap(),
    )
}

fn wait<T>(mut check: impl FnMut() -> Option<T>) -> T {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if let Some(value) = check() {
            return value;
        }
        assert!(Instant::now() < deadline, "tsserver operation timed out");
        thread::sleep(Duration::from_millis(20));
    }
}

fn quickinfo(doc: &Document, version: u64) -> Value {
    let (generation, seq) = request(doc, version, "quickinfo", json!({"line":2,"offset":1}));
    wait(|| {
        let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
        if result["result"]["status"] == "pending" {
            return None;
        }
        assert_eq!(result["result"]["status"], "completed", "{result}");
        let response = &result["result"]["response"];
        assert_eq!(response["request_seq"], seq, "{response}");
        assert_eq!(response["success"], true, "{response}");
        Some(response.clone())
    })
}

static EXITED: AtomicBool = AtomicBool::new(false);

extern "C" fn exited() {
    EXITED.store(true, Ordering::Release);
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn bundled_native_protocol_replays_unicode_documents_after_exit() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("工程🚀");
    std::fs::create_dir(&root).unwrap();
    let text = "\u{feff}/* 😀 */ const value = 1;\r\nvalue;\r\nexport {};\r\n";
    let owner = alula_tsserver_new_owner();
    let mut documents = Vec::new();
    for (index, (extension, language)) in [
        ("js", "javascript"),
        ("jsx", "javascriptreact"),
        ("ts", "typescript"),
        ("tsx", "typescriptreact"),
    ]
    .into_iter()
    .enumerate()
    {
        let doc = Document(426_000 + index as u64);
        let file = root.join(format!("脚本{index}😀.{extension}"));
        std::fs::write(&file, text).unwrap();
        let input = CString::new(text).unwrap();
        let opened = reply(unsafe { ffi::alula_doc_open(doc.0, input.as_ptr()) });
        let version = opened["version"].as_u64().unwrap();
        let status = attach(&doc, owner, &root, &file, language);
        assert_eq!(status["version"], "6.0.3", "{status}");
        assert_eq!(status["alive"], true, "{status}");
        let hover = quickinfo(&doc, version);
        assert!(
            hover["body"]["displayString"].to_string().contains('1'),
            "{hover}"
        );
        documents.push((doc, file, language, version, status));
    }
    let generation = documents[0].4["generation"].as_u64().unwrap();
    let pid = documents[0].4["pid"].as_u64().unwrap().to_string();
    assert!(documents
        .iter()
        .all(|entry| entry.4["generation"] == generation));

    let (doc, file, _, version, _) = &mut documents[2];
    let offset = text.split_once('1').unwrap().0.encode_utf16().count();
    let ops = encoded(json!([
        {"type":"delete","offset_utf16":offset,"len_utf16":1},
        {"type":"insert","offset_utf16":offset,"text":"\"changed😀\""},
    ]));
    *version = reply(unsafe { ffi::alula_doc_apply(doc.0, *version, ops.as_ptr()) })["version"]
        .as_u64()
        .unwrap();
    let hover = quickinfo(doc, *version);
    assert!(
        hover["body"]["displayString"]
            .to_string()
            .contains("changed😀"),
        "{hover}"
    );

    let (_, seq) = request(doc, *version, "geterr", json!({"files":[file],"delay":500}));
    assert_eq!(
        reply(alula_tsserver_cancel(doc.0, generation, *version, seq))["cancelled"],
        true,
    );
    let result = reply(alula_tsserver_poll(doc.0, generation, *version, seq));
    assert!(
        matches!(
            result["result"]["status"].as_str(),
            Some("cancelled" | "stale")
        ),
        "{result}"
    );
    let completion = wait(|| {
        let events = reply(alula_tsserver_take_events(doc.0));
        events["events"]
            .as_array()
            .unwrap()
            .iter()
            .find(|event| {
                event["event"] == "requestCompleted" && event["body"]["request_seq"] == seq
            })
            .cloned()
    });
    let trace = reply(alula_tsserver_trace(doc.0));
    assert!(trace["trace"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| { entry["type"] == "cancel" && entry["seq"] == seq }));

    let subscription = unsafe { alula_tsserver_subscribe(doc.0, Some(exited)) };
    assert!(!subscription.is_null());
    let killed = if cfg!(windows) {
        Command::new("taskkill").args(["/PID", &pid, "/F"]).output()
    } else {
        Command::new("kill").args(["-KILL", &pid]).output()
    }
    .unwrap();
    assert!(killed.status.success(), "{killed:?}");
    wait(|| EXITED.load(Ordering::Acquire).then_some(()));
    unsafe { alula_tsserver_unsubscribe(subscription) };
    assert_eq!(
        reply(alula_tsserver_status(doc.0))["status"]["alive"],
        false
    );

    for (doc, file, language, _, status) in &mut documents {
        *status = attach(doc, owner, &root, file, language);
        assert_ne!(status["generation"], generation);
        assert_eq!(status["alive"], true);
    }
    let (doc, _, _, version, next) = &documents[2];
    let hover = quickinfo(doc, *version);
    assert!(
        hover["body"]["displayString"]
            .to_string()
            .contains("changed😀"),
        "{hover}"
    );
    println!("TypeScript 6.0.3 pid {pid} -> {}; generations {generation} -> {}; cancellation seq {seq}; event {completion}", next["pid"], next["generation"]);
    let (closed, ..) = documents.pop().unwrap();
    drop(closed);
    let trace = reply(alula_tsserver_trace(documents[0].0 .0));
    assert!(trace["trace"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| entry["command"] == "close"));
}

fn project_reply(doc: &Document, version: u64, command: &str, arguments: Value) -> Value {
    let (generation, seq) = request(doc, version, command, arguments);
    wait(|| {
        let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
        if result["result"]["status"] == "pending" {
            return None;
        }
        assert_eq!(result["result"]["status"], "completed", "{result}");
        let response = &result["result"]["response"];
        assert_eq!(response["request_seq"], seq, "{response}");
        assert_eq!(response["success"], true, "{response}");
        Some(response["body"].clone())
    })
}

fn project_info(doc: &Document, version: u64) -> Value {
    project_reply(
        doc,
        version,
        "projectInfo",
        json!({"needDefaultConfiguredProjectInfo":true,"needFileNameList":true}),
    )
}

fn project_path(path: &Path) -> String {
    path.to_str().unwrap().replace('\\', "/")
}

fn project_doc(
    id: u64,
    owner: u64,
    root: &Path,
    file: &Path,
    language: &str,
    text: &str,
) -> (Document, u64, Value) {
    std::fs::write(file, text).unwrap();
    let doc = Document(id);
    let contents = CString::new(text).unwrap();
    let version = reply(unsafe { ffi::alula_doc_open(id, contents.as_ptr()) })["version"]
        .as_u64()
        .unwrap();
    let status = attach(&doc, owner, root, file, language);
    (doc, version, status)
}

fn write_config(path: &Path, content: Value) {
    std::fs::write(path, serde_json::to_vec_pretty(&content).unwrap()).unwrap();
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_projects_use_nested_configs_and_isolate_reload_between_roots() {
    let fixture = tempfile::tempdir().unwrap();
    let left = fixture.path().join("左边😀");
    let right = fixture.path().join("右边");
    let app = left.join("packages/app");
    let library = left.join("packages/library");
    let right_source = right.join("src");
    for dir in [&app, &library, &right_source] {
        std::fs::create_dir_all(dir).unwrap();
    }
    write_config(
        &fixture.path().join("tsconfig.json"),
        json!({"compilerOptions":{"checkJs":true},"include":["**/*.js"]}),
    );
    write_config(
        &left.join("base.json"),
        json!({"compilerOptions":{
            "strict":true,"baseUrl":".","ignoreDeprecations":"6.0",
            "paths":{"@library":["./packages/library/index.ts"]},
        }}),
    );
    write_config(
        &left.join("tsconfig.json"),
        json!({"files":[],"references":[{"path":"./packages/app"},{"path":"./packages/library"}]}),
    );
    let library_file = library.join("index.ts");
    std::fs::write(&library_file, "export const answer = 42;\n").unwrap();
    write_config(
        &library.join("tsconfig.json"),
        json!({"compilerOptions":{"composite":true},"include":["index.ts"]}),
    );
    let app_config = app.join("tsconfig.json");
    let app_options = json!({
        "extends":"../../base.json","compilerOptions":{"composite":true},
        "include":["*.ts"],"exclude":["excluded.ts"],"references":[{"path":"../library"}],
    });
    write_config(&app_config, app_options.clone());
    let right_config = right.join("jsconfig.json");
    write_config(
        &right_config,
        json!({"compilerOptions":{"checkJs":true},"include":["src/**/*.js"]}),
    );

    let owner = alula_tsserver_new_owner();
    let source = "/* 😀 */ import { answer } from \"@library\";\r\nanswer;\r\n";
    let (app_doc, version, app_status) = project_doc(
        427_001,
        owner,
        &left,
        &app.join("入口.ts"),
        "typescript",
        source,
    );
    let (excluded, excluded_version, _) = project_doc(
        427_002,
        owner,
        &left,
        &app.join("excluded.ts"),
        "typescript",
        "export {};\n",
    );
    let (managed_js, managed_version, right_status) = project_doc(
        427_003,
        owner,
        &right,
        &right_source.join("managed.js"),
        "javascript",
        "export {};\n",
    );
    let (loose_js, loose_version, _) = project_doc(
        427_004,
        owner,
        &right,
        &right.join("松散.js"),
        "javascript",
        "const loose = 1;\nloose.missing;\n",
    );
    assert_ne!(app_status["pid"], right_status["pid"]);
    let app_info = project_info(&app_doc, version);
    assert_eq!(app_info["configFileName"], project_path(&app_config));
    assert_eq!(
        project_info(&managed_js, managed_version)["configFileName"],
        project_path(&right_config)
    );
    for info in [
        project_info(&excluded, excluded_version),
        project_info(&loose_js, loose_version),
    ] {
        assert!(
            info["configFileName"]
                .as_str()
                .unwrap()
                .starts_with("/dev/null/"),
            "{info}"
        );
    }
    let mapped = project_reply(
        &app_doc,
        version,
        "definition",
        json!({"line":2,"offset":1}),
    );
    assert_eq!(mapped[0]["file"], project_path(&library_file), "{mapped}");

    let set_check_js = |enabled| {
        let options = encoded(json!({"checkJs":enabled,"strict":true}));
        reply(unsafe { alula_tsserver_configure_inferred(loose_js.0, options.as_ptr()) });
        project_reply(
            &loose_js,
            loose_version,
            "semanticDiagnosticsSync",
            json!({}),
        )
    };
    let enabled = set_check_js(true);
    assert!(
        enabled
            .as_array()
            .unwrap()
            .iter()
            .any(|item| item["code"] == 2339),
        "{enabled}"
    );
    assert!(set_check_js(false).as_array().unwrap().is_empty());

    let input = encoded(json!([{
        "type":"insert", "offset_utf16":source.encode_utf16().count(),
        "text":"const retained = \"未保存😀\";\r\nretained;\r\n",
    }]));
    let version = reply(unsafe { ffi::alula_doc_apply(app_doc.0, version, input.as_ptr()) })
        ["version"]
        .as_u64()
        .unwrap();
    let retained = || {
        let hover = project_reply(&app_doc, version, "quickinfo", json!({"line":4,"offset":1}));
        assert!(
            hover["displayString"]
                .as_str()
                .unwrap()
                .contains("未保存😀"),
            "{hover}"
        );
    };

    write_config(
        &app_config,
        json!({"compilerOptions":{"madeUpOption":true},"include":["*.ts"],"exclude":["excluded.ts"]}),
    );
    project_reply(&app_doc, version, "reloadProjects", json!({}));
    let streamed = reply(alula_tsserver_take_events(app_doc.0));
    assert!(streamed["events"]
        .as_array()
        .unwrap()
        .iter()
        .any(|event| event["event"] == "configFileDiag"));
    let events = reply(alula_tsserver_config_events(app_doc.0));
    let diagnostic = events["events"]
        .as_array()
        .unwrap()
        .iter()
        .rev()
        .find(|event| event["configFile"] == project_path(&app_config))
        .unwrap()["diagnostics"]
        .as_array()
        .unwrap()
        .iter()
        .find(|problem| problem["code"] == 5023)
        .unwrap();
    assert_eq!(diagnostic["fileName"], project_path(&app_config));
    assert!(diagnostic["start"]["line"].as_u64().unwrap() > 0);
    assert!(diagnostic["start"]["offset"].as_u64().unwrap() > 0);
    retained();

    std::fs::remove_file(&app_config).unwrap();
    project_reply(&app_doc, version, "reloadProjects", json!({}));
    let inferred = project_info(&app_doc, version);
    assert!(
        inferred["configFileName"]
            .as_str()
            .unwrap()
            .starts_with("/dev/null/"),
        "{inferred}"
    );
    retained();

    write_config(&app_config, app_options);
    project_reply(&app_doc, version, "reloadProjects", json!({}));
    // The native file watcher can publish the recreated config after reload
    // returns. Check the resulting membership without issuing another reload.
    let expected = project_path(&app_config);
    wait(|| {
        let info = project_info(&app_doc, version);
        (info["configFileName"] == expected).then_some(())
    });
    retained();
    assert_eq!(
        project_info(&managed_js, managed_version)["configFileName"],
        project_path(&right_config)
    );
    let remote = reply(alula_tsserver_trace(managed_js.0));
    assert!(remote["trace"]
        .as_array()
        .unwrap()
        .iter()
        .all(|item| item["command"] != "reloadProjects"));
    assert_eq!(
        reply(alula_tsserver_status(managed_js.0))["status"]["generation"],
        right_status["generation"]
    );
    println!("nested configuration, path mapping to {library_file:?}, inferred JS, reload, and TS5023 at {}", diagnostic["start"]);
}

#[test]
#[ignore = "requires scripts/install_tsserver.py and scripts/install_tsserver_test_sdk.py"]
fn native_workspace_sdk_switch_checks_the_reported_version_and_reaps_failed_startup() {
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path().join("SDK😀");
    std::fs::create_dir(&root).unwrap();
    write_config(
        &root.join("tsconfig.json"),
        json!({"compilerOptions":{"module":"Preserve"},"files":["main.ts"]}),
    );
    let owner = alula_tsserver_new_owner();
    let file = root.join("main.ts");
    let (doc, version, bundled) = project_doc(
        428_001,
        owner,
        &root,
        &file,
        "typescript",
        "export const value = 1;\n",
    );
    let sdk = std::path::absolute(
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/native/tsserver-test-sdk/lib"),
    )
    .unwrap();
    let runtime = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/native/tsserver");
    let attach_options = |directory: &Path| {
        encoded(json!({
            "owner":owner,"root":root,"file":file,"language":"typescript","runtime":runtime,
            "sdk_directory":directory,
        }))
    };
    let published = |metadata: &Value| {
        assert_eq!(
            project_reply(&doc, version, "status", json!({}))["version"],
            metadata["version"],
        );
        // Wait for the open request to build the project before reading diagnostics.
        project_info(&doc, version);
        let events = reply(alula_tsserver_config_events(doc.0));
        events["events"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|event| event["diagnostics"].as_array())
            .flatten()
            .any(|diagnostic| diagnostic["code"] == 6046)
    };
    assert_eq!(bundled["version"], "6.0.3");
    assert!(!published(&bundled));
    let old_options = attach_options(&sdk);
    // An active root cannot be silently rebound by a second attach.
    let error = unsafe { alula_tsserver_attach(doc.0, old_options.as_ptr()) };
    let text = unsafe { CStr::from_ptr(error) }
        .to_string_lossy()
        .into_owned();
    unsafe { ffi::alula_string_free(error) };
    assert!(
        text.contains("close the current TypeScript SDK session"),
        "{text}"
    );
    reply(alula_tsserver_detach(doc.0));
    let historical =
        reply(unsafe { alula_tsserver_attach(doc.0, old_options.as_ptr()) })["status"].clone();
    assert_eq!(historical["version"], "5.3.3", "{historical}");
    assert_eq!(
        historical["serverPath"],
        sdk.join("tsserver.js").to_str().unwrap()
    );
    assert_ne!(historical["pid"], bundled["pid"]);
    assert!(published(&historical));
    reply(alula_tsserver_detach(doc.0));

    let broken_dir = root.join("broken/lib");
    std::fs::create_dir_all(&broken_dir).unwrap();
    write_config(
        &root.join("broken/package.json"),
        json!({"version":"5.3.3"}),
    );
    std::fs::write(broken_dir.join("tsserver.js"), "process.exit(17);").unwrap();
    let broken_options = attach_options(&broken_dir);
    let error = unsafe { alula_tsserver_attach(doc.0, broken_options.as_ptr()) };
    let text = unsafe { CStr::from_ptr(error) }
        .to_string_lossy()
        .into_owned();
    unsafe { ffi::alula_string_free(error) };
    assert!(text.contains("before reporting its SDK version"), "{text}");
    let active = editor_process::ProcessSupervisor::global()
        .snapshot()
        .unwrap();
    assert!(active
        .iter()
        .all(|row| row.workspace.as_deref() != root.to_str()));
    let restored = attach(&doc, owner, &root, &file, "typescript");
    assert_eq!(restored["version"], "6.0.3");
    assert!(!published(&restored));
    println!("Native status and process paths for 6.0.3 and 5.3.3 matched; TS6046 occurred only with 5.3.3; failed SDK left no process");
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_diagnostics_publish_scoped_live_markers_and_reject_stale_work() {
    let fixture = tempfile::tempdir().unwrap();
    let root = fixture.path().join("诊断😀");
    std::fs::create_dir(&root).unwrap();
    let config = root.join("tsconfig.json");
    write_config(
        &config,
        json!({"compilerOptions":{"noEmit":true,"allowJs":true,"checkJs":true,"madeUpOption":true}}),
    );
    let secondary = root.join("cross.ts");
    std::fs::write(
        &secondary,
        "/* 😀 */ const hidden = 0;\nexport const broken: number = \"bad\";\n",
    )
    .unwrap();
    let owner = alula_tsserver_new_owner();
    let script = "const value = 1;\nvalue.missing;\n";
    let (js, version, _) = project_doc(
        429_001,
        owner,
        &root,
        &root.join("editor.js"),
        "javascript",
        script,
    );
    let (ts, ts_version, _) = project_doc(
        429_002,
        owner,
        &root,
        &root.join("entry.ts"),
        "typescript",
        "import { broken } from './cross';\nexport const current = broken;\n",
    );
    let (syntax, _, _) = project_doc(
        429_003,
        owner,
        &root,
        &root.join("syntax.ts"),
        "typescript",
        "\u{feff}/* 😀 */ const broken = ;\r\n",
    );
    let js_path = root.join("editor.js").to_string_lossy().into_owned();
    let js_uri = editor_lsp::path_to_uri(&if cfg!(windows) {
        js_path.replace('\\', "/").to_lowercase()
    } else {
        js_path
    })
    .unwrap();
    let collect = |ticket: &Value, project, enabled, suggestions| {
        let policy = json!({"enabled":enabled,"suggestions":suggestions});
        let request = encoded(json!({
            "generation":ticket["generation"],"epoch":ticket["epoch"],
            "project":project,"styleWarnings":true,
            "openDocuments":{(js.0.to_string()):policy,(ts.0.to_string()):policy,(syntax.0.to_string()):policy},
            "languages":{
                "javascript":policy,"javascriptreact":policy,
                "typescript":policy,"typescriptreact":policy,
            },
        }));
        reply(unsafe { alula_tsserver_collect_diagnostics(js.0, request.as_ptr()) })["published"]
            .clone()
    };
    let markers = |js_version| {
        let options = encoded(json!({
            "openUris":[js_uri],"openVersions":{(js_uri.clone()):js_version},
            "ownerDocumentIds":[js.0],"limit":128,
        }));
        let page =
            reply(unsafe { ffi::alula_lsp_unopened_diagnostics_page(js.0, options.as_ptr()) });
        ["openItems", "items"]
            .into_iter()
            .flat_map(|key| page["page"][key].as_array().into_iter().flatten().cloned())
            .collect::<Vec<_>>()
    };
    let has = |items: &[Value], code| items.iter().any(|item| item["diagnostic"]["code"] == code);
    let ticket = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    assert_eq!(collect(&ticket, false, true, true), true);
    let current = markers(version);
    assert!(has(&current, 2339), "{current:?}");
    assert!(has(&current, 1109), "{current:?}");
    assert!(has(&current, 5023), "{current:?}");
    assert!(!has(&current, 2322), "{current:?}");

    let ticket = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    assert_eq!(collect(&ticket, true, true, true), true);
    let project = markers(version);
    let cross = project
        .iter()
        .find(|item| item["diagnostic"]["code"] == 2322)
        .unwrap();
    assert!(cross["uri"].as_str().unwrap().ends_with("/cross.ts"));
    assert_eq!(cross["diagnostic"]["source"], "ts");
    assert_eq!(cross["diagnostic"]["line"], 1);
    assert_eq!(cross["diagnostic"]["character"], 13);
    assert!(has(&project, 6133), "{project:?}");

    let ticket = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    assert_eq!(collect(&ticket, true, true, false), true);
    let without_suggestions = markers(version);
    assert!(!has(&without_suggestions, 6133), "{without_suggestions:?}");
    assert!(has(&without_suggestions, 2322), "{without_suggestions:?}");

    let stale = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    let offset = script
        .split_once("missing")
        .unwrap()
        .0
        .encode_utf16()
        .count();
    let edit = encoded(json!([
        {"type":"delete","offset_utf16":offset,"len_utf16":7},
        {"type":"insert","offset_utf16":offset,"text":"toFixed"},
    ]));
    let new_version = reply(unsafe { ffi::alula_doc_apply(js.0, version, edit.as_ptr()) })
        ["version"]
        .as_u64()
        .unwrap();
    assert_eq!(collect(&stale, true, true, true), false);
    let detached = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    reply(alula_tsserver_detach(syntax.0));
    assert_eq!(collect(&detached, true, true, true), false);
    std::fs::remove_file(root.join("syntax.ts")).unwrap();

    write_config(
        &config,
        json!({"compilerOptions":{"noEmit":true,"allowJs":true,"checkJs":true}}),
    );
    std::fs::write(&secondary, "export const broken: number = 42;\n").unwrap();
    let before_reload = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    reply(alula_tsserver_reload(js.0));
    assert_eq!(collect(&before_reload, true, true, true), false);
    let ticket = reply(alula_tsserver_diagnostic_ticket(js.0, 0));
    assert_eq!(collect(&ticket, true, true, true), true);
    let fixed = markers(new_version);
    for obsolete in [2339, 5023, 2322, 6133, 1109] {
        assert!(!has(&fixed, obsolete), "{fixed:?}");
    }

    let disabled = reply(alula_tsserver_diagnostic_ticket(js.0, 1));
    assert_eq!(collect(&disabled, true, false, false), true);
    assert!(markers(new_version).is_empty());
    let navigation = project_reply(&ts, ts_version, "definition", json!({"line":2,"offset":24}));
    assert!(
        navigation
            .as_array()
            .is_some_and(|targets| !targets.is_empty()),
        "{navigation}"
    );
    println!("Published TS2339/TS5023 and project TS2322/TS6133; discarded stale ticket and retained navigation");
}
