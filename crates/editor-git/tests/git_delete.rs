use editor_git::{execute_checked, Execution, Failure, Invocation};
use std::{env, fs, path::PathBuf, process::Command, sync::atomic::AtomicBool};

const FILE: &str = "子 目录/-中文[1] 😀.txt";
const OTHER: &str = "子 目录/-中文1 😀.txt";
const BYTES: &str = "\u{feff}committed 👩‍💻\r\n";

struct Repo(tempfile::TempDir, PathBuf);
impl Repo {
    fn new() -> Self {
        let git = env::split_paths(&env::var_os("PATH").unwrap())
            .map(|dir| dir.join(if cfg!(windows) { "git.exe" } else { "git" }))
            .find(|p| p.is_absolute() && p.is_file())
            .unwrap();
        let repo = Self(tempfile::tempdir().unwrap(), git);
        repo.git(&["init", "-q", "-b", "main"]);
        repo.git(&["config", "core.autocrlf", "false"]);
        repo.git(&["config", "core.hooksPath", "disabled-hooks"]);
        fs::create_dir(repo.path("子 目录")).unwrap();
        for f in [FILE, OTHER] {
            fs::write(repo.path(f), BYTES).unwrap();
        }
        repo.git(&["add", "--all"]);
        repo.git(&[
            "-c",
            "user.name=Fixture",
            "-c",
            "user.email=delete@example.invalid",
            "-c",
            "commit.gpgSign=false",
            "commit",
            "-qm",
            "base",
        ]);
        fs::write(repo.path(OTHER), "unrelated").unwrap();
        repo.git(&["add", "--all"]);
        repo
    }
    fn path(&self, name: &str) -> PathBuf {
        self.0.path().join(name)
    }
    fn git(&self, args: &[&str]) -> Vec<u8> {
        let result = Command::new(&self.1)
            .args(args)
            .current_dir(self.0.path())
            .output()
            .unwrap();
        assert!(result.status.success(), "{args:?} {:?}", result.stderr);
        result.stdout
    }
    fn run(
        &self,
        args: &[&str],
        expected: Option<&str>,
        cancel: bool,
    ) -> Result<Execution, Failure> {
        execute_checked(
            Invocation {
                executable: self.1.clone(),
                root: self.0.path().to_owned(),
                args: args.iter().copied().map(str::to_owned).collect(),
                timeout_ms: 10000,
            },
            expected,
            &AtomicBool::new(cancel),
        )
    }
    fn inspect(&self, path: &str) -> Result<String, Failure> {
        self.run(
            &[
                "--literal-pathspecs",
                "ls-files",
                "--stage",
                "-v",
                "-z",
                "--",
                path,
            ],
            None,
            false,
        )?
        .retry_stamp
        .ok_or(Failure::Invalid)
    }
    fn delete(&self, stamp: &str) -> Result<Execution, Failure> {
        self.run(&["rm", "--", FILE], Some(stamp), false)
    }
}

#[test]
fn delete_only_the_confirmed_literal_file_and_restore_it() {
    let repo = Repo::new();
    let head = repo.git(&["rev-parse", "HEAD"]);
    let stamp = repo.inspect(FILE).unwrap();
    let result = repo.delete(&stamp).unwrap();
    assert_eq!(
        result.exit_code,
        0,
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    assert!(!repo.path(FILE).exists());
    assert_eq!(repo.git(&["rev-parse", "HEAD"]), head);
    assert_eq!(repo.git(&["show", &format!(":{OTHER}")]), b"unrelated");
    assert_eq!(
        repo.git(&["diff", "--cached", "--name-only", "--diff-filter=D", "-z"]),
        format!("{FILE}\0").as_bytes()
    );
    repo.git(&[
        "--literal-pathspecs",
        "restore",
        "--source=HEAD",
        "--staged",
        "--worktree",
        "--",
        FILE,
    ]);
    assert_eq!(fs::read_to_string(repo.path(FILE)).unwrap(), BYTES);
}

#[test]
fn cancellation_invalid_operands_and_replacement_keep_the_new_file() {
    let repo = Repo::new();
    let stamp = repo.inspect(FILE).unwrap();
    let before = repo.git(&["ls-files", "--stage", "-z"]);
    assert_eq!(
        repo.run(&["rm", "--", FILE], Some(&stamp), true).err(),
        Some(Failure::Cancelled)
    );
    for args in [
        &["rm", "-f", FILE][..],
        &["rm", "--", FILE, OTHER],
        &["rm", "--", "../bad"],
        &["rm", "--", ".git/index"],
    ] {
        assert!(repo.run(args, Some(&stamp), false).is_err());
    }
    assert!(repo.run(&["rm", "--", FILE], None, false).is_err());
    fs::rename(repo.path(FILE), repo.path("old")).unwrap();
    fs::write(repo.path(FILE), "replacement").unwrap();
    assert_eq!(repo.delete(&stamp).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.git(&["ls-files", "--stage", "-z"]), before);
    assert_eq!(fs::read_to_string(repo.path(FILE)).unwrap(), "replacement");
}

#[test]
fn never_force_dirty_staged_untracked_or_locked_deletion() {
    let repo = Repo::new();
    fs::write(repo.path("new"), "new").unwrap();
    assert!(repo.inspect("new").is_err());
    fs::write(repo.path(FILE), "worktree").unwrap();
    for stage in [false, true] {
        if stage {
            repo.git(&["add", "--all"]);
        }
        let stamp = repo.inspect(FILE).unwrap();
        assert_ne!(repo.delete(&stamp).unwrap().exit_code, 0);
        assert_eq!(fs::read_to_string(repo.path(FILE)).unwrap(), "worktree");
    }
    repo.git(&[
        "--literal-pathspecs",
        "restore",
        "--source=HEAD",
        "--staged",
        "--worktree",
        "--",
        FILE,
    ]);
    fs::write(repo.path(".git/index.lock"), "owner").unwrap();
    let stamp = repo.inspect(FILE).unwrap();
    assert_ne!(repo.delete(&stamp).unwrap().exit_code, 0);
    assert_eq!(fs::read_to_string(repo.path(FILE)).unwrap(), BYTES);
    assert_eq!(
        fs::read_to_string(repo.path(".git/index.lock")).unwrap(),
        "owner"
    );
}

#[test]
fn a_replacement_during_the_git_transaction_survives() {
    let repo = Repo::new();
    // Git for Windows also runs executable hooks using its POSIX shell.
    let hooks = repo.path("disabled-hooks");
    fs::create_dir(&hooks).unwrap();
    repo.git(&["config", "core.hooksPath", hooks.to_str().unwrap()]);
    let hook = hooks.join("post-index-change");
    fs::write(
        &hook,
        format!(
            "#!/bin/sh\nprintf replacement > '{}/{}'\n",
            repo.0
                .path()
                .to_str()
                .unwrap()
                .replace('\\', "/")
                .replace('\'', "'\"'\"'"),
            FILE
        ),
    )
    .unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&hook, fs::Permissions::from_mode(0o755)).unwrap();
    }
    let stamp = repo.inspect(FILE).unwrap();
    assert_eq!(repo.delete(&stamp).err(), Some(Failure::WriteUnknown));
    assert_eq!(fs::read_to_string(repo.path(FILE)).unwrap(), "replacement");
}
