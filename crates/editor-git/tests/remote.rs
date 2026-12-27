use editor_git::{execute_checked, Diagnostic, Execution, Failure, Invocation};
#[path = "remote/delete_ref.rs"]
mod delete_ref;
#[path = "remote/pull.rs"]
mod pull;
#[path = "remote/push.rs"]
mod push;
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

#[test]
fn selective_fetch_and_pruning_preserve_other_refs_and_local_state() {
    let repo = Repo::new();
    let head = repo.run(&["rev-parse", "HEAD"]);
    let second = repo.root.with_file_name("second.git");
    let second = second.to_str().unwrap();
    repo.run(&["clone", "-q", "--bare", "--", ".", second]);
    for (name, url) in [("one", repo.url.as_str()), ("two", second)] {
        repo.run(&["--git-dir", url, "branch", "topic/sub", "main"]);
        repo.apply(&["remote", "add", "--", name, url]);
        repo.apply(&[
            "fetch",
            "--no-recurse-submodules",
            "--refmap=",
            "--",
            name,
            url,
        ]);
        assert_eq!(
            repo.run(&["rev-parse", &format!("refs/remotes/{name}/topic/sub")]),
            head
        );
    }
    fs::write(repo.root.join("f"), "index").unwrap();
    repo.run(&["add", "--", "f"]);
    fs::write(repo.root.join("f"), "working").unwrap();
    fs::write(repo.root.join("untracked"), "private").unwrap();
    let index = repo.run(&["ls-files", "--stage"]);
    let worktree = repo.run(&["status", "--porcelain"]);
    let tag = "local-tag";
    repo.run(&["tag", tag]);
    repo.run(&["config", "fetch.pruneTags", "true"]);
    repo.run(&["config", "fetch.prune", "true"]);
    let mut updated = Vec::new();
    for url in [repo.url.as_str(), second] {
        repo.run(&["--git-dir", url, "branch", "-D", "topic/sub"]);
        repo.run(&["--git-dir", url, "branch", "new", "main"]);
        let tip = repo.run(&[
            "--git-dir",
            url,
            "commit-tree",
            "HEAD^{tree}",
            "-p",
            "HEAD",
            "-m",
            &format!("advance {}", updated.len()),
        ]);
        repo.run(&["--git-dir", url, "update-ref", "refs/heads/main", &tip]);
        updated.push(tip);
    }
    let refs = || repo.run(&["for-each-ref", "--format=%(refname:short)", "refs/remotes"]);
    repo.apply(&[
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--prune",
        "--",
        "one",
        &repo.url,
        "refs/heads/new",
    ]);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/one/main"]), head);
    assert_eq!(
        refs().lines().collect::<Vec<_>>(),
        [
            "one/main",
            "one/new",
            "one/topic/sub",
            "two/main",
            "two/topic/sub"
        ]
    );
    repo.apply(&[
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "one",
        &repo.url,
    ]);
    assert_eq!(
        refs().lines().collect::<Vec<_>>(),
        ["one/main", "one/new", "two/main", "two/topic/sub"]
    );
    repo.run(&["config", "fetch.prune", "false"]);
    repo.apply(&[
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "two",
        second,
    ]);
    assert!(refs().contains("two/topic/sub"));
    repo.apply(&[
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--prune",
        "--",
        "two",
        second,
    ]);
    assert_eq!(
        refs().lines().collect::<Vec<_>>(),
        ["one/main", "one/new", "two/main", "two/new"]
    );
    assert_eq!(repo.run(&["rev-parse", tag]), head);
    assert_eq!(
        repo.run(&["rev-parse", "refs/remotes/one/main"]),
        updated[0]
    );
    assert_eq!(
        repo.run(&["rev-parse", "refs/remotes/two/main"]),
        updated[1]
    );
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), head);
    assert_eq!(repo.run(&["ls-files", "--stage"]), index);
    assert_eq!(repo.run(&["status", "--porcelain"]), worktree);
    assert_eq!(fs::read(repo.root.join("f")).unwrap(), b"working");
    assert_eq!(fs::read(repo.root.join("untracked")).unwrap(), b"private");
}

#[test]
fn fetch_honors_tags_and_reports_partial_failure() {
    let repo = Repo::new();
    let target = repo.run(&["rev-parse", "HEAD"]);
    repo.run(&["commit", "--allow-empty", "-qm", "client"]);
    let head = repo.run(&["rev-parse", "HEAD"]);
    let fetch = [
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "one",
        &repo.url,
    ];
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    repo.run(&["--git-dir", &repo.url, "tag", "auto", "main"]);
    repo.run(&["config", "remote.one.tagOpt", "--no-tags"]);
    repo.apply(&fetch);
    assert!(repo.run(&["tag", "-l"]).is_empty());
    repo.run(&["config", "--unset", "remote.one.tagOpt"]);
    repo.apply(&fetch);
    assert_eq!(repo.run(&["rev-parse", "auto"]), target);
    repo.run(&["tag", "shared"]);
    repo.run(&["--git-dir", &repo.url, "tag", "shared", "main"]);
    repo.run(&["--git-dir", &repo.url, "branch", "extra", "main"]);
    repo.run(&["config", "remote.one.tagOpt", "--tags"]);
    let result = repo.at(&repo.root, &fetch, Some(&repo.list().1)).unwrap();
    assert_ne!(result.exit_code, 0);
    assert_eq!(result.diagnostic, Some(Diagnostic::TagConflict));
    assert!(result.stderr.is_empty() && result.stdout.is_empty());
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/one/extra"]), target);
    assert_eq!(repo.run(&["rev-parse", "shared"]), head);
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), head);
}

#[test]
fn fetch_rejects_unsafe_arguments_and_reports_unreachable() {
    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    let stamp = repo.list().1;
    let fetch = [
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "one",
        &repo.url,
    ];
    let refused = |args: &[&str]| {
        assert_eq!(
            repo.at(&repo.root, args, Some(&stamp)).err(),
            Some(Failure::Invalid),
            "{args:?}"
        );
    };
    for branch in [
        "main",
        "refs/tags/v1",
        "refs/heads/-c",
        "refs/heads/a..b",
        "refs/heads/topic.",
        "refs/heads/x\n",
        "refs/heads/*",
        "refs/heads/foo:refs/heads/main",
        "refs/heads/b.lock",
    ] {
        let mut args = fetch.to_vec();
        args.push(branch);
        refused(&args);
    }
    for option in [
        "--force",
        "--refmap=+refs/heads/*:refs/heads/*",
        "--tags",
        "--prune-tags",
        "--recurse-submodules",
        "--all",
    ] {
        let mut args = fetch.to_vec();
        args.insert(3, option);
        refused(&args);
    }
    assert_eq!(
        repo.at(&repo.root, &fetch, None).err(),
        Some(Failure::Invalid)
    );
    let failure = |args: &[&str], diagnostic| {
        let result = repo.at(&repo.root, args, Some(&stamp)).unwrap();
        assert_ne!(result.exit_code, 0);
        assert_eq!(result.diagnostic, Some(diagnostic));
        assert!(result.stdout.is_empty() && result.stderr.is_empty());
    };
    let mut missing = fetch.to_vec();
    missing.push("refs/heads/missing");
    failure(&missing, Diagnostic::UnknownRevision);
    fs::rename(&repo.url, repo.root.with_file_name("offline.git")).unwrap();
    failure(&fetch, Diagnostic::CannotConnect);
    assert!(repo.run(&["for-each-ref", "refs/remotes"]).is_empty());
}

#[test]
fn fetch_cancellation_reaps_the_running_process() {
    use std::{
        sync::atomic::Ordering,
        thread,
        time::{Duration, Instant},
    };

    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "team/one", &repo.url]);
    let stamp = repo.list().1;
    // Let real Git publish the tracking ref, then hold the enclosing process
    // open. Cancellation must not be mistaken for an unmodified repository.
    let source = repo.root.join("slow.rs");
    let exe = source.with_extension(env::consts::EXE_EXTENSION);
    fs::write(
        repo.root.join(".git/executable"),
        repo.git.to_str().unwrap(),
    )
    .unwrap();
    fs::write(
        &source,
        r#"
        use std::{env, fs, process, thread, time};
        fn main() {
            let git = fs::read_to_string(".git/executable").unwrap();
            let args: Vec<_> = env::args().skip(1).collect();
            let status = process::Command::new(git).args(&args).status().unwrap();
            if args[0] == "fetch" && status.success() {
                fs::write(".git/published", "").unwrap();
                thread::sleep(time::Duration::from_secs(30));
            }
            process::exit(status.code().unwrap());
        }
    "#,
    )
    .unwrap();
    assert!(Command::new("rustc")
        .arg(source)
        .arg("-o")
        .arg(&exe)
        .status()
        .unwrap()
        .success());
    let request = Invocation {
        executable: exe,
        root: repo.root.clone(),
        args: [
            "fetch",
            "--no-recurse-submodules",
            "--refmap=",
            "--",
            "team/one",
            &repo.url,
        ]
        .map(str::to_owned)
        .into(),
        timeout_ms: 20000,
    };
    let cancel = AtomicBool::new(false);
    thread::scope(|s| {
        let job = s.spawn(|| execute_checked(request, Some(&stamp), &cancel));
        let deadline = Instant::now() + Duration::from_secs(12);
        while !repo.root.join(".git/published").is_file() {
            assert!(Instant::now() < deadline && !job.is_finished());
            thread::sleep(Duration::from_millis(10));
        }
        cancel.store(true, Ordering::Release);
        assert_eq!(job.join().unwrap().err(), Some(Failure::Cancelled));
    });
    assert!(!editor_process::ProcessSupervisor::global()
        .snapshot()
        .unwrap()
        .into_iter()
        .any(|p| p.workspace.map(PathBuf::from).as_ref() == Some(&repo.root)));
    assert_eq!(
        repo.run(&["rev-parse", "refs/remotes/team/one/main"]),
        repo.run(&["rev-parse", "HEAD"])
    );
}

#[test]
fn fetch_isolates_nested_remote_namespaces() {
    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "team/one", &repo.url]);
    repo.apply(&repo.fetch());
    repo.run(&["config", "remote.team.url", &repo.url]);
    repo.run(&[
        "config",
        "remote.team.fetch",
        "+refs/heads/*:refs/remotes/team/*",
    ]);
    let stamp = repo.list().1;
    let mut args = vec![
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--prune",
        "--",
        "team",
        &repo.url,
    ];
    let rejected = repo.at(&repo.root, &args, Some(&stamp)).err();
    assert_eq!(
        repo.run(&[
            "for-each-ref",
            "--format=%(refname)",
            "refs/remotes/team/one"
        ]),
        "refs/remotes/team/one/main"
    );
    assert_eq!(rejected, Some(Failure::WriteChanged));
    args.push("refs/heads/one/main");
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    args.pop();
    args.push("refs/heads/main");
    repo.apply(&args);
    assert_eq!(
        repo.run(&["rev-parse", "refs/remotes/team/one/main"]),
        repo.run(&["rev-parse", "HEAD"])
    );
}
