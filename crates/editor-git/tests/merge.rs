use editor_git::{execute_checked, Failure, Invocation};
use std::{env, fs, process::Command, sync::atomic::AtomicBool};

#[test]
fn merge_requires_unchanged_head_branch_source_and_operation() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let exe = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|p| p.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let git = |args: &[&str]| {
        let out = Command::new(&exe)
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
    git(&["init", "-q", "-b", "main"]);
    git(&["config", "user.name", "Merge test"]);
    git(&["config", "user.email", "test@example.invalid"]);
    git(&["commit", "--allow-empty", "-qm", "base"]);
    let base = git(&["rev-parse", "HEAD"]);
    git(&["checkout", "-qb", "topic"]);
    git(&["commit", "--allow-empty", "-qm", "topic"]);
    let topic = git(&["rev-parse", "HEAD"]);
    git(&["checkout", "-q", "main"]);
    let run = |stamp: &str| {
        execute_checked(
            Invocation {
                executable: exe.clone(),
                root: root.to_owned(),
                timeout_ms: 10000,
                args: [
                    "merge",
                    "--no-edit",
                    "--no-overwrite-ignore",
                    "--",
                    "refs/heads/topic",
                ]
                .map(String::from)
                .to_vec(),
            },
            Some(stamp),
            &AtomicBool::new(false),
        )
    };
    let stamp = format!("{base}\nrefs/heads/main\n{topic}");
    for changed in [
        format!("{topic}\nrefs/heads/main\n{topic}"),
        format!("{base}\nrefs/heads/main\n{base}"),
        format!("{base}\nHEAD\n{topic}"),
    ] {
        assert!(matches!(run(&changed), Err(Failure::WriteChanged)));
    }
    git(&["checkout", "-qb", "same"]);
    assert!(matches!(run(&stamp), Err(Failure::WriteChanged)));
    git(&["checkout", "-q", "main"]);
    let marker = root.join(".git/rebase-merge");
    fs::create_dir(&marker).unwrap();
    assert!(matches!(run(&stamp), Err(Failure::WriteChanged)));
    fs::remove_dir(marker).unwrap();
    assert_eq!(git(&["rev-parse", "HEAD"]), base);
    assert_eq!(run(&stamp).unwrap().exit_code, 0);
    assert_eq!(git(&["rev-parse", "HEAD"]), topic);
    git(&["checkout", "--detach", "-q", &base]);
    assert_eq!(run(&format!("{base}\nHEAD\n{topic}")).unwrap().exit_code, 0);
    assert_eq!(git(&["rev-parse", "HEAD"]), topic);
}
