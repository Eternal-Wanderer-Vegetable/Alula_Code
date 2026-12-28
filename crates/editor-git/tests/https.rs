use editor_git::{execute_with_policy, Askpass, Diagnostic, Failure, Invocation};
use std::{
    env, fs,
    path::Path,
    process::Command,
    sync::atomic::AtomicBool,
    thread,
    time::{Duration, Instant},
};

const URL: &str = "https://git.example.test:9443/a.git";

fn arguments(url: &str, reference: &str) -> Vec<String> {
    ["ls-remote", "--heads", "--", url, reference]
        .map(str::to_owned)
        .to_vec()
}

#[test]
fn only_exact_https_branch_queries_are_dispatched() {
    let tmp = tempfile::tempdir().unwrap();
    let check = |args| {
        let query = Invocation {
            executable: tmp.path().join("never-started.exe"),
            root: tmp.path().to_owned(),
            args,
            timeout_ms: 1000,
        };
        assert_eq!(
            editor_git::execute(query, &AtomicBool::new(false)).err(),
            Some(Failure::Invalid)
        );
    };
    for url in [
        "http://example.test/repo",
        "file:///tmp/repo",
        "ssh://user:password@example.test/repo",
        "ext::cmd",
        "https://name@example.test/r",
        "https://x:y@example.test/r",
        "https://x:y@127.0.0.1:9443/r",
        "https://example.test:0/r",
        "https://example.test:65536/r",
        "https://example.test/r?key=bad",
        "https://example.test/r#bad",
        "https://example.test/%0a",
        "https://x.test\\@example.test/repo",
        "https://example.test/a/../b",
        "https://x..test/repo",
        "https://example.test/\0",
        "https://example.test/\r\n",
    ] {
        check(arguments(url, "refs/heads/main"));
    }
    for name in [
        "main",
        "refs/tags/main",
        "refs/heads/",
        "refs/heads/-c",
        "refs/heads/*",
        "refs/heads/topic?",
        "refs/heads/[a]",
        "refs/heads/a..b",
        "refs/heads/a.lock",
        "refs/heads/a.",
        "refs/heads/a^",
        "refs/heads/branch\r\n",
        "refs/heads/a:refs/heads/b",
    ] {
        check(arguments(URL, name));
    }
    let clean = arguments(URL, "refs/heads/main");
    for index in 0..clean.len() {
        let mut args = clean.clone();
        args.remove(index);
        check(args);
    }
    for extra in [
        "-c",
        "--upload-pack=x",
        "--no-optional-locks",
        "refs/heads/another",
    ] {
        let mut args = clean.clone();
        args.insert(0, extra.into());
        check(args);
        let mut args = clean.clone();
        args.push(extra.into());
        check(args);
    }
}

// A local replacement for git. No real configuration, credentials or
// external connections. The only IPC is to the project's own helper.
const PROBE: &str = r#"
use std::{env, collections::HashMap, process::{Command, exit}};
fn ask(line: &str) -> bool {
    Command::new(env::var_os("GIT_ASKPASS").unwrap()).arg(line).output().unwrap().status.success()
}
fn main() {
    let args = env::args().skip(1).collect::<Vec<_>>();
    if args[1] == "--get-url" {
        assert_eq!(args[..3], ["ls-remote","--get-url","--"]);
        assert_eq!(args.len(),4);
        assert_eq!(env::var("GIT_TERMINAL_PROMPT").unwrap(),"0");
        assert_ne!(env::var("GIT_ALLOW_PROTOCOL").unwrap_or_default(),"https");
        if args[3].ends_with("/rewrite.git") {
            println!("https://other.example.test/changed");
        } else {
            println!("{}",args[3]);
        }
        return;
    }
    assert_eq!(args[..3], ["ls-remote","--heads","--"]);
    assert_eq!(args.len(),5);
    assert_eq!(env::var("GIT_ALLOW_PROTOCOL").unwrap(),"https");
    assert_eq!(env::var("GIT_TERMINAL_PROMPT").unwrap(),"0");
    for name in ["GIT_TRACE_CURL","GIT_SSL_NO_VERIFY","GIT_CONFIG_PARAMETERS","SSLKEYLOGFILE"] {
        assert!(env::var_os(name).is_none());
    }
    let n = env::var("GIT_CONFIG_COUNT").unwrap().parse::<usize>().unwrap();
    let options = (0..n).map(|i|(
        env::var(format!("GIT_CONFIG_KEY_{i}")).unwrap(),
        env::var(format!("GIT_CONFIG_VALUE_{i}")).unwrap()
    )).collect::<HashMap<_,_>>();
    let url = &args[3];
    assert_eq!(options["http.sslVerify"],"true");
    assert_eq!(options["http.followRedirects"],"false");
    assert_eq!(options[&format!("http.{url}.sslVerify")],"true");
    assert_eq!(options[&format!("http.{url}.followRedirects")],"false");
    assert_eq!(&options[&format!("url.{url}.insteadOf")],url);
    assert!(!options.contains_key("credential.helper"));
    let reference = &args[4];
    let mode = reference.strip_prefix("refs/heads/").unwrap();
    if mode == "retry" || mode == "wrong" {
        let user = "Username for 'https://git.example.test:9443': ";
        if mode == "wrong" {
            assert!(!ask("Password for 'https://git.example.test:8443': "));
        } else {
            assert!(ask(user));
            assert!(ask("Password for 'https://ignored@git.example.test:9443': "));
            assert!(!ask(user));
        }
        exit(128);
    }
    assert_eq!(env::var("GCM_INTERACTIVE").unwrap(),"never");
    assert_eq!(env::var("SSH_ASKPASS_REQUIRE").unwrap(),"never");
    assert_eq!(options["credential.interactive"],"false");
    assert_eq!(options["core.askPass"],"");
    for key in ["GIT_ASKPASS","SSH_ASKPASS"] {
        assert!(env::var(key).unwrap_or_default().is_empty());
    }
    match mode {
        "ok" => println!("{}\t{reference}", "a".repeat(40)),
        "empty" => (),
        "malformed" => println!("{}\trefs/heads/unrequested", "a".repeat(40)),
        "duplicate" => for _ in 0..2 { println!("{}\t{reference}", "a".repeat(40)); },
        "zero" => println!("{}\t{reference}", "0".repeat(40)),
        other => {
            println!("untrusted output {url}");
            let reason = match other {
                "none" => "could not get a username from credential helpers",
                "windows" => "unable to get password from user",
                "old" => "could not read Password: terminal prompts disabled",
                "auth" => "Authentication failed",
                "cert" => "SSL certificate OpenSSL verify result: self-signed certificate (18)",
                _ => "detected dubious ownership in repository at invalid",
            };
            eprintln!("fatal: {reason} {url}");
            exit(128);
        }
    }
}
"#;

#[test]
fn noninteractive_and_interactive_https_requests() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();
    let probe = root.join(format!("probe{}", env::consts::EXE_SUFFIX));
    fs::write(root.join("probe.rs"), PROBE).unwrap();
    assert!(Command::new("rustc")
        .args(["--edition=2021", "probe.rs", "-o"])
        .arg(&probe)
        .current_dir(root)
        .status()
        .unwrap()
        .success());
    let session = Askpass::default();
    let rewrite = Invocation {
        executable: probe.clone(),
        root: root.to_owned(),
        args: arguments("https://git.example.test:9443/rewrite.git", "refs/heads/ok"),
        timeout_ms: 8000,
    };
    assert_eq!(
        execute_with_policy(rewrite, None, &AtomicBool::new(false), None, None, true).err(),
        Some(Failure::Unavailable)
    );
    let run = |mode: &str, askpass: &Askpass, silent: bool| {
        let helper = if silent {
            Path::new("must-not-be-opened")
        } else {
            Path::new(env!("CARGO_BIN_EXE_alula-askpass"))
        };
        execute_with_policy(
            Invocation {
                executable: probe.clone(),
                root: root.to_owned(),
                args: arguments(URL, &format!("refs/heads/{mode}")),
                timeout_ms: 8000,
            },
            None,
            &AtomicBool::new(false),
            None,
            Some((askpass, helper)),
            silent,
        )
    };
    let ok = run("ok", &session, true).unwrap();
    assert_eq!(ok.exit_code, 0);
    assert_eq!(
        ok.stdout,
        format!("{}\trefs/heads/ok\n", "a".repeat(40)).as_bytes()
    );
    assert!(run("empty", &session, true).unwrap().stdout.is_empty());
    for mode in ["malformed", "duplicate", "zero"] {
        assert_eq!(run(mode, &session, true).err(), Some(Failure::Unavailable));
    }
    for (mode, expected) in [
        ("auth", Diagnostic::Authentication),
        ("none", Diagnostic::InteractionRequired),
        ("windows", Diagnostic::InteractionRequired),
        ("old", Diagnostic::InteractionRequired),
        ("cert", Diagnostic::Certificate),
        ("unsafe", Diagnostic::Other),
    ] {
        let result = run(mode, &session, true).unwrap();
        assert_eq!(result.exit_code, 128);
        assert_eq!(result.diagnostic, Some(expected));
        assert!(result.stderr.is_empty() && result.stdout.is_empty());
    }
    assert!(!session.used());
    for mode in ["wrong", "retry"] {
        let session = Askpass::default();
        thread::scope(|s| {
            let job = s.spawn(|| run(mode, &session, false));
            let mut prompts = Vec::new();
            let deadline = Instant::now() + Duration::from_secs(10);
            while !job.is_finished() {
                if let Some(prompt) = session.take_prompt() {
                    assert_eq!(prompt.host, "git.example.test:9443");
                    assert!(prompt.https);
                    prompts.push(prompt.kind);
                    assert!(session.finish(prompt.id, Some("synthetic 🪶".to_owned())));
                }
                assert!(Instant::now() < deadline);
                thread::sleep(Duration::from_millis(10));
            }
            let result = job.join().unwrap().unwrap();
            assert_eq!(result.exit_code, 128);
            assert_eq!(result.diagnostic, Some(Diagnostic::Authentication));
            if mode == "wrong" {
                assert!(prompts.is_empty());
            } else {
                assert_eq!(prompts, ["username", "password"]);
            }
        });
    }
}
