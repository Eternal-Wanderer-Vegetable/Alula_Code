use editor_git::{execute_checked, Execution, Failure, Invocation};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::AtomicBool,
};

const CHILD: &str = "子 模块[1] 😀";
const ADD: &[&str] = &["--literal-pathspecs", "add", "--", CHILD];
const RESET: &[&str] = &["--literal-pathspecs", "reset", "-q", "HEAD", "--", CHILD];

struct Repo {
    temp: tempfile::TempDir,
    git: PathBuf,
}

impl Repo {
    fn new() -> Self {
        let git = env::split_paths(&env::var_os("PATH").unwrap())
            .map(|dir| dir.join(if cfg!(windows) { "git.exe" } else { "git" }))
            .find(|p| p.is_absolute() && p.is_file())
            .unwrap();
        let r = Self {
            temp: tempfile::tempdir().unwrap(),
            git,
        };
        r.run(r.root(), &["init", "-q", "-b", "main"]);
        let admin = r.root().join(".git/modules/code");
        fs::create_dir_all(admin.parent().unwrap()).unwrap();
        fs::create_dir(r.child()).unwrap();
        r.run(
            &r.child(),
            &[
                "init",
                "-q",
                "-b",
                "topic",
                &format!("--separate-git-dir={}", admin.display()),
            ],
        );
        r.run(
            &r.child(),
            &["config", "core.worktree", &format!("../../../{CHILD}")],
        );
        r.commit(&r.child(), "base");
        fs::write(
            r.root().join(".gitmodules"),
            format!("[submodule \"code\"]\n\tpath = {CHILD}\n\turl = ./code\n"),
        )
        .unwrap();
        r.run(r.root(), &["add", "--", ".gitmodules"]);
        r.run(
            r.root(),
            &[
                "update-index",
                "--add",
                "--cacheinfo",
                &format!("160000,{},{CHILD}", r.head()),
            ],
        );
        r.commit(r.root(), "gitlink");
        r.commit(&r.child(), "advance");
        for dir in [r.root(), &r.child()] {
            fs::write(dir.join("other"), "staged").unwrap();
            r.run(dir, &["add", "--", "other"]);
            fs::write(dir.join("other"), "edited").unwrap();
        }
        r
    }
    fn root(&self) -> &Path {
        self.temp.path()
    }
    fn child(&self) -> PathBuf {
        self.root().join(CHILD)
    }
    fn run(&self, root: &Path, args: &[&str]) -> String {
        let result = Command::new(&self.git)
            .args([
                "-c",
                "user.name=Fixture",
                "-c",
                "user.email=fixture@example.invalid",
                "-c",
                "commit.gpgSign=false",
            ])
            .args(args)
            .current_dir(root)
            .output()
            .unwrap();
        assert!(
            result.status.success(),
            "{args:?} {}",
            String::from_utf8_lossy(&result.stderr)
        );
        String::from_utf8(result.stdout)
            .unwrap()
            .trim_end()
            .to_owned()
    }
    fn commit(&self, root: &Path, msg: &str) {
        self.run(root, &["commit", "--allow-empty", "-qm", msg]);
    }
    fn head(&self) -> String {
        self.run(&self.child(), &["rev-parse", "HEAD"])
    }
    fn index(&self, root: &Path) -> String {
        self.run(root, &["ls-files", "--stage", "-z"])
    }
    fn exec(&self, args: &[&str], expected: Option<&str>) -> Result<Execution, Failure> {
        execute_checked(
            Invocation {
                root: self.root().to_owned(),
                executable: self.git.clone(),
                args: args.iter().copied().map(String::from).collect(),
                timeout_ms: 15000,
            },
            expected,
            &AtomicBool::new(false),
        )
    }
    fn locked(&self) -> String {
        let lock = self.root().join(".git/index.lock");
        fs::write(&lock, "outside").unwrap();
        let failed = self.exec(ADD, None).unwrap();
        assert_ne!(failed.exit_code, 0);
        assert_eq!(fs::read_to_string(&lock).unwrap(), "outside");
        fs::remove_file(lock).unwrap();
        failed.retry_stamp.unwrap()
    }
}

#[test]
fn gitlink_add_reset_use_only_the_parent_slot() {
    let repo = Repo::new();
    let before = repo.index(repo.root());
    let child = repo.index(&repo.child());
    let old = repo.run(repo.root(), &["rev-parse", &format!("HEAD:{CHILD}")]);
    let next = repo.head();
    assert_ne!(old, next);
    let result = repo.exec(ADD, None).unwrap();
    assert_eq!(
        result.exit_code,
        0,
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    assert_eq!(repo.index(repo.root()), before.replace(&old, &next));
    let result = repo.exec(RESET, None).unwrap();
    assert_eq!(result.exit_code, 0);
    assert_eq!(repo.index(repo.root()), before);
    assert_eq!(repo.index(&repo.child()), child);
    for dir in [repo.root(), &repo.child()] {
        assert_eq!(fs::read_to_string(dir.join("other")).unwrap(), "edited");
    }
    assert_eq!(
        repo.exec(&["update-index", "--cacheinfo", "160000,bad,child"], None)
            .err(),
        Some(Failure::Invalid)
    );
}

#[test]
fn gitlink_retry_is_bound_to_child_head_and_parent_index() {
    let repo = Repo::new();
    let stamp = repo.locked();
    repo.commit(&repo.child(), "advance again");
    let before = repo.index(repo.root());
    assert_eq!(
        repo.exec(ADD, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.index(repo.root()), before);
    let stamp = repo.locked();
    repo.run(repo.root(), &["add", "--", "other"]);
    let updated = repo.index(repo.root());
    assert_ne!(updated, before);
    assert_eq!(
        repo.exec(ADD, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.index(repo.root()), updated);
    let stable = repo.locked();
    assert_eq!(repo.exec(ADD, Some(&stable)).unwrap().exit_code, 0);
}

#[test]
fn gitlink_never_adds_a_replaced_directory_or_follows_a_foreign_marker() {
    let repo = Repo::new();
    let before = repo.index(repo.root());
    let marker = repo.child().join(".git");
    fs::remove_file(&marker).unwrap();
    fs::write(repo.child().join("secret"), "must not enter the index").unwrap();
    assert_eq!(repo.exec(ADD, None).err(), Some(Failure::WriteChanged));
    fs::write(&marker, "gitdir: ../.git\n").unwrap();
    assert_eq!(repo.exec(ADD, None).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.exec(RESET, None).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.index(repo.root()), before);
    assert_eq!(
        fs::read_to_string(repo.child().join("secret")).unwrap(),
        "must not enter the index"
    );
    fs::rename(repo.child(), repo.root().join("backup")).unwrap();
    fs::write(repo.child(), "replacement").unwrap();
    assert_eq!(repo.exec(ADD, None).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.index(repo.root()), before);
}

#[test]
fn declaration_alone_does_not_override_ordinary_blob_writes() {
    let repo = Repo::new();
    repo.commit(repo.root(), "track ordinary blob");
    let before = repo.index(repo.root());
    repo.run(
        repo.root(),
        &[
            "config",
            "-f",
            ".gitmodules",
            "submodule.fake.path",
            "other",
        ],
    );
    repo.run(
        repo.root(),
        &[
            "config",
            "-f",
            ".gitmodules",
            "submodule.fake.url",
            "./fake",
        ],
    );
    let add = ["--literal-pathspecs", "add", "--", "other"];
    let reset = ["--literal-pathspecs", "reset", "-q", "HEAD", "--", "other"];
    assert_eq!(repo.exec(&add, None).unwrap().exit_code, 0);
    assert_ne!(repo.index(repo.root()), before);
    assert_eq!(repo.exec(&reset, None).unwrap().exit_code, 0);
    assert_eq!(repo.index(repo.root()), before);
    assert_eq!(
        fs::read_to_string(repo.root().join("other")).unwrap(),
        "edited"
    );
}

#[test]
fn reset_refuses_to_remove_a_gitlink_missing_from_parent_head() {
    let repo = Repo::new();
    repo.run(
        repo.root(),
        &["update-index", "--force-remove", "--", CHILD],
    );
    repo.commit(repo.root(), "remove gitlink");
    repo.run(
        repo.root(),
        &[
            "update-index",
            "--add",
            "--cacheinfo",
            &format!("160000,{},{CHILD}", repo.head()),
        ],
    );
    let before = repo.index(repo.root());
    assert_eq!(repo.exec(RESET, None).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.index(repo.root()), before);
}
