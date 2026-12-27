use super::*;

fn pull_repo() -> Repo {
    let repo = Repo::new();
    for (key, value) in [
        ("user.name", "Fixture"),
        ("user.email", "fixture@example.invalid"),
        ("commit.gpgSign", "false"),
        ("pull.rebase", "false"),
        ("pull.ff", "true"),
        ("core.autocrlf", "false"),
    ] {
        repo.run(&["config", key, value]);
    }
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    let peer = repo.root.with_file_name("peer");
    repo.run(&["clone", "-q", "--", &repo.url, peer.to_str().unwrap()]);
    repo
}

impl Repo {
    fn pull_stamp(&self) -> String {
        format!(
            "{}\n{}\n{}",
            self.list().1,
            self.run(&["rev-parse", "HEAD"]),
            self.run(&["symbolic-ref", "HEAD"])
        )
    }

    fn advance_remote(&self, text: &str) -> String {
        let peer = self.root.with_file_name("peer");
        fs::write(peer.join("doc"), text).unwrap();
        let peer = peer.to_str().unwrap();
        self.run(&["-C", peer, "add", "doc"]);
        self.run(&["-C", peer, "commit", "-qm", "peer"]);
        self.run(&[
            "--git-dir",
            &self.url,
            "fetch",
            "-q",
            "--",
            peer,
            "refs/heads/main:refs/heads/main",
        ]);
        self.run(&["-C", peer, "rev-parse", "HEAD"])
    }

    fn integrate(&self, flags: &[&str]) -> Execution {
        let mut args = vec!["pull", "--no-edit", "--no-recurse-submodules"];
        args.extend(flags);
        args.extend(["--", "one", &self.url, "refs/heads/main"]);
        let out = self
            .at(&self.root, &args, Some(&self.pull_stamp()))
            .unwrap();
        assert!(out.stderr.is_empty());
        if out.diagnostic != Some(Diagnostic::TagConflict) {
            assert!(out.stdout.is_empty() && out.retry_stamp.is_none());
        }
        out
    }
}

#[test]
fn pull_checks_head_branch_dirty_status_and_target() {
    let repo = pull_repo();
    let stamp = repo.pull_stamp();
    let old = repo.run(&["rev-parse", "HEAD"]);
    let target = repo.advance_remote("remote");
    let args = [
        "pull",
        "--no-edit",
        "--no-recurse-submodules",
        "--",
        "one",
        &repo.url,
        "refs/heads/main",
    ];
    assert_eq!(
        repo.at(&repo.root, &args, None).err(),
        Some(Failure::Invalid)
    );
    for invalid in [
        "main",
        "HEAD",
        "refs/tags/v1",
        "refs/heads/*",
        "refs/heads/main:refs/heads/other",
        "refs/heads/a..b",
    ] {
        let mut bad = args;
        bad[6] = invalid;
        assert_eq!(
            repo.at(&repo.root, &bad, Some(&stamp)).err(),
            Some(Failure::Invalid)
        );
    }
    for flag in [
        "--recurse-submodules",
        "--force",
        "--prune",
        "--prune-tags",
        "--upload-pack=custom",
        "--no-rebase",
    ] {
        let mut bad = args.to_vec();
        bad.insert(3, flag);
        assert_eq!(
            repo.at(&repo.root, &bad, Some(&stamp)).err(),
            Some(Failure::Invalid)
        );
    }
    repo.run(&["checkout", "-qb", "alias"]);
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    repo.run(&["checkout", "-q", "main"]);
    fs::write(repo.root.join("doc"), "private").unwrap();
    let dirty = repo.integrate(&[]);
    assert_ne!(dirty.exit_code, 0);
    assert_eq!(dirty.diagnostic, Some(Diagnostic::DirtyWorkTree));
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), old);
    assert_eq!(fs::read(repo.root.join("doc")).unwrap(), b"private");
    fs::remove_file(repo.root.join("doc")).unwrap();
    assert_eq!(repo.integrate(&[]).exit_code, 0);
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), target);
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/one/main"]), target);
    fs::write(repo.root.join("doc"), "changed").unwrap();
    assert_eq!(
        repo.integrate(&["-r"]).diagnostic,
        Some(Diagnostic::DirtyWorkTree)
    );
    assert_eq!(fs::read(repo.root.join("doc")).unwrap(), b"changed");
    assert_eq!(
        repo.at(&repo.root, &args, Some(&stamp)).err(),
        Some(Failure::WriteChanged)
    );
    fs::rename(&repo.url, repo.root.with_file_name("offline.git")).unwrap();
    assert_eq!(
        repo.integrate(&[]).diagnostic,
        Some(Diagnostic::CannotConnect)
    );
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), target);
}

#[test]
fn pull_rebase_conflict_can_be_aborted() {
    let repo = pull_repo();
    repo.advance_remote("base");
    assert_eq!(repo.integrate(&[]).exit_code, 0);
    fs::write(repo.root.join("doc"), "ours").unwrap();
    repo.run(&["commit", "-qam", "ours"]);
    let ours = repo.run(&["rev-parse", "HEAD"]);
    let theirs = repo.advance_remote("theirs");
    for (flags, operation, operation_head) in
        [(&["-r"][..], "rebase", &ours), (&[][..], "merge", &theirs)]
    {
        let result = repo.integrate(flags);
        assert_ne!(result.exit_code, 0);
        assert_eq!(result.diagnostic, Some(Diagnostic::Conflict));
        assert!(!repo.run(&["ls-files", "-u"]).is_empty());
        let abort = repo
            .at(&repo.root, &[operation, "--abort"], Some(operation_head))
            .unwrap();
        assert_eq!(abort.exit_code, 0);
        assert_eq!(repo.run(&["rev-parse", "HEAD"]), ours);
        assert_eq!(fs::read(repo.root.join("doc")).unwrap(), b"ours");
    }
}

#[test]
fn pull_autostash_keeps_uncommitted_work() {
    let repo = pull_repo();
    fs::write(repo.root.join("local"), "initial").unwrap();
    repo.run(&["add", "local"]);
    repo.run(&["commit", "-qm", "diverge"]);
    let ours = repo.run(&["rev-parse", "HEAD"]);
    let theirs = repo.advance_remote("base");
    fs::write(repo.root.join("local"), "uncommitted").unwrap();
    assert_eq!(repo.integrate(&["--autostash"]).exit_code, 0);
    assert_eq!(repo.run(&["rev-parse", "HEAD^1"]), ours);
    assert_eq!(repo.run(&["rev-parse", "HEAD^2"]), theirs);
    assert_eq!(fs::read(repo.root.join("local")).unwrap(), b"uncommitted");
    fs::write(repo.root.join("doc"), "my edits").unwrap();
    let next = repo.advance_remote("upstream edits");
    let result = repo.integrate(&["--autostash"]);
    assert_eq!(result.diagnostic, Some(Diagnostic::Conflict));
    assert_eq!(repo.run(&["rev-parse", "HEAD^2"]), next);
    assert!(!repo.run(&["ls-files", "-u"]).is_empty());
    assert_eq!(repo.run(&["show", "refs/stash:doc"]), "my edits");
}

#[test]
fn pull_tag_override_is_exact_and_fresh() {
    let repo = pull_repo();
    let old = repo.run(&["rev-parse", "HEAD"]);
    let tip = repo.advance_remote("change");
    for tag in ["a", "b"] {
        repo.run(&["tag", tag]);
        repo.run(&["--git-dir", &repo.url, "tag", tag, "main"]);
    }
    repo.run(&["tag", "keep"]);
    let blocked = repo.integrate(&["--tags"]);
    assert_eq!(blocked.diagnostic, Some(Diagnostic::TagConflict));
    assert_eq!(blocked.stdout, b"a\0b\0");
    assert_eq!(repo.run(&["rev-parse", "a"]), old);
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), old);
    let stamp = blocked.retry_stamp.unwrap();
    let replace = [
        "fetch",
        "--no-recurse-submodules",
        "--force",
        "--",
        "one",
        &repo.url,
        "refs/tags/a",
        "refs/tags/b",
    ];
    let run = |args: &[&str]| repo.at(&repo.root, args, Some(&stamp));
    assert_eq!(run(&replace[..7]).err(), Some(Failure::WriteChanged));
    let mut other = replace;
    other[7] = "refs/tags/keep";
    assert_eq!(run(&other).err(), Some(Failure::WriteChanged));
    other[7] = "refs/heads/main";
    assert_eq!(run(&other).err(), Some(Failure::Invalid));
    repo.run(&["tag", "-f", "a", &tip]);
    assert_eq!(run(&replace).err(), Some(Failure::WriteChanged));
    repo.run(&["tag", "-f", "a", &old]);
    let out = run(&replace).unwrap();
    assert_eq!(out.exit_code, 0);
    assert!(out.stdout.is_empty() && out.stderr.is_empty());
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), old);
    assert_eq!(repo.run(&["rev-parse", "a"]), tip);
    assert_eq!(repo.run(&["rev-parse", "b"]), tip);
    assert_eq!(repo.run(&["rev-parse", "keep"]), old);
    for tag in ["a", "b"] {
        repo.run(&["tag", "-f", tag, &old]);
    }
    assert_eq!(run(&replace).err(), Some(Failure::WriteChanged));
    assert_eq!(repo.integrate(&[]).exit_code, 0);
    assert_eq!(repo.run(&["rev-parse", "a"]), old);
}

#[test]
fn before_checkout_only_fast_forwards_the_unchecked_branch() {
    let repo = pull_repo();
    let old = repo.run(&["rev-parse", "HEAD"]);
    let tip = repo.advance_remote("remote");
    repo.run(&["branch", "topic"]);
    repo.run(&["config", "branch.topic.remote", "one"]);
    repo.run(&["config", "branch.topic.merge", "refs/heads/main"]);
    let spec = [
        "fetch",
        "--no-recurse-submodules",
        "--refmap=",
        "--",
        "one",
        &repo.url,
        "refs/heads/main:refs/heads/topic",
    ];
    let advance = |id: &str| {
        repo.at(
            &repo.root,
            &spec,
            Some(&format!("{}\n{id}", repo.pull_stamp())),
        )
    };
    assert_eq!(advance(&tip).err(), Some(Failure::WriteChanged));
    let linked = repo.root.with_file_name("linked");
    repo.run(&["worktree", "add", "-q", linked.to_str().unwrap(), "topic"]);
    assert_eq!(advance(&old).err(), Some(Failure::WriteChanged));
    repo.run(&["worktree", "remove", linked.to_str().unwrap()]);
    assert_eq!(advance(&old).unwrap().exit_code, 0);
    assert_eq!(repo.run(&["rev-parse", "topic"]), tip);
    assert_eq!(repo.run(&["rev-parse", "HEAD"]), old);
    let local = repo.run(&["commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "local"]);
    repo.run(&["update-ref", "refs/heads/topic", &local]);
    assert_ne!(advance(&local).unwrap().exit_code, 0);
    assert_eq!(repo.run(&["rev-parse", "topic"]), local);
    assert!(repo.run(&["status", "--porcelain"]).is_empty());
}
