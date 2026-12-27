use editor_git::{execute_checked, Execution, Failure, Invocation};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::AtomicBool,
};

struct Repo {
    _temp: tempfile::TempDir,
    root: PathBuf,
    git: PathBuf,
}

const FROM: &str = "-源 [1] 😀.txt";
const TO: &str = "子 目录/-新文件 😀.txt";
const STAGED: &str = "\u{feff}部分暂存 🥝\r\n";
const DISK: &str = "磁盘有后续编辑 🚀\r\n";

impl Repo {
    fn new() -> Self {
        let git = env::split_paths(&env::var_os("PATH").unwrap())
            .map(|p| p.join(if cfg!(windows) { "git.exe" } else { "git" }))
            .find(|p| p.is_absolute() && p.is_file())
            .unwrap();
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("repo");
        fs::create_dir(&root).unwrap();
        let s = Self {
            _temp: temp,
            root,
            git,
        };
        s.run(&["init", "-q", "-b", "main"]);
        s.run(&["config", "core.autocrlf", "false"]);
        s.run(&["config", "core.hooksPath", "disabled-hooks"]);
        fs::create_dir(s.root.join("子 目录")).unwrap();
        s.write(FROM, "base\n");
        s.write("other", "base\n");
        s.run(&["add", "--all"]);
        s.run(&[
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.invalid",
            "-c",
            "commit.gpgSign=false",
            "commit",
            "-qm",
            "base",
        ]);
        s.write(FROM, STAGED);
        s.write("other", "unrelated staged");
        s.run(&["add", "--all"]);
        s.write(FROM, DISK);
        s.write("other", "unrelated dirty");
        s
    }

    fn run(&self, args: &[&str]) -> Vec<u8> {
        let output = Command::new(&self.git)
            .current_dir(&self.root)
            .args(args)
            .output()
            .unwrap();
        assert!(output.status.success(), "{args:?}: {:?}", output.stderr);
        output.stdout
    }

    fn write(&self, name: &str, contents: &str) {
        fs::write(self.root.join(name), contents).unwrap();
    }

    fn call(
        &self,
        args: &[&str],
        expected: Option<&str>,
        cancel: bool,
    ) -> Result<Execution, Failure> {
        execute_checked(
            Invocation {
                executable: self.git.clone(),
                root: self.root.clone(),
                args: args.iter().copied().map(str::to_owned).collect(),
                timeout_ms: 5000,
            },
            expected,
            &AtomicBool::new(cancel),
        )
    }

    fn receipt(&self, path: &str) -> String {
        self.call(
            &[
                "--literal-pathspecs",
                "ls-files",
                "--stage",
                "-z",
                "--",
                path,
            ],
            None,
            false,
        )
        .unwrap()
        .retry_stamp
        .unwrap()
    }

    fn rename(&self, from: &str, to: &str, stamp: &str) -> Result<Execution, Failure> {
        self.call(&["mv", "--", from, to], Some(stamp), false)
    }
}

#[test]
fn git_move_preserves_staged_blob_and_unstaged_edits_across_folders_and_case() {
    let s = Repo::new();
    let head = s.run(&["rev-parse", "HEAD"]);
    let mut from = FROM;
    for to in [TO, "子 目录/-新文件 😀.TXT"] {
        let query = [
            "--literal-pathspecs",
            "ls-files",
            "--stage",
            "-z",
            "--",
            from,
            to,
        ];
        let entry = s.call(&query, None, false).unwrap();
        assert_eq!(entry.exit_code, 0);
        assert_eq!(entry.stdout, s.run(&query[..6]));
        let result = s.rename(from, to, &s.receipt(from)).unwrap();
        assert_eq!(result.exit_code, 0, "{:?}", result.stderr);
        assert_eq!(result.command, "mv");
        assert_eq!(s.run(&["rev-parse", "HEAD"]), head);
        assert_eq!(s.run(&["show", &format!(":{to}")]), STAGED.as_bytes());
        assert_eq!(fs::read(s.root.join(to)).unwrap(), DISK.as_bytes());
        assert_eq!(
            s.run(&["ls-files", "-z"]),
            format!("other\0{to}\0").as_bytes()
        );
        assert_eq!(s.run(&["show", ":other"]), b"unrelated staged");
        assert_eq!(fs::read(s.root.join("other")).unwrap(), b"unrelated dirty");
        let target = Path::new(to);
        assert!(s
            .root
            .join(target.parent().unwrap())
            .read_dir()
            .unwrap()
            .any(|e| e.unwrap().file_name() == target.file_name().unwrap()));
        from = to;
    }
    assert!(!s.root.join(FROM).exists());
}

#[test]
fn git_move_blocks_cancellation_unsafe_operands_and_stale_authorization() {
    let s = Repo::new();
    let stamp = s.receipt(FROM);
    let args = ["mv", "--", FROM, TO];
    assert_eq!(
        s.call(&args, Some(&stamp), true).err(),
        Some(Failure::Cancelled)
    );
    assert_eq!(s.call(&args, None, false).err(), Some(Failure::Invalid));
    for bad in [
        vec!["mv", "-f", FROM, TO],
        vec!["mv", "--", FROM, TO, "other"],
        vec!["mv", "--", FROM, FROM],
        vec!["mv", "--", FROM, ".git/HEAD"],
        vec!["mv", "--", FROM, "../outside"],
        vec!["mv", "--", FROM, "子 目录/../outside"],
        vec!["mv", "--", FROM, "/absolute"],
        vec!["mv", "--", FROM, "子 目录/"],
        #[cfg(windows)]
        vec!["mv", "--", FROM, r"子 目录\..\outside"],
        #[cfg(windows)]
        vec!["mv", "--", FROM, r"C:/outside"],
    ] {
        assert_eq!(
            s.call(&bad, Some(&stamp), false).err(),
            Some(Failure::Invalid)
        );
    }
    s.write(FROM, "new disk bytes");
    assert_eq!(
        s.rename(FROM, TO, &stamp).err(),
        Some(Failure::WriteChanged)
    );
    s.write(FROM, DISK);
    s.run(&["add", "other"]);
    assert_eq!(
        s.rename(FROM, TO, &stamp).err(),
        Some(Failure::WriteChanged)
    );
    let current = s.receipt(FROM);
    s.write(".git/index.lock", "external");
    let locked = s.rename(FROM, TO, &current).unwrap();
    assert_ne!(locked.exit_code, 0);
    assert_eq!(
        fs::read(s.root.join(".git/index.lock")).unwrap(),
        b"external"
    );
    assert_eq!(fs::read(s.root.join(FROM)).unwrap(), DISK.as_bytes());
    assert!(!s.root.join(TO).exists());
}

#[test]
fn git_move_rejects_existing_and_missing_index_targets_nested_repos_and_links() {
    let s = Repo::new();
    s.write("tracked", "retained");
    s.run(&["add", "--", "tracked"]);
    fs::remove_file(s.root.join("tracked")).unwrap();
    s.write(TO, "protected");
    s.run(&["init", "-q", "nested"]);
    let stamp = s.receipt(FROM);
    let before = s.run(&["ls-files", "--stage", "-z"]);
    let reject = |to| {
        assert_eq!(
            s.rename(FROM, to, &stamp).err(),
            Some(Failure::WriteChanged)
        )
    };
    for to in [
        "tracked",
        "other",
        TO,
        "子 目录",
        "nested/file",
        "absent/file",
    ] {
        reject(to);
    }
    let alt = "-源 [1] 😀.TXT";
    if !s.root.join(alt).exists() {
        s.write(alt, "different file");
        s.run(&["config", "core.ignoreCase", "true"]);
        reject(alt);
        assert_eq!(fs::read(s.root.join(alt)).unwrap(), b"different file");
    }
    #[cfg(windows)]
    if std::os::windows::fs::symlink_dir(s.root.join("子 目录"), s.root.join("link")).is_ok() {
        reject("link/new");
    }
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(s.root.join("子 目录"), s.root.join("link")).unwrap();
        reject("link/new");
        std::os::unix::fs::symlink(s.root.join("other"), s.root.join("alias")).unwrap();
        reject("alias");
        fs::remove_file(s.root.join(FROM)).unwrap();
        std::os::unix::fs::symlink(s.root.join("other"), s.root.join(FROM)).unwrap();
        reject("destination");
    }
    assert_eq!(s.run(&["ls-files", "--stage", "-z"]), before);
    assert_eq!(fs::read(s.root.join(TO)).unwrap(), b"protected");
    assert_eq!(fs::read(s.root.join("other")).unwrap(), b"unrelated dirty");
}

#[test]
fn git_move_rejects_replacing_an_indexed_parent() {
    let s = Repo::new();
    fs::remove_file(s.root.join("other")).unwrap();
    fs::create_dir(s.root.join("other")).unwrap();
    let before = s.run(&["ls-files", "--stage", "-z"]);
    let result = s.rename(FROM, "other/new", &s.receipt(FROM));
    assert_eq!(s.run(&["ls-files", "--stage", "-z"]), before);
    assert_eq!(result.err(), Some(Failure::WriteChanged));
    assert_eq!(fs::read(s.root.join(FROM)).unwrap(), DISK.as_bytes());
}

#[test]
fn git_move_rechecks_linked_worktree_identity_and_nested_source() {
    let mut s = Repo::new();
    let main = s.root.clone();
    s.run(&["worktree", "add", "--detach", "-q", "../linked", "HEAD"]);
    s.root = main.with_file_name("linked");
    let receipt = s.receipt(FROM);
    let result = s.rename(FROM, "renamed", &receipt).unwrap();
    assert_eq!(result.exit_code, 0, "{:?}", result.stderr);
    assert_eq!(s.run(&["show", ":renamed"]), b"base\n");

    let copied = main.with_file_name("copy");
    fs::create_dir(&copied).unwrap();
    fs::copy(s.root.join(".git"), copied.join(".git")).unwrap();
    fs::copy(s.root.join("renamed"), copied.join("renamed")).unwrap();
    s.root = copied;
    assert_eq!(
        s.rename("renamed", "wrong", &s.receipt("renamed")).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(s.run(&["show", ":renamed"]), b"base\n");
    s.root = main;
    assert_eq!(s.run(&["show", &format!(":{FROM}")]), STAGED.as_bytes());
    assert_eq!(s.rename(FROM, TO, &s.receipt(FROM)).unwrap().exit_code, 0);
    let receipt = s.receipt(TO);
    s.run(&["init", "-q", "子 目录"]);
    assert_eq!(
        s.rename(TO, FROM, &receipt).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(fs::read(s.root.join(TO)).unwrap(), DISK.as_bytes());
}
