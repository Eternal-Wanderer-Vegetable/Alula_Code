use editor_git::{execute_checked, Failure, Invocation};
use std::{env, fs, process::Command, sync::atomic::AtomicBool};

#[test]
fn rebase_rechecks_target_and_forbids_commit_during_replay() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let git = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|p| p.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let run = |args: &[&str]| {
        let out = Command::new(&git)
            .current_dir(root)
            .args(args)
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "{}",
            String::from_utf8_lossy(&out.stderr)
        );
        String::from_utf8(out.stdout).unwrap().trim_end().to_owned()
    };
    let dispatch = |args: &[&str], stamp| {
        execute_checked(
            Invocation {
                executable: git.clone(),
                root: root.to_owned(),
                timeout_ms: 10000,
                args: args.iter().copied().map(String::from).collect(),
            },
            stamp,
            &AtomicBool::new(false),
        )
    };
    run(&["init", "-q", "-b", "main"]);
    run(&["config", "user.name", "Test"]);
    run(&["config", "user.email", "test@example.invalid"]);
    run(&["config", "commit.gpgSign", "false"]);
    run(&["commit", "-qm", "base", "--allow-empty"]);
    let base = run(&["rev-parse", "HEAD"]);
    run(&["checkout", "-qb", "topic"]);
    fs::write(root.join("a"), "topic").unwrap();
    run(&["add", "a"]);
    run(&["commit", "-qm", "topic"]);
    let topic = run(&["rev-parse", "HEAD"]);
    run(&["checkout", "-q", "main"]);
    let args = ["rebase", "--no-autostash", "--", "refs/heads/topic"];
    let stamp = format!("{base}\nrefs/heads/main\n{topic}");
    let old = format!("{base}\nrefs/heads/main\n{base}");
    assert!(matches!(
        dispatch(&args, Some(&old)),
        Err(Failure::WriteChanged)
    ));
    assert_eq!(run(&["rev-parse", "HEAD"]), base);
    assert_eq!(dispatch(&args, Some(&stamp)).unwrap().exit_code, 0);
    assert_eq!(run(&["rev-parse", "HEAD"]), topic);
    fs::write(root.join("a"), "staged").unwrap();
    run(&["add", "a"]);
    for dir in ["rebase-merge", "rebase-apply"] {
        let marker = root.join(".git").join(dir);
        fs::create_dir(&marker).unwrap();
        assert!(matches!(
            dispatch(&["commit", "-m", "wrong"], None),
            Err(Failure::WriteChanged)
        ));
        fs::remove_dir(marker).unwrap();
        assert_eq!(run(&["rev-parse", "HEAD"]), topic);
        assert_eq!(run(&["show", ":a"]), "staged");
    }
    fs::write(root.join(".git/REBASE_HEAD"), base).unwrap();
    assert_eq!(
        dispatch(&["commit", "-m", "normal"], None)
            .unwrap()
            .exit_code,
        0
    );
}
