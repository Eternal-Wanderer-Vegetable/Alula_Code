use editor_git::{execute_checked, Execution, Failure, Invocation};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::AtomicBool,
};

const LIST: &[&str] = &[
    "config",
    "--local",
    "--null",
    "--get-regexp",
    r"^remote\..*\.(url|pushurl)$",
];
const REMOVE: &[&str] = &["remote", "remove", "--", "team/one"];

struct Repo {
    _temp: tempfile::TempDir,
    root: PathBuf,
    git: PathBuf,
    url: String,
}

impl Repo {
    fn new() -> Self {
        let git = env::split_paths(&env::var_os("PATH").unwrap())
            .map(|dir| dir.join(if cfg!(windows) { "git.exe" } else { "git" }))
            .find(|p| p.is_absolute() && p.is_file())
            .unwrap();
        let temp = tempfile::tempdir().unwrap();
        // Discovery supplies physical roots. TEMP can instead use a short
        // Windows alias, different casing, or a symlink such as macOS /var.
        let base = temp.path().canonicalize().unwrap();
        #[cfg(windows)]
        let base = {
            let path = base.to_str().unwrap();
            Path::new(path.strip_prefix(r"\\?\").unwrap_or(path))
        };
        let root = base.join("client");
        fs::create_dir(&root).unwrap();
        let url = base.join("本地 空格 😀.git").to_str().unwrap().to_owned();
        let repo = Self {
            _temp: temp,
            root,
            git,
            url,
        };
        repo.run(&["init", "-q", "-b", "main"]);
        repo.run(&["commit", "--allow-empty", "-qm", "fixture"]);
        repo.run(&["clone", "--bare", "-q", "--", ".", &repo.url]);
        repo
    }

    fn run(&self, args: &[&str]) -> String {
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
            .current_dir(&self.root)
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .env("GIT_CONFIG_GLOBAL", self.root.join("empty"))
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

    fn at(&self, root: &Path, args: &[&str], stamp: Option<&str>) -> Result<Execution, Failure> {
        execute_checked(
            Invocation {
                root: root.to_owned(),
                executable: self.git.clone(),
                args: args.iter().copied().map(String::from).collect(),
                timeout_ms: 15000,
            },
            stamp,
            &AtomicBool::new(false),
        )
    }

    fn list(&self) -> (String, String) {
        let result = self.at(&self.root, LIST, None).unwrap();
        assert_eq!(result.exit_code, i32::from(result.stdout.is_empty()));
        assert!(result.stderr.is_empty());
        let stamp = result.retry_stamp.unwrap();
        assert_eq!(stamp.strip_prefix("remote:").unwrap().len(), 64);
        (String::from_utf8(result.stdout).unwrap(), stamp)
    }

    fn apply(&self, args: &[&str]) {
        let result = self.at(&self.root, args, Some(&self.list().1)).unwrap();
        assert_eq!(result.exit_code, 0, "{args:?} {:?}", result.diagnostic);
        assert!(result.stderr.is_empty() && result.stdout.is_empty());
    }

    fn fetch(&self) -> [&str; 5] {
        [
            "fetch",
            "--no-recurse-submodules",
            "--",
            "team/one",
            &self.url,
        ]
    }
}

#[test]
fn catalog_add_fetch_and_remove_preserve_other_remotes() {
    let repo = Repo::new();
    let (empty, first) = repo.list();
    assert!(empty.is_empty());
    repo.apply(&["remote", "add", "--", "team/one", &repo.url]);
    let (one, second) = repo.list();
    assert_ne!(first, second);
    assert_eq!(one, format!("remote.team/one.url\n{}\0", repo.url));
    repo.apply(&repo.fetch());
    let head = repo.run(&["rev-parse", "HEAD"]);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/team/one/main"]), head);
    repo.run(&["branch", "--set-upstream-to=team/one/main", "main"]);
    let slash = repo.url.replace('\\', "/").replace(' ', "%20");
    let file = format!("file://{}{slash}", if cfg!(windows) { "/" } else { "" });
    repo.apply(&["remote", "add", "--", "second", &file]);
    repo.run(&[
        "config",
        "remote.second.pushurl",
        "ssh://git@example.test/push",
    ]);
    // Even if pruning is configured, first fetch never drops a tracking ref.
    repo.run(&["config", "fetch.prune", "true"]);
    repo.run(&["update-ref", "refs/remotes/second/kept", &head]);
    repo.apply(&["fetch", "--no-recurse-submodules", "--", "second", &file]);
    let remaining =
        format!("remote.second.url\n{file}\0remote.second.pushurl\nssh://git@example.test/push\0");
    assert_eq!(repo.list().0, format!("{one}{remaining}"));
    repo.apply(REMOVE);
    assert_eq!(repo.list().0, remaining);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/second/kept"]), head);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/second/main"]), head);
    assert!(repo.run(&["for-each-ref", "refs/remotes/team"]).is_empty());
    assert!(repo
        .run(&["for-each-ref", "--format=%(upstream)", "refs/heads/main"])
        .is_empty());
}

#[test]
fn stale_or_unsafe_remote_settings_fail_closed() {
    let repo = Repo::new();
    let stale = repo.list().1;
    repo.apply(&["remote", "add", "--", "team/one", &repo.url]);
    let fetch = repo.fetch();
    for args in [REMOVE, &fetch] {
        assert_eq!(
            repo.at(&repo.root, args, Some(&stale)).err(),
            Some(Failure::WriteChanged)
        );
    }
    let fail = |args: &[&str]| {
        assert_eq!(
            repo.at(&repo.root, args, Some(&repo.list().1)).err(),
            Some(Failure::WriteChanged)
        );
    };
    let head = repo.run(&["rev-parse", "HEAD"]);
    repo.run(&["update-ref", "refs/remotes/team/one/main", &head]);
    let lock = repo.root.join(".git/config.lock");
    fs::write(&lock, "outside").unwrap();
    fail(REMOVE);
    fail(&fetch);
    assert_eq!(fs::read_to_string(&lock).unwrap(), "outside");
    fs::remove_file(lock).unwrap();
    fail(&[
        "fetch",
        "--no-recurse-submodules",
        "--",
        "team/one",
        repo.root.to_str().unwrap(),
    ]);
    repo.run(&["config", "url.file:///elsewhere.insteadOf", &repo.url]);
    fail(&fetch);
    repo.run(&["config", "--unset", "url.file:///elsewhere.insteadOf"]);
    repo.run(&["config", "remote.team/one.uploadpack", "unavailable"]);
    fail(&fetch);
    repo.run(&["config", "--unset", "remote.team/one.uploadpack"]);
    repo.run(&[
        "config",
        "remote.team/one.fetch",
        "+refs/heads/*:refs/remotes/other/*",
    ]);
    fail(&fetch);
    fail(REMOVE);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/team/one/main"]), head);
    assert_eq!(repo.run(&["remote"]), "team/one");
}

#[test]
fn linked_checkouts_do_not_share_removal_authority() {
    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "team/one", &repo.url]);
    let linked = repo.root.with_file_name("linked");
    repo.run(&[
        "worktree",
        "add",
        "--detach",
        "-q",
        linked.to_str().unwrap(),
    ]);
    let stamp = repo.at(&linked, LIST, None).unwrap().retry_stamp.unwrap();
    assert_ne!(repo.list().1, stamp);
    assert_eq!(
        repo.at(&repo.root, REMOVE, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    let impostor = repo.root.with_file_name("impostor");
    fs::create_dir(&impostor).unwrap();
    fs::copy(linked.join(".git"), impostor.join(".git")).unwrap();
    assert_eq!(
        repo.at(&impostor, LIST, None).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.at(&linked, REMOVE, Some(&stamp)).unwrap().exit_code, 0);
    assert!(repo.list().0.is_empty());
}

#[test]
fn malformed_remotes_do_not_reach_git() {
    let repo = Repo::new();
    let stamp = repo.list().1;
    let invalid = |args: &[&str]| {
        assert_eq!(
            repo.at(&repo.root, args, Some(&stamp)).err(),
            Some(Failure::Invalid),
            "{args:?}"
        );
    };
    let url = "https://example.test/repo";
    for name in [
        "-f",
        "",
        "bad..name",
        ".hidden",
        "end.",
        "a.lock",
        "line\nbreak",
        "x/y:z",
        "x *",
        "x\\y",
    ] {
        invalid(&["remote", "add", "--", name, url]);
    }
    for target in [
        "ext::helper",
        "http://example.test/r",
        "git://example.test/r",
        "file://example.test/r",
        "https://u:p@example.test/r",
        "ssh://u:p@example.test/r",
        "git@u@example.test:r",
        "https://example.test/r?value=x",
        "https://example.test/r#x",
        "https://example.test/r\n",
        "relative",
        repo.root.join(".git/config").to_str().unwrap(),
        repo.root.join("absent").to_str().unwrap(),
    ] {
        invalid(&["remote", "add", "--", "one", target]);
    }
    invalid(&["remote", "add", "one", url]);
    invalid(&["remote", "remove", "--", "one", "two"]);
    invalid(&["fetch", "--no-recurse-submodules", "--", "one"]);
    invalid(&["fetch", "--recurse-submodules", "--", "one", url]);
    invalid(&["config", "--local", "--list"]);
    assert_eq!(
        repo.at(&repo.root, &["remote", "add", "--", "one", url], None)
            .err(),
        Some(Failure::Invalid)
    );
    for (name, address) in [
        ("web", url),
        ("ssh", "ssh://git@example.test:2222/r"),
        ("scp", "git@example.test:team/r"),
    ] {
        repo.apply(&["remote", "add", "--", name, address]);
    }
}
