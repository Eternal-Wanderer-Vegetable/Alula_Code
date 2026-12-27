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

const INSPECT: &[&str] = &["--literal-pathspecs", "submodule", "status", "--", CHILD];
const UPDATE: &[&str] = &["--literal-pathspecs", "submodule", "update", "--", CHILD];

fn clean_repo() -> Repo {
    let repo = Repo::new();
    repo.run(&repo.child(), &["add", "--", "other"]);
    repo.commit(&repo.child(), "clean");
    repo
}

fn inspect(repo: &Repo, expected: &str) -> Option<String> {
    let result = repo.exec(INSPECT, None).unwrap();
    assert_eq!(result.exit_code, 0);
    assert_eq!(String::from_utf8(result.stdout).unwrap(), expected);
    assert_eq!(result.retry_stamp.is_some(), expected == "ready");
    result.retry_stamp
}

fn set_target(repo: &Repo, id: &str) {
    repo.run(
        repo.root(),
        &[
            "update-index",
            "--cacheinfo",
            &format!("160000,{id},{CHILD}"),
        ],
    );
}

#[test]
fn update_detaches_only_the_selected_child_without_running_configured_strategy() {
    let repo = clean_repo();
    let target = repo.run(repo.root(), &["rev-parse", &format!(":{CHILD}")]);
    let head = repo.head();
    let before = fs::read(repo.root().join(".git/index")).unwrap();
    repo.run(
        repo.root(),
        &[
            "config",
            "submodule.code.update",
            "!echo ran > should-not-run",
        ],
    );
    let stamp = inspect(&repo, "ready").unwrap();
    assert!(stamp.starts_with(&format!("gitlink-update:{target}:{head}:")));
    let result = repo.exec(UPDATE, Some(&stamp)).unwrap();
    assert_eq!(
        result.exit_code,
        0,
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    assert_eq!(repo.head(), target);
    assert_eq!(
        repo.run(&repo.child(), &["rev-parse", "--abbrev-ref", "HEAD"]),
        "HEAD"
    );
    assert_eq!(repo.run(&repo.child(), &["rev-parse", "topic"]), head);
    assert!(!repo.child().join("other").exists());
    assert!(!repo.child().join("should-not-run").exists());
    assert!(!repo.root().join("should-not-run").exists());
    assert_eq!(fs::read(repo.root().join(".git/index")).unwrap(), before);
    assert_eq!(
        fs::read_to_string(repo.root().join("other")).unwrap(),
        "edited"
    );
    inspect(&repo, "current");
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
}

#[test]
fn update_refuses_dirty_child_changed_after_confirmation() {
    let repo = Repo::new();
    inspect(&repo, "dirty");
    repo.run(&repo.child(), &["add", "--", "other"]);
    inspect(&repo, "dirty");
    repo.commit(&repo.child(), "clean");
    let stamp = inspect(&repo, "ready").unwrap();
    let before = repo.head();
    let extra = repo.child().join("extra");
    fs::write(&extra, "untracked").unwrap();
    inspect(&repo, "dirty");
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    fs::remove_file(&extra).unwrap();
    fs::write(repo.child().join("other"), "after confirmation").unwrap();
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.head(), before);
    assert_eq!(
        fs::read_to_string(repo.child().join("other")).unwrap(),
        "after confirmation"
    );
    set_target(&repo, &before);
    inspect(&repo, "dirty");
}

#[test]
fn update_rechecks_parent_index_head_and_uninitialized_child() {
    let repo = clean_repo();
    let stamp = inspect(&repo, "ready").unwrap();
    repo.commit(&repo.child(), "changed HEAD");
    let new = repo.head();
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    let stamp = inspect(&repo, "ready").unwrap();
    repo.run(repo.root(), &["add", "--", "other"]);
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    let stamp = inspect(&repo, "ready").unwrap();
    let before = repo.index(repo.root());
    fs::remove_file(repo.child().join(".git")).unwrap();
    inspect(&repo, "uninitialized");
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.index(repo.root()), before);
    assert_eq!(
        repo.run(
            repo.root(),
            &["--git-dir=.git/modules/code", "rev-parse", "HEAD"]
        ),
        new
    );
    assert!(!repo.child().join(".git").exists());
}

#[test]
fn update_never_fetches_missing_commits_or_overwrites_ignored_files() {
    let repo = clean_repo();
    let target = repo.head();
    set_target(&repo, &"1".repeat(target.len()));
    inspect(&repo, "missing");
    set_target(&repo, &target);
    repo.run(&repo.child(), &["checkout", "-q", "--detach", "HEAD~1"]);
    let old = repo.head();
    fs::write(
        repo.root().join(".git/modules/code/info/exclude"),
        "other\n",
    )
    .unwrap();
    fs::write(repo.child().join("other"), "ignored").unwrap();
    let stamp = inspect(&repo, "ready").unwrap();
    let result = repo.exec(UPDATE, Some(&stamp)).unwrap();
    assert_ne!(result.exit_code, 0);
    assert_eq!(repo.head(), old);
    assert_eq!(
        fs::read_to_string(repo.child().join("other")).unwrap(),
        "ignored"
    );
}

#[test]
fn update_rejects_malformed_paths_flags_and_missing_approval() {
    let repo = clean_repo();
    let stamp = inspect(&repo, "ready").unwrap();
    assert_eq!(repo.exec(UPDATE, None).err(), Some(Failure::Invalid));
    for args in [
        &["submodule", "update", "--", CHILD][..],
        &[
            "--literal-pathspecs",
            "submodule",
            "update",
            "--force",
            "--",
            CHILD,
        ],
        &[
            "--literal-pathspecs",
            "submodule",
            "update",
            "--init",
            "--",
            CHILD,
        ],
        &[
            "--literal-pathspecs",
            "submodule",
            "update",
            "--",
            CHILD,
            "extra",
        ],
        &[
            "--literal-pathspecs",
            "submodule",
            "update",
            "--",
            "../child",
        ],
        &[
            "--literal-pathspecs",
            "submodule",
            "update",
            "--",
            ".git/config",
        ],
        &["rev-list", "--objects", "HEAD"],
    ] {
        assert_eq!(repo.exec(args, Some(&stamp)).err(), Some(Failure::Invalid));
    }
    fs::write(repo.child().join(".git"), "gitdir: ../.git\n").unwrap();
    assert_eq!(
        repo.exec(UPDATE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
}

#[test]
fn update_preflight_requires_the_target_blob_to_be_local() {
    let repo = clean_repo();
    let blob = repo.run(&repo.child(), &["rev-parse", "HEAD:other"]);
    set_target(&repo, &repo.head());
    repo.run(&repo.child(), &["checkout", "--detach", "-q", "HEAD~1"]);
    let before = repo.head();
    let obj = repo
        .root()
        .join(".git/modules/code/objects")
        .join(&blob[..2])
        .join(&blob[2..]);
    fs::rename(&obj, repo.root().join(".git/saved-blob")).unwrap();
    inspect(&repo, "missing");
    assert_eq!(repo.head(), before);
    assert!(!repo.child().join("other").exists());
}

#[test]
fn update_rejects_nested_dirt_and_never_recurses_into_nested_checkout() {
    let repo = clean_repo();
    let child = repo.child();
    let inner = child.join("nested");
    fs::create_dir(&inner).unwrap();
    repo.run(&inner, &["init", "-q", "-b", "inner"]);
    fs::write(inner.join("tracked"), "committed").unwrap();
    repo.run(&inner, &["add", "--", "tracked"]);
    repo.commit(&inner, "first");
    fs::write(
        child.join(".gitmodules"),
        "[submodule \"nested\"]\n\tpath = nested\n\turl = ./nested\n",
    )
    .unwrap();
    repo.run(&child, &["add", "--", ".gitmodules", "nested"]);
    repo.commit(&child, "nested 1");
    set_target(&repo, &repo.head());
    repo.commit(&inner, "second");
    repo.run(&child, &["add", "--", "nested"]);
    repo.commit(&child, "nested 2");
    repo.run(&child, &["config", "submodule.nested.ignore", "all"]);
    repo.run(&child, &["config", "submodule.recurse", "true"]);
    let before = repo.run(&inner, &["rev-parse", "HEAD"]);
    fs::write(inner.join("tracked"), "uncommitted").unwrap();
    inspect(&repo, "dirty");
    fs::write(inner.join("tracked"), "committed").unwrap();
    let stamp = inspect(&repo, "ready").unwrap();
    assert_eq!(repo.exec(UPDATE, Some(&stamp)).unwrap().exit_code, 0);
    assert_eq!(repo.run(&inner, &["rev-parse", "HEAD"]), before);
    assert_eq!(
        repo.run(&inner, &["symbolic-ref", "HEAD"]),
        "refs/heads/inner"
    );
}
