use super::*;

const MAIN: &str = "refs/heads/main:refs/heads/main";
const DEFAULT: &str = "--alula-default-push";

fn push_repo() -> Repo {
    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    repo.run(&["config", "branch.main.remote", "one"]);
    repo.run(&["config", "branch.main.merge", "refs/heads/main"]);
    repo.run(&["config", "push.followTags", "true"]);
    repo.run(&["config", "push.default", "simple"]);
    repo.run(&["commit", "-q", "--allow-empty", "-m", "advance"]);
    repo
}

impl Repo {
    fn push_stamp(&self, tags: bool) -> String {
        let mut stamp = format!(
            "{}\n{}\n{}",
            self.list().1,
            self.run(&["rev-parse", "HEAD"]),
            self.run(&["symbolic-ref", "HEAD"])
        );
        if tags {
            for tag in self
                .run(&[
                    "for-each-ref",
                    "--format=%(objectname) %(refname)",
                    "refs/tags",
                ])
                .lines()
            {
                stamp.push('\n');
                stamp.push_str(tag);
            }
        }
        stamp
    }

    fn push_to(&self, options: &[&str], name: &str, url: &str, mapping: Option<&str>) -> Execution {
        let mut args = vec!["push", "--porcelain", "--no-recurse-submodules"];
        args.extend(options);
        args.extend(["--", name, url]);
        args.extend(mapping);
        let tags = options.contains(&"--tags") || options.contains(&"--follow-tags");
        let out = self
            .at(&self.root, &args, Some(&self.push_stamp(tags)))
            .unwrap();
        assert!(out.stdout.is_empty() && out.stderr.is_empty() && out.retry_stamp.is_none());
        out
    }
}

#[test]
fn ordinary_push_targets_the_chosen_receiver_only() {
    let repo = push_repo();
    let backup = repo.root.with_file_name("backup.git");
    let backup = backup.to_str().unwrap();
    repo.run(&["clone", "--bare", "-q", "--", &repo.url, backup]);
    repo.apply(&["remote", "add", "--", "two", backup]);
    repo.run(&["tag", "-a", "v1", "-m", "reachable"]);
    repo.run(&["config", "branch.main.pushRemote", "two"]);
    let head = repo.run(&["rev-parse", "HEAD"]);
    let old = repo.run(&["rev-parse", "HEAD^"]);
    assert_eq!(
        repo.push_to(&[DEFAULT], "one", &repo.url, Some(MAIN))
            .exit_code,
        0
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        head
    );
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/one/main"]), head);
    assert_eq!(repo.run(&["--git-dir", backup, "rev-parse", "main"]), old);
    assert!(repo.run(&["--git-dir", &repo.url, "tag"]).is_empty());
    let mapping = "refs/heads/main:refs/heads/feature/one";
    repo.run(&[
        "config",
        "remote.two.push",
        "+refs/heads/main:refs/heads/unselected",
    ]);
    for _ in 0..2 {
        assert_eq!(repo.push_to(&[], "two", backup, Some(mapping)).exit_code, 0);
    }
    assert_eq!(
        repo.run(&["--git-dir", backup, "rev-parse", "feature/one"]),
        head
    );
    assert_eq!(repo.run(&["--git-dir", backup, "rev-parse", "main"]), old);
    assert!(repo
        .run(&[
            "--git-dir",
            backup,
            "for-each-ref",
            "refs/heads/unselected",
            "refs/tags"
        ])
        .is_empty());
    assert_eq!(repo.run(&["config", "branch.main.remote"]), "one");
}

#[test]
fn push_distinguishes_tags_and_follows_only_reachable_annotations() {
    let repo = push_repo();
    repo.run(&["tag", "-a", "reachable", "-m", "annotated"]);
    repo.run(&["tag", "light"]);
    let detached = repo.run(&["commit-tree", "HEAD^{tree}", "-m", "elsewhere"]);
    repo.run(&["tag", "-a", "other", "-m", "unrelated", &detached]);
    assert_eq!(
        repo.push_to(&["--follow-tags", DEFAULT], "one", &repo.url, Some(MAIN))
            .exit_code,
        0
    );
    assert_eq!(repo.run(&["--git-dir", &repo.url, "tag"]), "reachable");
    let published = repo.run(&["rev-parse", "HEAD"]);
    repo.run(&["commit", "--allow-empty", "-qm", "not selected"]);
    assert_eq!(
        repo.push_to(&["--tags", DEFAULT], "one", &repo.url, None)
            .exit_code,
        0
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        published
    );
    for tag in ["reachable", "light", "other"] {
        assert_eq!(
            repo.run(&["--git-dir", &repo.url, "rev-parse", tag]),
            repo.run(&["rev-parse", tag])
        );
    }
    repo.run(&["tag", "-f", "-a", "reachable", "-m", "replacement"]);
    let result = repo.push_to(&["--tags", DEFAULT], "one", &repo.url, None);
    assert_eq!(result.diagnostic, Some(Diagnostic::TagConflict));
    assert_ne!(result.exit_code, 0);
    assert_ne!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "reachable"]),
        repo.run(&["rev-parse", "reachable"])
    );
}

#[test]
fn push_refuses_unsafe_inputs_and_stale_receipts() {
    let repo = push_repo();
    let old = repo.run(&["rev-parse", "HEAD^"]);
    let stamp = repo.push_stamp(false);
    let args = [
        "push",
        "--porcelain",
        "--no-recurse-submodules",
        "--",
        "one",
        &repo.url,
        MAIN,
    ];
    assert_eq!(
        repo.at(&repo.root, &args, None).err(),
        Some(Failure::Invalid)
    );
    for invalid in [
        "+refs/heads/main:refs/heads/main",
        ":refs/heads/main",
        "refs/heads/main:",
        "refs/heads/main:refs/heads/*",
        "HEAD:refs/heads/main",
        "refs/heads/main:refs/tags/xx",
        "refs/heads/main:refs/notes/a",
        "refs/heads/main:refs/heads/-f",
        "refs/heads/main:refs/heads/x..y",
        "refs/heads/other:refs/heads/main",
    ] {
        let mut bad = args;
        bad[6] = invalid;
        assert_eq!(
            repo.at(&repo.root, &bad, Some(&stamp)).err(),
            Some(Failure::Invalid)
        );
    }
    for flag in [
        "-f",
        "--force",
        "--force-with-lease",
        "--prune",
        "--delete",
        "--all",
        "--mirror",
        "--set-upstream",
        "--no-verify",
        "--receive-pack=custom",
        "--tags",
    ] {
        let mut bad = args.to_vec();
        bad.insert(3, flag);
        assert_eq!(
            repo.at(&repo.root, &bad, Some(&stamp)).err(),
            Some(Failure::Invalid)
        );
    }
    repo.run(&["checkout", "-qb", "same"]);
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    repo.run(&["checkout", "-q", "main"]);
    repo.run(&["tag", "-a", "release", "-m", "old"]);
    let tags = repo.push_stamp(true);
    repo.run(&["tag", "-f", "-a", "release", "-m", "new"]);
    let mut with_tags = args.to_vec();
    with_tags.insert(3, "--follow-tags");
    assert_eq!(
        repo.at(&repo.root, &with_tags, Some(&tags)).err(),
        Some(Failure::WriteChanged)
    );
    repo.run(&["commit", "-qm", "advance", "--allow-empty"]);
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        old
    );
    assert!(repo.run(&["--git-dir", &repo.url, "tag"]).is_empty());
}

#[test]
fn push_rejections_preserve_local_and_remote_history() {
    let repo = push_repo();
    let head = repo.run(&["rev-parse", "HEAD"]);
    let other = repo.run(&[
        "--git-dir",
        &repo.url,
        "commit-tree",
        "HEAD^{tree}",
        "-p",
        "HEAD",
        "-m",
        "remote only",
    ]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "update-ref",
        "refs/heads/main",
        &other,
    ]);
    let rejected = repo.push_to(&[DEFAULT], "one", &repo.url, Some(MAIN));
    assert_eq!(rejected.diagnostic, Some(Diagnostic::NonFastForward));
    assert_ne!(rejected.exit_code, 0);
    let hook = Path::new(&repo.url).join("hooks/pre-receive");
    fs::create_dir_all(hook.parent().unwrap()).unwrap();
    fs::write(&hook, "#!/bin/sh\necho 'private fixture' >&2\nexit 1\n").unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&hook, fs::Permissions::from_mode(0o755)).unwrap();
    }
    let rejected = repo.push_to(
        &[],
        "one",
        &repo.url,
        Some("refs/heads/main:refs/heads/topic"),
    );
    assert_eq!(rejected.diagnostic, Some(Diagnostic::HookRejected));
    assert_ne!(rejected.exit_code, 0);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        other
    );
    assert!(repo
        .run(&["--git-dir", &repo.url, "for-each-ref", "refs/heads/topic"])
        .is_empty());
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), head);
}

#[test]
fn push_blocks_redirects_and_implicit_routing() {
    let repo = push_repo();
    let backup = repo.root.with_file_name("push target.git");
    let backup = backup.to_str().unwrap();
    repo.run(&["clone", "-q", "--bare", "--", &repo.url, backup]);
    let old = repo.run(&["rev-parse", "HEAD^"]);
    let stamp = repo.push_stamp(false);
    let args = [
        "push",
        "--porcelain",
        "--no-recurse-submodules",
        "--",
        "one",
        &repo.url,
        MAIN,
    ];
    let blocked = |url: &str| {
        let mut args = args;
        args[5] = url;
        assert_eq!(
            repo.at(&repo.root, &args, Some(&repo.push_stamp(false)))
                .err(),
            Some(Failure::WriteChanged)
        );
    };
    for (key, value) in [
        ("remote.one.mirror", "true"),
        ("remote.one.receivepack", "unavailable"),
        ("url.file:///unapproved.pushInsteadOf", &repo.url),
        ("url.file:///unapproved.insteadOf", &repo.url),
    ] {
        repo.run(&["config", key, value]);
        blocked(&repo.url);
        repo.run(&["config", "--unset", key]);
    }
    repo.run(&["config", "remote.one.pushurl", backup]);
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    blocked(&repo.url);
    repo.run(&["config", "--add", "remote.one.pushurl", &repo.url]);
    blocked(backup);
    repo.run(&["config", "--unset-all", "remote.one.pushurl"]);
    repo.run(&["config", "--add", "remote.one.url", backup]);
    blocked(&repo.url);
    repo.run(&["config", "remote.one.pushurl", backup]);
    assert_eq!(repo.push_to(&[], "one", backup, Some(MAIN)).exit_code, 0);
    assert_eq!(
        repo.run(&["--git-dir", backup, "rev-parse", "main"]),
        repo.run(&["rev-parse", "HEAD"])
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        old
    );
}

#[test]
fn push_resolves_branch_and_default_overrides() {
    let repo = push_repo();
    let backup = repo.root.with_file_name("second.git");
    let backup = backup.to_str().unwrap();
    repo.run(&["clone", "-q", "--bare", "--", &repo.url, backup]);
    repo.apply(&["remote", "add", "--", "two", backup]);
    let read = |key: &str| repo.at(&repo.root, &["config", "--get", key], None);
    assert_eq!(read("branch.main.pushRemote").unwrap().exit_code, 1);
    assert_eq!(read("user.email").err(), Some(Failure::Invalid));
    repo.run(&["config", "remote.pushDefault", "two"]);
    assert_eq!(read("remote.pushDefault").unwrap().stdout, b"two\n");
    repo.run(&["tag", "-a", "attached", "-m", "note"]);
    let follow = ["--follow-tags", DEFAULT];
    let bad = repo.push_to(&follow, "one", &repo.url, Some(MAIN));
    assert_eq!(bad.diagnostic, Some(Diagnostic::UnsupportedPushTarget));
    assert_ne!(bad.exit_code, 0);
    assert_eq!(
        repo.push_to(&follow, "two", backup, Some(MAIN)).exit_code,
        0
    );
    assert_eq!(repo.run(&["--git-dir", backup, "tag"]), "attached");
    assert!(repo.run(&["--git-dir", &repo.url, "tag"]).is_empty());
    repo.run(&["config", "branch.main.pushRemote", "one"]);
    assert_eq!(read("branch.main.pushRemote").unwrap().stdout, b"one\n");
    repo.run(&["tag", "light"]);
    assert_eq!(
        repo.push_to(&["--tags", DEFAULT], "one", &repo.url, None)
            .exit_code,
        0
    );
    assert_eq!(repo.run(&["--git-dir", backup, "tag"]), "attached");
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "light"]),
        repo.run(&["rev-parse", "HEAD"])
    );
    repo.run(&["config", "push.default", "matching"]);
    assert_eq!(
        repo.push_to(&follow, "one", &repo.url, Some(MAIN))
            .diagnostic,
        Some(Diagnostic::UnsupportedPushTarget)
    );
    repo.run(&["config", "branch.main.pushRemote", "bad:target"]);
    assert_eq!(read("branch.main.pushRemote").err(), Some(Failure::Invalid));
}
