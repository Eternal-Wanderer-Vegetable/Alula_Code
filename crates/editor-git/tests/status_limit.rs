use editor_git::{execute, Failure, Invocation};
use editor_process::ProcessSupervisor;
use std::{
    env, fs,
    io::{BufWriter, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

fn invocation(executable: &Path, root: &Path, limit: Option<u32>) -> Invocation {
    let mut args = vec![
        "--no-optional-locks",
        "status",
        "--porcelain",
        "-z",
        "--branch",
        "--ahead-behind",
        "--untracked-files=no",
    ]
    .into_iter()
    .map(str::to_owned)
    .collect::<Vec<_>>();
    if let Some(n) = limit {
        args.push(format!("--alula-status-limit={n}"));
    }
    Invocation {
        executable: executable.to_owned(),
        root: root.to_owned(),
        args,
        timeout_ms: 30000,
    }
}

#[test]
fn low_limit_stops_real_git_before_four_mib_without_relaxing_the_raw_limit() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();
    let git = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|path| path.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let run = |args: &[&str]| {
        let output = Command::new(&git)
            .current_dir(root)
            .args(args)
            .output()
            .unwrap();
        assert!(output.status.success(), "{:?}", output.stderr);
        String::from_utf8(output.stdout).unwrap()
    };
    run(&["init", "-q", "-b", "main"]);
    let hash = run(&["hash-object", "-w", "--stdin"]);
    // Index-only fixture: >4 MiB of real porcelain with no working files.
    let mut update = Command::new(&git)
        .current_dir(root)
        .args(["update-index", "--index-info"])
        .stdin(Stdio::piped())
        .spawn()
        .unwrap();
    let suffix = "a".repeat(170);
    {
        let mut pipe = BufWriter::new(update.stdin.take().unwrap());
        for n in 0..24000 {
            writeln!(pipe, "100644 {}\t{n:05}-{suffix}", hash.trim()).unwrap();
        }
    }
    assert!(update.wait().unwrap().success());
    let cancel = AtomicBool::new(false);
    let query = |n| execute(invocation(&git, root, n), &cancel);
    let row = query(Some(1)).unwrap();
    assert_eq!(row.exit_code, 0);
    let rows = String::from_utf8(row.stdout).unwrap();
    let fields = rows.split_terminator('\0').collect::<Vec<_>>();
    assert_eq!(fields.len(), 3);
    assert!(fields[0].starts_with("## "));
    assert_eq!(fields[1], format!("AD 00000-{suffix}"));
    assert_eq!(fields[2], format!("AD 00001-{suffix}"));
    for limit in [None, Some(0), Some(30000)] {
        assert_eq!(query(limit).err(), Some(Failure::OutputLimit));
    }
}

#[test]
fn cancellation_reaps_the_limited_query_and_its_descendants() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();
    fs::create_dir(root.join(".git")).unwrap();
    fs::write(root.join(".git/runner-mode"), "slow").unwrap();
    let exe = root.join(format!("fixture{}", env::consts::EXE_SUFFIX));
    assert!(Command::new("rustc")
        .arg("../../tools/vscode-parity/fixtures/git-20/runner.rs")
        .arg("-o")
        .arg(&exe)
        .status()
        .unwrap()
        .success());
    let cancel = AtomicBool::new(false);
    let running = || {
        ProcessSupervisor::global()
            .snapshot()
            .unwrap()
            .into_iter()
            .any(|p| p.workspace.map(PathBuf::from).as_deref() == Some(root))
    };
    thread::scope(|s| {
        let job = s.spawn(|| execute(invocation(&exe, root, Some(1)), &cancel));
        let deadline = Instant::now() + Duration::from_secs(10);
        while !running() {
            assert!(Instant::now() < deadline && !job.is_finished());
            thread::sleep(Duration::from_millis(10));
        }
        cancel.store(true, Ordering::Release);
        assert_eq!(job.join().unwrap().err(), Some(Failure::Cancelled));
    });
    assert!(!running());
}
