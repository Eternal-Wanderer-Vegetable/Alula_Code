use editor_git::{execute, Failure, Invocation};
use std::{
    fs,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

#[test]
fn bounded_git_commands() {
    let root = tempfile::tempdir().unwrap();
    let dir = root.path().join(".git");
    fs::create_dir(&dir).unwrap();
    let executable = root
        .path()
        .join(format!("工具 A😀{}", std::env::consts::EXE_SUFFIX));
    assert!(Command::new("rustc")
        .arg("../../tools/vscode-parity/fixtures/git-20/runner.rs")
        .arg("-o")
        .arg(&executable)
        .status()
        .unwrap()
        .success());
    let run = |mode: &str, op: &str, timeout_ms, token: &AtomicBool| {
        fs::write(dir.join("runner-mode"), mode).unwrap();
        execute(
            Invocation {
                executable: executable.clone(),
                root: root.path().to_owned(),
                args: vec![op.to_owned()],
                timeout_ms,
            },
            token,
        )
    };
    let token = AtomicBool::new(false);
    for stream in ["stdout", "stderr"] {
        assert_eq!(
            run(stream, "status", 5000, &token).err(),
            Some(Failure::OutputLimit)
        );
    }
    assert_eq!(
        run("slow", "status", 800, &token).err(),
        Some(Failure::Timeout)
    );
    assert_eq!(run("crash", "status", 5000, &token).unwrap().exit_code, 47);
    let pre = AtomicBool::new(true);
    assert_eq!(
        run("write", "commit", 5000, &pre).err(),
        Some(Failure::Cancelled)
    );
    let started = dir.join("started");
    assert!(!started.exists());
    let finished = dir.join("finished");
    thread::scope(|s| {
        let job = s.spawn(|| run("write", "commit", 5000, &token));
        let until = Instant::now() + Duration::from_secs(4);
        while !started.exists() {
            assert!(Instant::now() < until);
            thread::sleep(Duration::from_millis(5));
        }
        token.store(true, Ordering::Release);
        assert_eq!(job.join().unwrap().unwrap().exit_code, 0);
    });
    assert!(finished.exists());
    fs::remove_file(&finished).unwrap();
    token.store(false, Ordering::Release);
    assert_eq!(
        run("verbose", "commit", 5000, &token).err(),
        Some(Failure::WriteUnknown)
    );
    assert!(finished.exists());
    fs::remove_file(&finished).unwrap();
    assert_eq!(
        run("timeout", "commit", 700, &token).err(),
        Some(Failure::WriteUnknown)
    );
    assert!(!finished.exists());
}
