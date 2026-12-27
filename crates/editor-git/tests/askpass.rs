use editor_git::{execute_interactive, Askpass, Failure, Invocation, Prompt};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

// Child of the supervised runner, under the same process group / Job. Git's
// credential plumbing stays outside the public command allow-list. No helper
// configuration, real remote, user credential store or network is involved.
const PROBE: &str = r###"
use std::{env, io::Write, net::TcpStream, process::{Command, Stdio}};
fn main() {
    let mode = env::args().nth(2).unwrap();
    if mode == "plain" {
        println!("ordinary output");
        return;
    }
    if mode == "real" {
        let mut git = Command::new("git")
            .args(["-c", "credential.helper=", "credential", "fill"])
            .env("GIT_CONFIG_NOSYSTEM", "1").env("GIT_CONFIG_GLOBAL", env::current_dir().unwrap().join("empty"))
            .env_remove("GIT_CONFIG_PARAMETERS").env_remove("GIT_CONFIG_COUNT")
            .env("GIT_TERMINAL_PROMPT", "0")
            .env("HOME", env::current_dir().unwrap()).env("USERPROFILE", env::current_dir().unwrap())
            .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null())
            .spawn().unwrap();
        git.stdin.take().unwrap().write_all(b"protocol=https\nhost=git.example.test\n\n").unwrap();
        let result = git.wait_with_output().unwrap();
        let data = String::from_utf8_lossy(&result.stdout);
        assert!(result.status.success() && data.lines().any(|x| x.starts_with("username=") && x.len() > 9)
            && data.lines().any(|x| x.starts_with("password=") && x.len() > 9));
        println!("## main");
        return;
    }
    if mode == "echo" {
        // A process without this command's capability cannot claim a prompt.
        let port = env::var("ALULA_GIT_ASKPASS_PORT").unwrap().parse::<u16>().unwrap();
        let mut peer = TcpStream::connect(("127.0.0.1",port)).unwrap();
        peer.write_all(&[0u8;4161]).unwrap();
    }
    let result = Command::new(env::var_os("SSH_ASKPASS").unwrap())
        .arg(format!("Password for 'https://ignore@{}.example.test': ", mode))
        .env_remove("SSH_ASKPASS_PROMPT").output().unwrap();
    assert!(result.status.success() && result.stderr.is_empty());
    if mode == "echo" || mode == "failed" {
        std::io::stdout().write_all(&result.stdout).unwrap();
        std::io::stderr().write_all(&result.stdout).unwrap();
        if mode == "failed" { std::process::exit(1); }
    } else {
        assert!(result.stdout.starts_with(mode.as_bytes()));
        println!("ordinary output");
    }
}
"###;

struct Setup {
    dir: tempfile::TempDir,
    probe: PathBuf,
    helper: PathBuf,
}

impl Setup {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let probe = root.join(format!("probe{}", env::consts::EXE_SUFFIX));
        fs::write(root.join("probe.rs"), PROBE).unwrap();
        fs::write(root.join("empty"), "").unwrap();
        assert!(Command::new("rustc")
            .args(["--edition=2021", "probe.rs", "-o"])
            .arg(&probe)
            .current_dir(root)
            .status()
            .unwrap()
            .success());
        let binary = Path::new(env!("CARGO_BIN_EXE_alula-askpass"));
        let special = root.join("目录 'sample' 🪶");
        fs::create_dir(&special).unwrap();
        let helper = special.join(binary.file_name().unwrap());
        fs::copy(binary, &helper).unwrap();
        Self { dir, probe, helper }
    }

    fn run(
        &self,
        mode: &str,
        session: &Askpass,
        cancel: &AtomicBool,
        timeout_ms: u64,
    ) -> Result<editor_git::Execution, Failure> {
        execute_interactive(
            Invocation {
                executable: self.probe.clone(),
                root: self.dir.path().to_owned(),
                args: vec!["status".into(), mode.into()],
                timeout_ms,
            },
            None,
            cancel,
            None,
            Some((session, &self.helper)),
        )
    }
}

fn next(
    session: &Askpass,
    job: &thread::ScopedJoinHandle<'_, Result<editor_git::Execution, Failure>>,
) -> Prompt {
    let until = Instant::now() + Duration::from_secs(8);
    loop {
        if let Some(prompt) = session.take_prompt() {
            assert!(session.take_prompt().is_none());
            assert!(prompt.id > 0 && prompt.pid > 0);
            return prompt;
        }
        assert!(
            !job.is_finished(),
            "child stopped before the next askpass prompt"
        );
        assert!(Instant::now() < until);
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn real_git_handles_special_paths_and_two_sequential_prompts() {
    let setup = Setup::new();
    let session = Askpass::default();
    let cancel = AtomicBool::new(false);
    thread::scope(|s| {
        let job = s.spawn(|| setup.run("real", &session, &cancel, 10000));
        let first = next(&session, &job);
        assert_eq!(first.kind, "username");
        assert_eq!(first.host, "git.example.test");
        assert!(!session.finish(first.id + 1, None));
        assert!(session.finish(first.id, Some("main".into())));
        assert!(!session.finish(first.id, None));
        let second = next(&session, &job);
        assert_eq!(second.kind, "password");
        assert_eq!(second.host, "git.example.test");
        assert_eq!(first.pid, second.pid);
        assert_ne!(first.id, second.id);
        assert!(!session.finish(first.id, None));
        for invalid in ["\r\n".into(), "\0".into(), "x".repeat(4097)] {
            assert!(!session.finish(second.id, Some(invalid)));
        }
        assert!(session.finish(second.id, Some("a".into())));
        let out = job.join().unwrap().unwrap();
        assert_eq!(out.pid, second.pid);
        assert_eq!(out.exit_code, 0);
        assert!(out.stdout == b"## main\n" && out.stderr.is_empty());
        assert!(session.used());
        assert!(!session.finish(second.id, None));
    });
}

#[test]
fn parallel_prompts_are_scoped_and_echoes_never_escape() {
    let setup = Setup::new();
    let cancel = AtomicBool::new(false);
    let a = Askpass::default();
    let b = Askpass::default();
    thread::scope(|s| {
        let first = s.spawn(|| setup.run("alpha", &a, &cancel, 10000));
        let second = s.spawn(|| setup.run("echo", &b, &cancel, 10000));
        let left = next(&a, &first);
        let right = next(&b, &second);
        assert_ne!(left.pid, right.pid);
        assert_eq!(left.host, "alpha.example.test");
        assert_eq!(right.host, "echo.example.test");
        assert!(!b.finish(left.id, None));
        assert!(!a.finish(right.id, None));
        assert!(b.finish(right.id, Some("synthetic only 🪶".into())));
        assert!(a.finish(left.id, Some("alpha-test".into())));
        let out = first.join().unwrap().unwrap();
        assert_eq!(out.exit_code, 0);
        assert!(out.stdout == b"ordinary output\n");
        assert_eq!(second.join().unwrap().err(), Some(Failure::Unavailable));
        let failed = Askpass::default();
        thread::scope(|s| {
            let job = s.spawn(|| setup.run("failed", &failed, &cancel, 10000));
            let prompt = next(&failed, &job);
            assert!(failed.finish(prompt.id, Some("synthetic only 🪶".into())));
            let out = job.join().unwrap().unwrap();
            assert_eq!(out.exit_code, 1);
            assert!(out.stdout.is_empty() && out.stderr.is_empty());
        });
    });
    let unused = Askpass::default();
    let out = setup.run("plain", &unused, &cancel, 10000).unwrap();
    assert!(!unused.used());
    assert!(out.stdout == b"ordinary output\n");
}

#[test]
fn refusal_cancellation_and_timeouts_retire_the_prompt() {
    let setup = Setup::new();
    for mode in ["refuse", "cancel", "timeout"] {
        let session = Askpass::default();
        let cancel = AtomicBool::new(false);
        let timeout = if mode == "timeout" { 3000 } else { 10000 };
        thread::scope(|s| {
            let job = s.spawn(|| setup.run(mode, &session, &cancel, timeout));
            let prompt = next(&session, &job);
            let failure = match mode {
                "refuse" => {
                    assert!(session.finish(prompt.id, None));
                    Failure::Cancelled
                }
                "cancel" => {
                    cancel.store(true, Ordering::Release);
                    Failure::Cancelled
                }
                _ => Failure::Timeout,
            };
            assert_eq!(job.join().unwrap().err(), Some(failure));
            assert!(!session.finish(prompt.id, Some("late".into())));
            assert!(session.take_prompt().is_none());
            assert!(!editor_process::ProcessSupervisor::global()
                .snapshot()
                .unwrap()
                .into_iter()
                .any(|p| { p.workspace.map(PathBuf::from).as_deref() == Some(setup.dir.path()) }));
        });
    }
}
