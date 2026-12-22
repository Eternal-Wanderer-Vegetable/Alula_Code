use editor_git::{execute_checked, Failure, Invocation};
use std::{env, fs, process::Command, sync::atomic::AtomicBool};

#[test]
fn untracked_receipts_exclude_ignored_indexed_directories_and_nested_roots() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let exe = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|p| p.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let git = |args: &[&str]| {
        assert!(Command::new(&exe)
            .current_dir(root)
            .args(args)
            .output()
            .unwrap()
            .status
            .success())
    };
    git(&["init", "-q"]);
    let check = |name: &str, expected: Option<&str>| {
        execute_checked(
            Invocation {
                executable: exe.clone(),
                root: root.to_owned(),
                timeout_ms: 5000,
                args: [
                    "--literal-pathspecs",
                    "ls-files",
                    "--others",
                    "--exclude-standard",
                    "-z",
                    "--",
                    name,
                ]
                .map(String::from)
                .to_vec(),
            },
            expected,
            &AtomicBool::new(false),
        )
    };
    let name = "folder/-中 [ab] 😀.txt";
    fs::create_dir(root.join("folder")).unwrap();
    fs::write(root.join(".gitignore"), "*.keep\n").unwrap();
    fs::write(root.join("folder/test.keep"), "ignored").unwrap();
    fs::write(root.join(name), "new").unwrap();
    let receipt = check(name, None).unwrap().retry_stamp.unwrap();
    assert!(check(name, Some(&receipt)).is_ok());
    fs::write(root.join(name), "external").unwrap();
    assert_eq!(
        check(name, Some(&receipt)).err(),
        Some(Failure::WriteChanged)
    );
    git(&["init", "-q", "nested"]);
    fs::write(root.join("nested/file"), "other").unwrap();
    for path in [
        ".",
        "..",
        "../other",
        "folder",
        "folder/",
        "folder/test.keep",
        "nested",
        "nested/file",
        ".git/config",
    ] {
        assert_eq!(
            check(path, None).err(),
            Some(Failure::WriteChanged),
            "{path}"
        );
    }
    fs::write(root.join(".gitignore"), "folder/\n").unwrap();
    assert_eq!(check(name, None).err(), Some(Failure::WriteChanged));
    fs::write(root.join(".gitignore"), "").unwrap();
    git(&["--literal-pathspecs", "add", "--", name]);
    assert_eq!(check(name, None).err(), Some(Failure::WriteChanged));
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink("../missing", root.join("link")).unwrap();
        assert!(check("link", None).is_ok());
        std::os::unix::fs::symlink("folder", root.join("parent")).unwrap();
        assert_eq!(
            check("parent/test.keep", None).err(),
            Some(Failure::WriteChanged)
        );
    }
}
