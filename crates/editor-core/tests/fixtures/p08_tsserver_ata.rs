use super::*;
use std::{env, fs, path::PathBuf, process::Stdio};

const SCENARIO_VAR: &str = "ALULA_ATA_SCENARIO";
const TEST_NAME: &str = "ata::native_automatic_type_acquisition_uses_project_policy_and_user_cache";
const SOURCE: &str =
    "/* 😀 */ const { answer } = require('alula-example');\r\nanswer;\r\nTYPE_ACQ_EXTRA;\r\n";

static TYPINGS_CHANGED: AtomicBool = AtomicBool::new(false);

extern "C" fn typings_changed() {
    TYPINGS_CHANGED.store(true, Ordering::Release);
}

#[test]
#[ignore = "requires scripts/install_tsserver.py"]
fn native_automatic_type_acquisition_uses_project_policy_and_user_cache() {
    if let Ok(scenario) = env::var(SCENARIO_VAR) {
        exercise(&scenario);
        return;
    }

    // Set the real TypeScript cache inputs on an isolated test child. The host
    // user's cache and registry are never consulted by this fixture.
    for scenario in [
        "inferred",
        "filtered",
        "project-disabled",
        "global-disabled",
        "offline",
        "denied",
        "missing",
        "close",
    ] {
        let fixed = tempfile::tempdir().unwrap();
        let cache = fixed.path().join("cache");
        fs::create_dir(&cache).unwrap();
        let calls = fixed.path().join("npm.jsonl");
        let output = Command::new(env::current_exe().unwrap())
            .args(["--ignored", "--exact", TEST_NAME, "--nocapture"])
            .env(SCENARIO_VAR, scenario)
            .env("ALULA_ATA_FIXTURE", fixed.path())
            .env("ALULA_ATA_CALLS", calls)
            .env("LOCALAPPDATA", &cache)
            .env("XDG_CACHE_HOME", &cache)
            .output()
            .unwrap();
        assert!(
            output.status.success(),
            "{scenario}: {}\n{}",
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        );
        print!("{}", String::from_utf8_lossy(&output.stdout));
    }
}

fn exercise(scenario: &str) {
    let fixture = PathBuf::from(env::var_os("ALULA_ATA_FIXTURE").unwrap());
    let root = fixture.join("JS 工程😀");
    fs::create_dir(&root).unwrap();
    let source = root.join("index.js");
    fs::write(&source, SOURCE).unwrap();
    write_config(
        &root.join("package.json"),
        json!({"dependencies":{"alula-example":"1.0.0"}}),
    );
    let acquisition = match scenario {
        "filtered" => Some(json!({"include":["alula-extra"], "exclude":["alula-example"]})),
        "project-disabled" => Some(json!({"enable":false})),
        "global-disabled" => Some(json!({"enable":true})),
        _ => None,
    };
    if let Some(acquisition) = acquisition {
        write_config(
            &root.join("jsconfig.json"),
            json!({"typeAcquisition":acquisition}),
        );
    }

    let runtime = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app/native/tsserver");
    let node = runtime.join(if cfg!(windows) { "node.exe" } else { "node" });
    let shim = fixture.join("controlled npm");
    fs::create_dir(&shim).unwrap();
    fs::write(
        shim.join("install.cjs"),
        include_str!("typings-npm-fixture.cjs"),
    )
    .unwrap();
    let npm = shim.join(if cfg!(windows) { "npm.cmd" } else { "npm" });
    if scenario != "missing" {
        let script = if cfg!(windows) {
            format!("@\"{}\" \"%~dp0install.cjs\" %*\r\n", node.display())
        } else {
            format!(
                "#!/bin/sh\nexec \"{}\" \"$(dirname \"$0\")/install.cjs\" \"$@\"\n",
                node.display()
            )
        };
        fs::write(&npm, script).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&npm, fs::Permissions::from_mode(0o700)).unwrap();
        }
    }

    let doc = Document(430_001);
    let text = CString::new(SOURCE).unwrap();
    let version = reply(unsafe { ffi::alula_doc_open(doc.0, text.as_ptr()) })["version"]
        .as_u64()
        .unwrap();
    let owner = alula_tsserver_new_owner();
    let enabled = scenario != "global-disabled";
    let attach = || {
        let options = encoded(json!({
            "owner":owner, "root":root, "file":source, "language":"javascript", "runtime":runtime,
            "type_acquisition":{"enabled":enabled,"npmPath":npm},
        }));
        reply(unsafe { alula_tsserver_attach(doc.0, options.as_ptr()) })["status"].clone()
    };

    let status = attach();
    assert_eq!(status["typeAcquisitionEnabled"], enabled, "{status}");
    let subscription = unsafe {
        alula_tsserver_subscribe_with_typings(doc.0, Some(exited), Some(typings_changed))
    };
    assert!(!subscription.is_null());
    fs::write(fixture.join("allow-install"), "").unwrap();
    let info = |line| {
        let (generation, seq) =
            request(&doc, version, "quickinfo", json!({"line":line,"offset":2}));
        wait(|| {
            let result = reply(alula_tsserver_poll(doc.0, generation, version, seq));
            if result["result"]["status"] == "pending" {
                return None;
            }
            assert_eq!(result["result"]["status"], "completed", "{result}");
            Some(
                result["result"]["response"]["body"]["displayString"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned(),
            )
        })
    };

    let calls = || fs::read_to_string(fixture.join("npm.jsonl")).unwrap_or_default();
    let mut protocol_events = Vec::new();
    let mut event = |name: &str| {
        wait(|| {
            protocol_events.extend(
                reply(alula_tsserver_take_events(doc.0))["events"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .cloned(),
            );
            protocol_events
                .iter()
                .find(|item| item["event"] == name)
                .cloned()
        })
    };

    if matches!(scenario, "inferred" | "filtered") {
        let (line, acquired, rejected) = if scenario == "inferred" {
            (2, "alula-example", "alula-extra")
        } else {
            (3, "alula-extra", "alula-example")
        };
        wait(|| {
            info(line)
                .contains(&format!("acquired-{acquired}"))
                .then_some(())
        });
        wait(|| TYPINGS_CHANGED.load(Ordering::Acquire).then_some(()));
        let end = event("endInstallTypes");
        assert_eq!(end["body"]["success"], true, "{end}");
        assert!(calls().contains(&format!("@types/{acquired}@ts6.0")));
        assert!(!calls().contains(&format!("@types/{rejected}@")));
        if scenario == "inferred" {
            assert!(project_info(&doc, version)["configFileName"]
                .as_str()
                .unwrap()
                .starts_with("/dev/null/"));
            reply(alula_tsserver_detach(doc.0));
            let restarted = attach();
            assert_ne!(status["generation"], restarted["generation"]);
            wait(|| info(line).contains("acquired-alula-example").then_some(()));
            wait(|| {
                reply(alula_tsserver_take_events(doc.0))["events"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .any(|item| {
                        item["event"] == "setTypings"
                            && item["body"]["typings"]
                                .as_array()
                                .is_some_and(|rows| !rows.is_empty())
                    })
                    .then_some(())
            });
            assert_eq!(calls().matches("@types/alula-example@").count(), 1);
        } else {
            assert!(project_info(&doc, version)["configFileName"]
                .as_str()
                .unwrap()
                .ends_with("/jsconfig.json"));
            assert!(!info(2).contains("acquired-alula-example"));
        }
    } else if matches!(scenario, "offline" | "denied" | "missing") {
        assert!(!info(2).contains("acquired-alula-example"));
        // TypeScript publishes an empty typing set when npm cannot initialize.
        // The installer currently keeps the npm stderr in its private log.
        let settled = event("setTypings");
        assert_eq!(settled["body"]["typings"], json!([]), "{settled}");
        assert_eq!(
            settled["body"]["unresolvedImports"],
            json!(["alula-example"])
        );
        if scenario == "missing" {
            event("typingsInstallerPid");
            assert!(calls().is_empty());
        } else {
            let failure = if scenario == "offline" {
                "ENOTCACHED"
            } else {
                "EACCES"
            };
            assert!(calls().contains(failure), "{}", calls());
        }
        assert_eq!(reply(alula_tsserver_status(doc.0))["status"]["alive"], true);
        assert!(!info(2).contains("acquired-alula-example"));
    } else if scenario == "close" {
        info(2);
        let installer = event("typingsInstallerPid")["body"]["pid"]
            .as_u64()
            .unwrap();
        let npm_pid = wait(|| {
            let log = calls();
            serde_json::from_str::<Value>(log.lines().next()?).ok()?["pid"].as_u64()
        });
        let service_pid = status["pid"].as_u64().unwrap();
        reply(alula_tsserver_detach(doc.0));
        let check = r#"const fs=require('node:fs'); for(const pid of process.argv.slice(1)){
            try{process.kill(Number(pid),0);}catch(e){if(e.code==='ESRCH')continue;throw e;}
            if(process.platform==='linux'&&fs.existsSync('/proc/'+pid+'/stat')&&
               fs.readFileSync('/proc/'+pid+'/stat','utf8').split(') ')[1][0]==='Z')continue;
            process.exit(1);
        }"#;
        wait(|| {
            Command::new(&node)
                .args(["-e", check])
                .args([service_pid, installer, npm_pid].map(|pid| pid.to_string()))
                .stdout(Stdio::null())
                .status()
                .unwrap()
                .success()
                .then_some(())
        });
    } else {
        assert!(!info(2).contains("acquired-alula-example"));
        assert!(!calls().contains("@types/alula-example@"));
        if scenario == "global-disabled" {
            assert!(calls().is_empty());
        }
    }
    unsafe { alula_tsserver_unsubscribe(subscription) };
    reply(alula_tsserver_detach(doc.0));
    assert!(reply(alula_tsserver_status(doc.0))["status"].is_null());
    let cache = fixture.join("cache").canonicalize().unwrap();
    for line in calls().lines() {
        let call: Value = serde_json::from_str(line).unwrap();
        let location = Path::new(call["cwd"].as_str().unwrap())
            .canonicalize()
            .unwrap();
        assert!(location.starts_with(&cache), "{location:?}");
        assert_eq!(location.file_name().unwrap(), "6.0");
    }
    println!("Verified {scenario} with isolated cache and controlled npm");
}
