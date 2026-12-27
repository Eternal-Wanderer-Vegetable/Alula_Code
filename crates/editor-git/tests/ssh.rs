use editor_git::{execute_with_policy, Askpass, Diagnostic, Failure, Invocation};
use std::{
    env, fs,
    path::Path,
    process::Command,
    sync::atomic::AtomicBool,
    thread,
    time::{Duration, Instant},
};

const TARGET: &str = "ssh://git@127.0.0.1:2233/repo.git";
const FINGERPRINT: &str = "SHA256:Abcdefghijklmnopqrstuvwxyz0123456789+/ABCDE";

fn invocation(root: &Path, executable: &Path, url: &str, mode: &str) -> Invocation {
    Invocation {
        executable: executable.to_owned(),
        root: root.to_owned(),
        timeout_ms: 10000,
        args: vec![
            "ls-remote".into(),
            "--heads".into(),
            "--".into(),
            url.into(),
            format!("refs/heads/{mode}"),
        ],
    }
}

#[test]
fn ambiguous_ssh_targets_are_refused_before_starting_a_process() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();
    let missing = root.join("unused.exe");
    for url in [
        "git@host.example:repo.git",
        "git+ssh://git@host.example/repo",
        "ssh://@host.example/repo",
        "ssh://-oProxyCommand@host.example/repo",
        "ssh://name:pass@host.example/repo",
        "ssh://a@b@host.example/repo",
        "ssh://user%40site@host.example/repo",
        "ssh://-host.example/repo",
        "ssh://host.example:0/repo",
        "ssh://host.example:65536/repo",
        "ssh://host.example/repo?cmd=x",
        "ssh://host.example/repo#x",
        "ssh://host.example/../r",
        "ssh://host.example/path with space",
        "ssh://host.example\r\n/repo",
    ] {
        let result = editor_git::execute(
            invocation(root, &missing, url, "main"),
            &AtomicBool::new(false),
        );
        assert_eq!(result.err(), Some(Failure::Invalid));
    }
}

// Local transport double. Invoke only our built helper. No SSH daemon,
// user agent, real keys, known_hosts, credentials or network are needed.
const PROBE: &str = r#"
use std::{env,process::{Command,exit,Output}};
fn ask(text:&str, confirm:bool)->Output {
    let mut helper=Command::new(env::var_os("SSH_ASKPASS").unwrap());
    if confirm { helper.env("SSH_ASKPASS_PROMPT","confirm"); }
    helper.arg(text).output().unwrap()
}
fn main(){
    let args=env::args().skip(1).collect::<Vec<_>>();
    let mode=args.get(4).map(|s|s.strip_prefix("refs/heads/").unwrap());
    assert_eq!(args[0],"ls-remote");
    assert_eq!(args[2],"--");
    assert_eq!(env::var("GIT_TERMINAL_PROMPT").unwrap(),"0");
    assert_eq!(env::var("GIT_CONFIG_COUNT").unwrap(),"1");
    assert_eq!(env::var("GIT_CONFIG_KEY_0").unwrap(),format!("url.{}.insteadOf",args[3]));
    if args[1]=="--get-url"{
        assert_ne!(env::var("GIT_ALLOW_PROTOCOL").unwrap_or_default(),"ssh");
        if args[3].ends_with("rewrite.git"){ println!("ssh://other.example/repo"); }
        else { println!("{}",args[3]); }
        return;
    }
    assert_eq!(args[1],"--heads");
    assert_eq!(env::var("GIT_ALLOW_PROTOCOL").unwrap(),"ssh");
    let host = "The authenticity of host '[127.0.0.1]:2233 ([127.0.0.1]:2233)' can't be established.\r\n\
                ED25519 key fingerprint is SHA256:Abcdefghijklmnopqrstuvwxyz0123456789+/ABCDE.\r\n\
                This key is not known by any other names.\r\n\
                Are you sure you want to continue connecting (yes/no/[fingerprint])? ";
    let key = "Enter passphrase for key '/private/用户/🔑': ";
    let fail=|reason:&str| -> ! {
        eprintln!("{} private error details",reason);
        println!("private failure details");
        exit(128)
    };
    match mode.unwrap(){
        "agent"=>eprintln!("debug3: sign_and_send_pubkey: signing using ssh-ed25519"),
        "final"=>eprintln!("client_loop: send disconnect: Broken pipe"),
        "broken"=>fail("client_loop: send disconnect: Broken pipe"),
        "first"=>{
            let answer=ask(host,true);
            assert!(answer.status.success() && answer.stdout==b"yes\n");
            assert!(ask(key,false).status.success());
        }
        "deny"=>{
            let answer=ask(host,true);
            assert!(!answer.status.success() && answer.stdout.is_empty());
            return; // a spurious success must still report the refusal
        }
        "legacy"=>{
            let answer=ask(host,false);
            assert!(answer.status.success() && answer.stdout==b"no\n");
            fail("Host key verification failed.")
        }
        "wrong"=>{
            assert!(!ask(&host.replace("2233","4433"),true).status.success());
            fail("Host key verification failed.")
        }
        "missing"=>{
            assert!(!ask(&host.replace("SHA256:","UNKNOWN:"),true).status.success());
            fail("Host key verification failed.")
        }
        "password"=>assert!(ask("git@127.0.0.1's password:",false).status.success()),
        "retry"=>{
            assert!(ask(key,false).status.success());
            assert!(!ask(key,false).status.success());
            fail("Authentication failed.")
        }
        "cancel"=>{let _=ask(key,false); fail("Authentication failed.")}
        "changed"=>fail("WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!\nHost key verification failed."),
        "denied"=>fail("Permission denied (publickey)."),
        "offline"=>fail("ssh: connect to host example port 22: Connection refused"),
        "silent"=>{
            assert_eq!(env::var("SSH_ASKPASS_REQUIRE").unwrap(),"force");
            assert!(!env::var("SSH_ASKPASS").unwrap().contains("alula-askpass"));
            fail("Permission denied (publickey).")
        }
        _=>panic!("unknown scenario"),
    };
    println!("{}\t{}", "a".repeat(40),args[4]);
}
"#;

#[test]
fn ssh_challenges_bind_host_fingerprint_and_response_to_one_child() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();
    let exe = root.join(format!("probe{}", env::consts::EXE_SUFFIX));
    fs::write(root.join("probe.rs"), PROBE).unwrap();
    assert!(Command::new("rustc")
        .args(["--edition=2021", "probe.rs", "-o"])
        .arg(&exe)
        .current_dir(root)
        .status()
        .unwrap()
        .success());
    let helper = Path::new(env!("CARGO_BIN_EXE_alula-askpass"));
    let run = |mode: &str, expected: &[&str], diagnostic: Option<Diagnostic>| {
        let session = Askpass::default();
        let url = if mode == "agent" {
            "ssh://git.example.test/repo.git"
        } else {
            TARGET
        };
        thread::scope(|s| {
            let job = s.spawn(|| {
                execute_with_policy(
                    invocation(root, &exe, url, mode),
                    None,
                    &AtomicBool::new(false),
                    None,
                    Some((&session, helper)),
                    mode == "silent",
                )
            });
            let until = Instant::now() + Duration::from_secs(12);
            let mut prompts = Vec::new();
            while !job.is_finished() {
                if let Some(prompt) = session.take_prompt() {
                    assert_eq!(prompt.host, "127.0.0.1:2233");
                    prompts.push(prompt.kind);
                    let answer = if prompt.kind == "confirm" {
                        assert_eq!(prompt.fingerprint, FINGERPRINT);
                        Some(if mode == "first" { "yes" } else { "no" })
                    } else if mode == "cancel" {
                        None
                    } else {
                        Some("synthetic 🔑")
                    };
                    assert!(session.finish(prompt.id, answer.map(str::to_owned)));
                }
                assert!(Instant::now() < until);
                thread::sleep(Duration::from_millis(10));
            }
            assert_eq!(prompts, expected, "{mode}");
            let result = job.join().unwrap();
            if mode == "cancel" {
                assert_eq!(result.err(), Some(Failure::Cancelled));
                return;
            }
            let out = result.unwrap();
            assert!(out.stderr.is_empty());
            assert_eq!(out.diagnostic, diagnostic, "{mode}");
            if diagnostic.is_some() {
                assert!(out.exit_code != 0 && out.stdout.is_empty());
            } else {
                assert_eq!(out.exit_code, 0);
                assert!(!out.stdout.is_empty());
            }
        })
    };
    run("agent", &[], None);
    run("final", &[], None);
    run("broken", &[], Some(Diagnostic::CannotConnect));
    run("first", &["confirm", "passphrase"], None);
    run("deny", &["confirm"], Some(Diagnostic::HostKeyRejected));
    run("legacy", &["confirm"], Some(Diagnostic::HostKeyRejected));
    run("wrong", &[], Some(Diagnostic::HostKeyMismatch));
    run("missing", &[], Some(Diagnostic::HostKeyRejected));
    run("password", &["password"], None);
    run("retry", &["passphrase"], Some(Diagnostic::Authentication));
    run("cancel", &["passphrase"], None);
    run("changed", &[], Some(Diagnostic::HostKeyMismatch));
    run("denied", &[], Some(Diagnostic::Authentication));
    run("offline", &[], Some(Diagnostic::CannotConnect));
    run("silent", &[], Some(Diagnostic::InteractionRequired));
    let rewritten = invocation(root, &exe, "ssh://git.example.test/rewrite.git", "agent");
    assert_eq!(
        editor_git::execute(rewritten, &AtomicBool::new(false)).err(),
        Some(Failure::Unavailable)
    );
}
