use editor_git::{execute_checked, Failure, Invocation};
use std::{env, fs, process::Command, sync::atomic::AtomicBool};

#[test]
fn discard_requires_confirmed_disk_and_index_and_restores_only_one_path() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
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
        assert!(out.status.success(), "{:?}", out.stderr);
        out.stdout
    };
    git(&["init", "-q"]);
    git(&["config", "core.autocrlf", "false"]);
    let name = "nested/-中 [ab].txt";
    let path = root.join(name);
    fs::create_dir(root.join("nested")).unwrap();
    let index = "\u{feff}staged 👩‍💻 e\u{301}\r\n";
    fs::write(&path, index).unwrap();
    fs::write(root.join("neighbor"), "other").unwrap();
    git(&["add", "."]);
    let call = |args: &[&str], stamp: Option<&str>| {
        execute_checked(
            Invocation {
                root: root.to_path_buf(),
                executable: exe.clone(),
                timeout_ms: 5000,
                args: args.iter().map(|s| s.to_string()).collect(),
            },
            stamp,
            &AtomicBool::new(false),
        )
    };
    let inspect = || {
        call(
            &[
                "--literal-pathspecs",
                "ls-files",
                "--stage",
                "-z",
                "--",
                name,
            ],
            None,
        )
        .unwrap()
        .retry_stamp
        .unwrap()
    };
    let restore = |stamp: Option<&str>| {
        call(
            &["--literal-pathspecs", "checkout-index", "--", name],
            stamp,
        )
    };
    fs::write(&path, "pending").unwrap();
    let first = inspect();
    assert_eq!(restore(None).err(), Some(Failure::Invalid));
    assert_eq!(
        call(&["checkout-index", "--all", "--force"], Some(&first)).err(),
        Some(Failure::Invalid)
    );
    fs::write(&path, "outside").unwrap();
    assert_eq!(restore(Some(&first)).err(), Some(Failure::WriteChanged));
    assert_eq!(fs::read_to_string(&path).unwrap(), "outside");
    let second = inspect();
    fs::write(root.join("neighbor"), "changed").unwrap();
    git(&["add", "neighbor"]);
    assert_eq!(restore(Some(&second)).err(), Some(Failure::WriteChanged));
    let staged = git(&["ls-files", "-s"]);
    assert_eq!(restore(Some(&inspect())).unwrap().exit_code, 0);
    assert_eq!(fs::read_to_string(&path).unwrap(), index);
    fs::remove_file(&path).unwrap();
    fs::remove_dir(root.join("nested")).unwrap();
    let deleted = inspect();
    fs::create_dir(root.join("nested")).unwrap();
    fs::write(&path, "replacement").unwrap();
    assert_eq!(restore(Some(&deleted)).err(), Some(Failure::WriteChanged));
    assert_eq!(fs::read_to_string(&path).unwrap(), "replacement");
    fs::remove_file(&path).unwrap();
    fs::remove_dir(root.join("nested")).unwrap();
    assert_eq!(restore(Some(&inspect())).unwrap().exit_code, 0);
    assert_eq!(fs::read_to_string(&path).unwrap(), index);
    assert_eq!(git(&["ls-files", "-s"]), staged);
    assert_eq!(
        fs::read_to_string(root.join("neighbor")).unwrap(),
        "changed"
    );
}
