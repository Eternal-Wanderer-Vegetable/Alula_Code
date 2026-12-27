use super::*;

const LEASE: &str = "--force-with-lease";
const INCLUDES: &str = "--force-if-includes";

fn force_repo() -> Repo {
    let repo = Repo::new();
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    repo.run(&["fetch", "-q", "one"]);
    repo.run(&["branch", "--set-upstream-to=one/main", "main"]);
    repo.run(&[
        "commit",
        "-q",
        "--allow-empty",
        "--amend",
        "-m",
        "rewritten",
    ]);
    repo
}

impl Repo {
    fn force_push(&self, flags: &[&str], proof: &str, dest: &str) -> Execution {
        let mapping = format!("refs/heads/main:refs/heads/{dest}");
        let mut args = vec!["push", "--porcelain", "--no-recurse-submodules"];
        args.extend(flags);
        args.extend(["--", "one", &self.url, &mapping]);
        let mut stamp = self.push_stamp(flags.contains(&"--follow-tags"));
        let after_branch = stamp
            .match_indices('\n')
            .nth(2)
            .map_or(stamp.len(), |(i, _)| i);
        stamp.insert_str(after_branch, &format!("\n{proof} one refs/heads/{dest}"));
        let out = self.at(&self.root, &args, Some(&stamp)).unwrap();
        assert!(out.stdout.is_empty() && out.stderr.is_empty() && out.retry_stamp.is_none());
        out
    }
}

#[test]
fn force_rewrite() {
    for flags in [&[LEASE, DEFAULT][..], &[LEASE, INCLUDES, DEFAULT][..]] {
        let repo = force_repo();
        let old = repo.run(&["rev-parse", "one/main"]);
        let head = repo.run(&["rev-parse", "HEAD"]);
        let mode = if flags.contains(&INCLUDES) {
            "includes"
        } else {
            "lease"
        };
        assert_ne!(head, old);
        let result = repo.force_push(flags, &format!("{mode}:{old}"), "main");
        assert_eq!(result.exit_code, 0, "{:?}", result.diagnostic);
        assert_eq!(
            repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
            head
        );
        assert_eq!(repo.run(&["rev-parse", "@{upstream}"]), head);
    }
}

#[test]
fn force_changed() {
    let repo = force_repo();
    let old = repo.run(&["rev-parse", "one/main"]);
    repo.run(&["clone", "-q", "--", &repo.url, "peer"]);
    repo.run(&[
        "-C",
        "peer",
        "commit",
        "-q",
        "--allow-empty",
        "-m",
        "peer only",
    ]);
    repo.run(&["-C", "peer", "push", "-q", "origin", "HEAD:refs/heads/main"]);
    let peer = repo.run(&["-C", "peer", "rev-parse", "HEAD"]);
    // Both server-side CAS and a local background fetch must preserve the
    // exact expectation selected before the second clone pushed.
    for _ in 0..2 {
        for (flags, mode) in [
            (&[LEASE][..], "lease"),
            (&[LEASE, INCLUDES][..], "includes"),
        ] {
            let result = repo.force_push(flags, &format!("{mode}:{old}"), "main");
            assert_eq!(result.diagnostic, Some(Diagnostic::LeaseRejected));
            assert_ne!(result.exit_code, 0);
            assert_eq!(
                repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
                peer
            );
        }
        repo.run(&["fetch", "-q", "one"]);
    }
    let rejected = repo.force_push(&[LEASE, INCLUDES], &format!("includes:{peer}"), "main");
    assert_eq!(rejected.diagnostic, Some(Diagnostic::IncludesRejected));
    assert_ne!(rejected.exit_code, 0);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        peer
    );
}

#[test]
fn force_untracked() {
    let repo = force_repo();
    let old = repo.run(&["rev-parse", "one/main"]);
    repo.run(&["update-ref", "-d", "refs/remotes/one/main"]);
    let rejected = repo.force_push(&[LEASE], "lease:", "main");
    assert_eq!(rejected.diagnostic, Some(Diagnostic::LeaseRejected));
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        old
    );
    let created = repo.force_push(&[LEASE, INCLUDES], "includes:", "new");
    assert_eq!(created.exit_code, 0, "{:?}", created.diagnostic);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "new"]),
        repo.run(&["rev-parse", "HEAD"])
    );
}

#[test]
fn force_fetched() {
    let repo = force_repo();
    let head = repo.run(&["rev-parse", "HEAD"]);
    let old = repo.run(&["rev-parse", "one/main"]);
    repo.run(&["--git-dir", &repo.url, "tag", "existing", &old]);
    repo.run(&["--git-dir", &repo.url, "branch", "other", &old]);
    repo.run(&["tag", "-a", "existing", "-m", "different"]);
    repo.run(&["tag", "-a", "reachable", "-m", "new"]);
    repo.run(&["tag", "light"]);
    let result = repo.force_push(&["--force", "--follow-tags", DEFAULT], "force", "main");
    assert_eq!(result.exit_code, 0, "{:?}", result.diagnostic);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        head
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "other"]),
        old
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "existing"]),
        old
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "tag"])
            .lines()
            .collect::<Vec<_>>(),
        ["existing", "reachable"]
    );
}

#[test]
fn force_invalid() {
    let repo = force_repo();
    let old = repo.run(&["rev-parse", "one/main"]);
    let stamp = repo.push_stamp(false);
    let attempt = |flags: &[&str], proof: &str| {
        let mut args = vec!["push", "--porcelain", "--no-recurse-submodules"];
        args.extend(flags);
        args.extend(["--", "one", &repo.url, MAIN]);
        repo.at(&repo.root, &args, Some(&format!("{stamp}\n{proof}")))
            .err()
    };
    for (flags, proof) in [
        (&["--force"][..], "force other refs/heads/main"),
        (&["--force"][..], "force one refs/heads/other"),
        (&["--force"][..], "lease: one refs/heads/main"),
        (&[LEASE][..], "force one refs/heads/main"),
        (&[LEASE][..], "includes: one refs/heads/main"),
        (&[LEASE, INCLUDES][..], "lease: one refs/heads/main"),
        (&[LEASE][..], "lease:deadbeef one refs/heads/main"),
        (
            &[LEASE][..],
            "lease:0000000000000000000000000000000000000000 one refs/heads/main",
        ),
        (&[INCLUDES][..], "includes: one refs/heads/main"),
        (
            &["--force", "--set-upstream"][..],
            "force one refs/heads/main",
        ),
        (&["--force", "--tags"][..], "force one refs/heads/main"),
    ] {
        assert_eq!(attempt(flags, proof), Some(Failure::Invalid));
    }
    repo.run(&["commit", "--allow-empty", "-qm", "unapproved"]);
    assert_eq!(
        attempt(&["--force"], "force one refs/heads/main"),
        Some(Failure::WriteChanged)
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        old
    );
}

#[test]
fn force_ancestry() {
    let repo = force_repo();
    let base = repo.run(&["rev-parse", "one/main"]);
    let peer = repo.run(&["commit-tree", "HEAD^{tree}", "-p", &base, "-m", "peer"]);
    repo.run(&["push", "-q", "one", &format!("{peer}:refs/heads/main")]);
    let proof = format!("includes:{peer}");
    let blocked = repo.force_push(&[LEASE, INCLUDES], &proof, "main");
    assert_eq!(blocked.diagnostic, Some(Diagnostic::IncludesRejected));
    // Only a descendant is recorded in the local branch reflog. The final
    // rewrite has no ancestry in common with the remote.
    let head = repo.run(&["rev-parse", "HEAD"]);
    let merged = repo.run(&[
        "commit-tree",
        "HEAD^{tree}",
        "-p",
        &peer,
        "-m",
        "integrated",
    ]);
    repo.run(&["update-ref", "refs/heads/main", &merged]);
    repo.run(&["update-ref", "refs/heads/main", &head]);
    assert_eq!(
        repo.force_push(&[LEASE, INCLUDES], &proof, "main")
            .exit_code,
        0
    );
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        head
    );
}

#[test]
fn force_native() {
    let repo = force_repo();
    let base = repo.run(&["rev-parse", "one/main"]);
    let peer = repo.run(&["commit-tree", "HEAD^{tree}", "-p", &base, "-m", "other"]);
    repo.run(&["push", "-q", "one", &format!("{peer}:refs/heads/main")]);
    // The two dry runs use the same Git and the same remote and local tips.
    // Supplying an explicit expectation suppresses native includes checking.
    let dry_run = |flag: &str| {
        Command::new(&repo.git)
            .args([
                "push",
                "--dry-run",
                "--porcelain",
                flag,
                INCLUDES,
                "--",
                "one",
                MAIN,
            ])
            .current_dir(&repo.root)
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .env("GIT_CONFIG_GLOBAL", repo.root.join("empty"))
            .env("GIT_ALLOW_PROTOCOL", "file")
            .env("LC_ALL", "C")
            .output()
            .unwrap()
    };
    let implicit = dry_run(LEASE);
    assert!(!implicit.status.success());
    assert!(String::from_utf8_lossy(&implicit.stdout).contains("remote ref updated since checkout"));
    let explicit = dry_run(&format!("{LEASE}=refs/heads/main:{peer}"));
    assert!(explicit.status.success());
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        peer
    );
}

#[test]
fn force_atomic() {
    let repo = force_repo();
    let old = repo.run(&["rev-parse", "one/main"]);
    let peer = repo.run(&[
        "--git-dir",
        &repo.url,
        "commit-tree",
        "HEAD^{tree}",
        "-p",
        "HEAD",
        "-m",
        "other",
    ]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "update-ref",
        "refs/heads/main",
        &peer,
    ]);
    repo.run(&["tag", "-a", "missing", "-m", "new"]);
    let result = repo.force_push(
        &[LEASE, "--follow-tags", DEFAULT],
        &format!("lease:{old}"),
        "main",
    );
    assert_eq!(result.diagnostic, Some(Diagnostic::LeaseRejected));
    assert!(repo.run(&["--git-dir", &repo.url, "tag"]).is_empty());
    repo.run(&[
        "--git-dir",
        &repo.url,
        "config",
        "receive.advertiseAtomic",
        "false",
    ]);
    let unsupported = repo.force_push(&["--force", "--follow-tags", DEFAULT], "force", "main");
    assert_eq!(
        unsupported.diagnostic,
        Some(Diagnostic::AtomicPushUnsupported)
    );
    assert!(repo.run(&["--git-dir", &repo.url, "tag"]).is_empty());
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        peer
    );
}

#[test]
fn force_denied() {
    let repo = force_repo();
    let old = repo.run(&["rev-parse", "one/main"]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "config",
        "receive.denyNonFastForwards",
        "true",
    ]);
    let denied = repo.force_push(&["--force", DEFAULT], "force", "main");
    assert_eq!(denied.diagnostic, Some(Diagnostic::PushRejected));
    assert_ne!(denied.exit_code, 0);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", "main"]),
        old
    );
}
