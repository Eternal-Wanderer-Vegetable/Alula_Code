use super::*;

const BRANCH: &str = "refs/heads/same";
const TAG: &str = "refs/tags/same";

fn deletion_repo() -> Repo {
    let repo = Repo::new();
    repo.run(&["branch", "same"]);
    repo.run(&["tag", "-a", "same", "-m", "local"]);
    repo.run(&["--git-dir", &repo.url, "branch", "same"]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "tag",
        "-a",
        "same",
        "-m",
        "only remote",
        "main",
    ]);
    repo.apply(&["remote", "add", "--", "one", &repo.url]);
    repo.run(&["fetch", "-q", "--no-tags", "one"]);
    repo
}

impl Repo {
    fn list_refs(&self, kind: &str, url: &str) -> Result<String, Failure> {
        let out = self.at(
            &self.root,
            &["ls-remote", "--refs", kind, "--", "one", url],
            Some(&self.list().1),
        )?;
        assert_eq!(out.exit_code, 0, "{:?}", out.diagnostic);
        assert!(out.stderr.is_empty() && out.retry_stamp.is_none());
        Ok(String::from_utf8(out.stdout).unwrap())
    }

    fn delete_ref(&self, url: &str, reference: &str, id: &str) -> Result<Execution, Failure> {
        let args = [
            "push",
            "--porcelain",
            "--no-recurse-submodules",
            "--delete",
            "--",
            "one",
            url,
            reference,
        ];
        let stamp = format!("{}\ndelete one {reference} {id}", self.list().1);
        let out = self.at(&self.root, &args, Some(&stamp))?;
        assert!(out.stdout.is_empty() && out.stderr.is_empty() && out.retry_stamp.is_none());
        Ok(out)
    }
}

#[test]
fn deletion_selective() {
    let repo = deletion_repo();
    let sibling = repo.root.with_file_name("second.git");
    let sibling = sibling.to_str().unwrap();
    repo.run(&["clone", "--bare", "-q", "--", &repo.url, sibling]);
    repo.apply(&["remote", "add", "--", "two", sibling]);
    repo.run(&["fetch", "-q", "--no-tags", "two"]);
    repo.run(&["config", "push.followTags", "true"]);
    repo.run(&["tag", "-a", "excluded", "-m", "never send"]);
    let local = repo.run(&["for-each-ref", "refs/heads", "refs/tags"]);
    let untouched = repo.run(&["--git-dir", sibling, "for-each-ref"]);
    let tag = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let tip = repo.run(&["rev-parse", "refs/remotes/one/same"]);
    assert_ne!(tag, tip);
    assert_ne!(tag, repo.run(&["rev-parse", TAG]));
    assert_eq!(
        repo.list_refs("--tags", &repo.url).unwrap(),
        format!("{tag}\t{TAG}\n")
    );
    assert!(repo
        .list_refs("--heads", &repo.url)
        .unwrap()
        .contains(&format!("{tip}\t{BRANCH}\n")));
    assert_eq!(
        repo.delete_ref(&repo.url, BRANCH, &tip).unwrap().exit_code,
        0
    );
    assert!(repo
        .run(&["--git-dir", &repo.url, "for-each-ref", BRANCH])
        .is_empty());
    assert!(repo
        .run(&["for-each-ref", "refs/remotes/one/same"])
        .is_empty());
    assert_eq!(repo.run(&["rev-parse", "refs/remotes/two/same"]), tip);
    assert_eq!(repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]), tag);
    assert_eq!(repo.delete_ref(&repo.url, TAG, &tag).unwrap().exit_code, 0);
    assert!(repo.list_refs("--tags", &repo.url).unwrap().is_empty());
    assert_eq!(
        repo.run(&["for-each-ref", "refs/heads", "refs/tags"]),
        local
    );
    assert_eq!(repo.run(&["--git-dir", sibling, "for-each-ref"]), untouched);
}

#[test]
fn deletion_remote_only() {
    let repo = deletion_repo();
    let tag = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let peeled = repo.run(&["--git-dir", &repo.url, "rev-parse", "refs/tags/same^{}"]);
    let wrong = repo.delete_ref(&repo.url, TAG, &peeled).unwrap();
    assert_eq!(wrong.diagnostic, Some(Diagnostic::LeaseRejected));
    let object = repo
        .at(&repo.root, &["cat-file", "-e", &tag], None)
        .unwrap();
    assert_ne!(object.exit_code, 0);
    assert_eq!(repo.delete_ref(&repo.url, TAG, &tag).unwrap().exit_code, 0);
    let blob = repo.run(&[
        "--git-dir",
        &repo.url,
        "hash-object",
        "-w",
        "--",
        Path::new(&repo.url).join("HEAD").to_str().unwrap(),
    ]);
    repo.run(&["--git-dir", &repo.url, "tag", "data", &blob]);
    let loaded = repo.list_refs("--tags", &repo.url).unwrap();
    assert_eq!(loaded, format!("{blob}\trefs/tags/data\n"));
    assert_eq!(
        repo.delete_ref(&repo.url, "refs/tags/data", &blob)
            .unwrap()
            .exit_code,
        0
    );
    assert!(repo.list_refs("--tags", &repo.url).unwrap().is_empty());
}

#[test]
fn deletion_stale() {
    let repo = deletion_repo();
    let tip = repo.run(&["rev-parse", "one/same"]);
    let replacement = repo.run(&[
        "--git-dir",
        &repo.url,
        "commit-tree",
        "HEAD^{tree}",
        "-p",
        "HEAD",
        "-m",
        "other",
    ]);
    let tag = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    repo.run(&["--git-dir", &repo.url, "update-ref", BRANCH, &replacement]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "tag",
        "-f",
        "-a",
        "same",
        "-m",
        "replacement",
        "main",
    ]);
    for (reference, id) in [(TAG, &tag), (BRANCH, &tip)] {
        let changed = repo.delete_ref(&repo.url, reference, id).unwrap();
        assert_eq!(changed.diagnostic, Some(Diagnostic::LeaseRejected));
        assert_ne!(changed.exit_code, 0);
        assert_ne!(
            repo.run(&["--git-dir", &repo.url, "rev-parse", reference]),
            *id
        );
        repo.run(&["--git-dir", &repo.url, "update-ref", "-d", reference]);
        let missing = repo.delete_ref(&repo.url, reference, id).unwrap();
        assert_eq!(missing.diagnostic, Some(Diagnostic::LeaseRejected));
        assert_ne!(missing.exit_code, 0);
    }
    assert_eq!(repo.run(&["rev-parse", "one/same"]), tip);
}

#[test]
fn deletion_invalid() {
    let repo = deletion_repo();
    let tag = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let catalog = repo.list().1;
    let proof = format!("{catalog}\ndelete one {TAG} {tag}");
    let args = [
        "push",
        "--porcelain",
        "--no-recurse-submodules",
        "--delete",
        "--",
        "one",
        &repo.url,
        TAG,
    ];
    let submit = |args: &[&str], stamp: Option<&str>| repo.at(&repo.root, args, stamp).err();
    assert_eq!(submit(&args, None), Some(Failure::Invalid));
    for id in [
        "",
        "bad",
        "abcddcba",
        &"0".repeat(40),
        &tag.to_ascii_uppercase(),
    ] {
        assert_eq!(
            repo.delete_ref(&repo.url, TAG, id).err(),
            Some(Failure::Invalid)
        );
    }
    for name in [
        "same",
        "refs/notes/test",
        "refs/tags/*",
        "refs/heads/HEAD",
        "refs/tags/../same",
        "refs/heads/-f",
        ":refs/tags/same",
        "refs/tags/x:refs/tags/y",
    ] {
        assert_eq!(
            repo.delete_ref(&repo.url, name, &tag).err(),
            Some(Failure::Invalid)
        );
    }
    for opt in [
        "--force",
        "--prune",
        "--follow-tags",
        "--mirror",
        "--set-upstream",
    ] {
        let mut bad = args.to_vec();
        bad.insert(3, opt);
        assert_eq!(submit(&bad, Some(&proof)), Some(Failure::Invalid));
    }
    let mut extra = args.to_vec();
    extra.push(BRANCH);
    assert_eq!(submit(&extra, Some(&proof)), Some(Failure::Invalid));
    for receipt in [
        format!("{catalog}\ndelete two {TAG} {tag}"),
        format!("{catalog}\ndelete one {BRANCH} {tag}"),
    ] {
        assert_eq!(submit(&args, Some(&receipt)), Some(Failure::Invalid));
    }
    assert_eq!(
        submit(
            &["ls-remote", "--refs", "--tags", "--", "one", &repo.url],
            None
        ),
        Some(Failure::Invalid)
    );
    let cancelled = execute_checked(
        Invocation {
            executable: repo.git.clone(),
            root: repo.root.clone(),
            args: args.map(String::from).into(),
            timeout_ms: 12000,
        },
        Some(&proof),
        &AtomicBool::new(true),
    );
    assert_eq!(cancelled.err(), Some(Failure::Cancelled));
    repo.run(&["config", "remote.one.tagOpt", "--no-tags"]);
    assert_eq!(submit(&args, Some(&proof)), Some(Failure::WriteChanged));
    assert_eq!(repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]), tag);
}

#[test]
fn deletion_protected() {
    let repo = deletion_repo();
    let tip = repo.run(&["rev-parse", "one/same"]);
    let blocked = || {
        assert_eq!(
            repo.delete_ref(&repo.url, BRANCH, &tip).err(),
            Some(Failure::WriteChanged)
        )
    };
    repo.run(&["branch", "--set-upstream-to=one/same", "main"]);
    blocked();
    repo.run(&["branch", "--unset-upstream", "main"]);
    repo.run(&["commit", "--allow-empty", "-qm", "different"]);
    repo.run(&["update-ref", "refs/remotes/one/same", "HEAD"]);
    blocked();
    repo.run(&["update-ref", "-d", "refs/remotes/one/same"]);
    blocked();
    repo.run(&["symbolic-ref", "refs/remotes/one/same", "refs/heads/same"]);
    blocked();
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        tip
    );
    assert_eq!(repo.run(&["rev-parse", BRANCH]), tip);
}

#[test]
fn deletion_denied() {
    let repo = deletion_repo();
    let tip = repo.run(&["rev-parse", "one/same"]);
    repo.run(&[
        "--git-dir",
        &repo.url,
        "config",
        "receive.denyDeletes",
        "true",
    ]);
    let refused = repo.delete_ref(&repo.url, BRANCH, &tip).unwrap();
    assert_ne!(refused.exit_code, 0);
    assert_eq!(refused.diagnostic, Some(Diagnostic::PushRejected));
    assert_eq!(repo.run(&["rev-parse", "one/same"]), tip);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        tip
    );
    let hook = Path::new(&repo.url).join("hooks/pre-receive");
    fs::create_dir_all(hook.parent().unwrap()).unwrap();
    fs::write(&hook, "#!/bin/sh\necho 'private fixture' >&2\nexit 1\n").unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&hook, fs::Permissions::from_mode(0o755)).unwrap();
    }
    let id = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let refused = repo.delete_ref(&repo.url, TAG, &id).unwrap();
    assert_eq!(refused.diagnostic, Some(Diagnostic::HookRejected));
    assert_ne!(refused.exit_code, 0);
    assert_eq!(repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]), id);
}

#[test]
fn deletion_alternate() {
    let repo = deletion_repo();
    let backup = repo.root.with_file_name("different.git");
    let backup = backup.to_str().unwrap();
    repo.run(&["clone", "--bare", "-q", "--", &repo.url, backup]);
    let first = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let branch = repo.run(&["rev-parse", "one/same"]);
    repo.run(&[
        "--git-dir",
        backup,
        "tag",
        "-f",
        "-a",
        "same",
        "-m",
        "other",
        "main",
    ]);
    let second = repo.run(&["--git-dir", backup, "rev-parse", TAG]);
    assert_ne!(first, second);
    repo.run(&["config", "remote.one.pushurl", backup]);
    assert_eq!(
        repo.list_refs("--tags", &repo.url).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(
        repo.list_refs("--heads", backup).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(
        repo.delete_ref(backup, BRANCH, &branch).err(),
        Some(Failure::WriteChanged)
    );
    assert_eq!(repo.run(&["rev-parse", "one/same"]), branch);
    assert_eq!(
        repo.list_refs("--tags", backup).unwrap(),
        format!("{second}\t{TAG}\n")
    );
    assert_eq!(repo.delete_ref(backup, TAG, &second).unwrap().exit_code, 0);
    assert!(repo.list_refs("--tags", backup).unwrap().is_empty());
    assert_eq!(repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]), first);
    repo.run(&["config", "--add", "remote.one.pushurl", &repo.url]);
    assert_eq!(
        repo.delete_ref(&repo.url, TAG, &first).err(),
        Some(Failure::WriteChanged)
    );
}

#[test]
fn deletion_unsafe() {
    let repo = deletion_repo();
    let branch = repo.run(&["rev-parse", BRANCH]);
    let tag = repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]);
    let before = repo.run(&["for-each-ref"]);
    for (key, value) in [
        ("remote.one.mirror", "true"),
        ("remote.one.receivepack", "forbidden"),
        ("remote.one.uploadpack", "forbidden"),
        ("url.file:///unexpected.pushInsteadOf", &repo.url),
        ("url.file:///unexpected.insteadOf", &repo.url),
    ] {
        repo.run(&["config", key, value]);
        assert_eq!(
            repo.list_refs("--tags", &repo.url).err(),
            Some(Failure::WriteChanged)
        );
        assert_eq!(
            repo.delete_ref(&repo.url, TAG, &tag).err(),
            Some(Failure::WriteChanged)
        );
        repo.run(&["config", "--unset", key]);
    }
    for mapping in [
        "+refs/tags/*:refs/tags/*",
        "+refs/heads/*:refs/heads/*",
        "+refs/heads/*:refs/remotes/one/wrong/*",
    ] {
        repo.run(&["config", "remote.one.fetch", mapping]);
        assert_eq!(
            repo.delete_ref(&repo.url, TAG, &tag).err(),
            Some(Failure::WriteChanged)
        );
        assert_eq!(
            repo.delete_ref(&repo.url, BRANCH, &branch).err(),
            Some(Failure::WriteChanged)
        );
    }
    assert_eq!(repo.run(&["for-each-ref"]), before);
    assert_eq!(
        repo.run(&["--git-dir", &repo.url, "rev-parse", BRANCH]),
        branch
    );
    assert_eq!(repo.run(&["--git-dir", &repo.url, "rev-parse", TAG]), tag);
}
