//! Force only disposable Git processes, never the test runner or a user's repo.
use super::*;
use std::{
    sync::atomic::Ordering,
    thread,
    time::{Duration, Instant},
};

const BRANCH: &str = "refs/heads/main";
const TRACKING: &str = "refs/remotes/one/main";

#[test]
fn readback() {
    let repo = push_repo();
    let second = repo.root.with_file_name("push-only.git");
    let push = second.to_str().unwrap();
    repo.run(&["clone", "--bare", "-q", "--", ".", push]);
    repo.run(&["config", "remote.one.pushurl", push]);
    let stamp = repo.list().1;
    let read = |url: &str, reference: &str, silent| {
        editor_git::execute_with_policy(
            Invocation {
                root: repo.root.clone(),
                executable: repo.git.clone(),
                args: [
                    "ls-remote",
                    "--refs",
                    "--heads",
                    "--",
                    "one",
                    url,
                    reference,
                ]
                .map(str::to_owned)
                .into(),
                timeout_ms: 10000,
            },
            Some(&stamp),
            &AtomicBool::new(false),
            None,
            None,
            silent,
        )
    };
    let tip = repo.run(&["rev-parse", "HEAD"]);
    let result = read(push, BRANCH, true).unwrap();
    assert!(result.stderr.is_empty() && result.retry_stamp.is_none());
    assert_eq!(result.stdout, format!("{tip}\t{BRANCH}\n").as_bytes());
    assert_ne!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        tip
    );
    assert!(repo.run(&["for-each-ref", TRACKING]).is_empty());
    let missing = read(push, "refs/heads/absent", true).unwrap();
    assert!(missing.stdout.is_empty() && missing.exit_code == 0);
    for name in ["main", "refs/tags/main", "refs/heads/*", "refs/heads/.."] {
        assert_eq!(read(push, name, true).err(), Some(Failure::Invalid));
    }
    assert_eq!(read(push, BRANCH, false).err(), Some(Failure::Invalid));
    assert_eq!(
        read(&repo.url, BRANCH, true).err(),
        Some(Failure::WriteChanged)
    );
    repo.run(&["config", "remote.one.pushurl", &repo.url]);
    assert_eq!(read(push, BRANCH, true).err(), Some(Failure::WriteChanged));
}

// The hook holds an OS file lock, independent of command registration. Its
// release establishes that the descendant has stopped, including on Windows.
const CHILD: &str = r#"
use std::{env, fs, io::Write, process, thread, time::Duration};
fn main() {
    let args: Vec<_> = env::args().skip(1).collect();
    if args == ["--hold"] {
        let guard = fs::File::create("interrupt.guard").unwrap();
        guard.try_lock().unwrap();
        fs::write("interrupt.ready", process::id().to_string()).unwrap();
        thread::sleep(Duration::from_secs(20));
        fs::write("interrupt.expired", "").unwrap();
        process::exit(1);
    }
    // Run the original operation once but lose its entire push receipt.
    let git = fs::read_to_string(".git/fixture-git").unwrap();
    let out = process::Command::new(git).args(&args).output().unwrap();
    if args.iter().any(|arg| arg == "push") && out.status.success() {
        eprintln!("fatal: the remote end hung up unexpectedly");
        process::exit(1);
    }
    std::io::stdout().write_all(&out.stdout).unwrap();
    std::io::stderr().write_all(&out.stderr).unwrap();
    process::exit(out.status.code().unwrap());
}
"#;

fn install(path: &Path, run: &str) {
    fs::write(path, format!("#!/bin/sh\n{run}\n")).unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
    }
}

fn guarded(repo: &Repo, cwd: &Path, args: &[&str], stamp: Option<&str>, fetch: bool) {
    let ready = cwd.join("interrupt.ready");
    let cancel = AtomicBool::new(false);
    let request = Invocation {
        executable: repo.git.clone(),
        root: repo.root.clone(),
        args: args.iter().copied().map(String::from).collect(),
        timeout_ms: if fetch { 15000 } else { 5000 },
    };
    thread::scope(|s| {
        let job = s.spawn(|| execute_checked(request, stamp, &cancel));
        let until = Instant::now() + Duration::from_secs(12);
        while !ready.exists() && !job.is_finished() && Instant::now() < until {
            thread::sleep(Duration::from_millis(10));
        }
        if fetch {
            cancel.store(true, Ordering::Release);
        }
        let result = job.join().unwrap();
        assert!(
            ready.exists(),
            "hook never started: {args:?} {:?}",
            result.err()
        );
        assert_eq!(
            result.err(),
            Some(if fetch {
                Failure::Cancelled
            } else {
                Failure::WriteUnknown
            })
        );
    });
    assert!(!editor_process::ProcessSupervisor::global()
        .snapshot()
        .unwrap()
        .into_iter()
        .any(|p| p.workspace.map(PathBuf::from).as_ref() == Some(&repo.root)));
    let lease = fs::File::open(cwd.join("interrupt.guard")).unwrap();
    let until = Instant::now() + Duration::from_secs(3);
    while lease.try_lock().is_err() {
        assert!(Instant::now() < until, "descendant alive: {args:?}");
        thread::sleep(Duration::from_millis(10));
    }
    assert!(!cwd.join("interrupt.expired").exists());
}

fn push_timeout(run: &str, phase: &str) {
    let repo = push_repo();
    let old = repo.run(&["rev-parse", "HEAD^"]);
    let tip = repo.run(&["rev-parse", "HEAD"]);
    repo.run(&["update-ref", TRACKING, &old]);
    let bare = Path::new(&repo.url);
    repo.run(&["--git-dir", &repo.url, "config", "core.hooksPath", "hooks"]);
    install(&bare.join("hooks").join(phase), run);
    let args = [
        "push",
        "--porcelain",
        "--no-recurse-submodules",
        "--",
        "one",
        &repo.url,
        MAIN,
    ];
    guarded(&repo, bare, &args, Some(&repo.push_stamp(false)), false);
    let receiver = repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]);
    assert_eq!(
        receiver,
        if phase == "pre-receive" { &old } else { &tip }.as_str()
    );
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), tip);
    assert_eq!(repo.run(&["rev-parse", TRACKING]), old);
    assert!(!bare.join("refs/heads/main.lock").exists());
    assert!(!repo.root.join(".git/refs/remotes/one/main.lock").exists());
    assert!(!repo.root.join(".git/index.lock").exists());
}

fn fetch_interrupt(run: &str) {
    let repo = push_repo();
    repo.run(&["config", "core.hooksPath", ".git/hooks"]);
    let old = repo.run(&["rev-parse", "HEAD^"]);
    let tip = repo.run(&["rev-parse", "HEAD"]);
    install(&repo.root.join(".git/hooks/reference-transaction"),
        &format!("[ \"$1\" = prepared ] || exit 0\nwhile read old new name; do\n  if [ \"$name\" = {TRACKING} ]; then {run}; fi\ndone"));
    let args = [
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "one",
        &repo.url,
    ];
    guarded(&repo, &repo.root, &args, Some(&repo.list().1), true);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        old
    );
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), tip);
    assert!(repo.run(&["for-each-ref", TRACKING]).is_empty());
    assert!(repo.root.join(".git/refs/remotes/one/main.lock").is_file());
    assert!(!repo.root.join(".git/index.lock").exists());
}

fn add_timeout(run: &str) {
    let repo = push_repo();
    let old = repo.run(&["rev-parse", "HEAD^"]);
    let tip = repo.run(&["rev-parse", "HEAD"]);
    let file = repo.root.join("tracked");
    fs::write(&file, "staged").unwrap();
    repo.run(&["add", "--", "tracked"]);
    let original = fs::read(repo.root.join(".git/index")).unwrap();
    let edit = "\u{feff}保留编辑 😀\r\n";
    fs::write(&file, edit).unwrap();
    fs::write(
        repo.root.join(".git/info/attributes"),
        "tracked filter=hold\n",
    )
    .unwrap();
    repo.run(&["config", "filter.hold.required", "true"]);
    repo.run(&["config", "filter.hold.clean", run]);
    guarded(
        &repo,
        &repo.root,
        &["--literal-pathspecs", "add", "--", "tracked"],
        None,
        false,
    );
    assert_eq!(fs::read(repo.root.join(".git/index")).unwrap(), original);
    assert_eq!(fs::read_to_string(&file).unwrap(), edit);
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), tip);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        old
    );
    let lock = repo.root.join(".git/index.lock");
    assert!(lock.is_file());
    // Only this fixture knows the lock's owner and has verified its exit.
    fs::remove_file(lock).unwrap();
    repo.run(&["config", "--remove-section", "filter.hold"]);
    let retry = repo
        .at(
            &repo.root,
            &["--literal-pathspecs", "add", "--", "tracked"],
            None,
        )
        .unwrap();
    assert_eq!(retry.exit_code, 0);
    assert_eq!(repo.run(&["show", ":tracked"]), edit.trim_end());
}

fn nonzero_no_receipt(executable: &Path) {
    let repo = push_repo();
    fs::write(
        repo.root.join(".git/fixture-git"),
        repo.git.to_str().unwrap(),
    )
    .unwrap();
    let result = execute_checked(
        Invocation {
            executable: executable.to_owned(),
            root: repo.root.clone(),
            args: [
                "push",
                "--porcelain",
                "--no-recurse-submodules",
                "--",
                "one",
                &repo.url,
                MAIN,
            ]
            .map(str::to_owned)
            .into(),
            timeout_ms: 15000,
        },
        Some(&repo.push_stamp(false)),
        &AtomicBool::new(false),
    );
    assert_eq!(result.err(), Some(Failure::WriteUnknown));
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        repo.run(&["rev-parse", "HEAD"])
    );
}

#[test]
fn interrupted() {
    let temp = tempfile::tempdir().unwrap();
    let source = temp.path().join("child.rs");
    let exe = temp
        .path()
        .join(format!("hold child{}", env::consts::EXE_SUFFIX));
    fs::write(&source, CHILD).unwrap();
    assert!(Command::new("rustc")
        .arg(source)
        .arg("-o")
        .arg(&exe)
        .status()
        .unwrap()
        .success());
    let quoted = exe
        .to_str()
        .unwrap()
        .replace('\\', "/")
        .replace('\'', "'\\''");
    let run = format!("exec '{quoted}' --hold");
    thread::scope(|s| {
        s.spawn(|| push_timeout(&run, "pre-receive"));
        s.spawn(|| push_timeout(&run, "post-receive"));
        s.spawn(|| fetch_interrupt(&run));
        s.spawn(|| add_timeout(&run));
        s.spawn(|| nonzero_no_receipt(&exe));
    });
}
