use editor_git::{execute_checked, Diagnostic, Execution, Failure, Invocation};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::AtomicBool,
};

fn clone_git(root: &Path, args: &[&str]) -> String {
    let out = Command::new("git")
        .current_dir(root)
        .args(args)
        .env("GIT_CONFIG_GLOBAL", root.join("empty"))
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .output()
        .unwrap();
    assert!(out.status.success(), "{args:?}");
    String::from_utf8(out.stdout).unwrap().trim_end().to_owned()
}

fn clone_fixture() -> (tempfile::TempDir, PathBuf, PathBuf) {
    let temp = tempfile::tempdir().unwrap();
    let base = temp.path().canonicalize().unwrap();
    #[cfg(windows)]
    let base = {
        let name = base.to_str().unwrap();
        Path::new(name.strip_prefix(r"\\?\").unwrap_or(name))
    };
    let root = base.join("destination 空");
    let src = base.join("source tree");
    fs::create_dir(&root).unwrap();
    fs::create_dir(&src).unwrap();
    clone_git(&src, &["init", "-b", "trunk"]);
    (temp, root, src)
}

fn clone_call(root: &Path, url: &str, name: &str, cancel: bool) -> Result<Execution, Failure> {
    let executable = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|dir| dir.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let result = execute_checked(
        Invocation {
            root: root.to_owned(),
            executable,
            args: ["clone", "--", url, name]
                .into_iter()
                .map(String::from)
                .collect(),
            timeout_ms: 15000,
        },
        None,
        &AtomicBool::new(cancel),
    )?;
    assert!(result.stdout.is_empty() && result.stderr.is_empty() && result.retry_stamp.is_none());
    assert_eq!(result.command, "clone");
    Ok(result)
}

#[test]
fn real_clone_preserves_origin_head_and_bytes() {
    let (_temp, root, src) = clone_fixture();
    let raw = src.to_str().unwrap().replace('\\', "/");
    let url = format!(
        "file:///{}",
        raw.trim_start_matches('/').replace(' ', "%20")
    );
    let first = clone_call(&root, &raw, "blank", false).unwrap();
    assert_eq!(first.exit_code, 0, "{:?}", first.diagnostic);
    assert!(clone_git(&root.join("blank"), &["for-each-ref"]).is_empty());
    let bytes = b"\0\xef\xbb\xbfhello\r\n\xff";
    fs::write(src.join("bytes.bin"), bytes).unwrap();
    clone_git(&src, &["add", "bytes.bin"]);
    clone_git(
        &src,
        &[
            "-c",
            "user.name=test",
            "-c",
            "user.email=a@example.org",
            "commit",
            "-m",
            "first",
        ],
    );
    for (source, leaf) in [(&raw, "native 😀"), (&url, "url path")] {
        let result = clone_call(&root, source, leaf, false).unwrap();
        assert_eq!(result.exit_code, 0, "{:?}", result.diagnostic);
        let dest = root.join(leaf);
        assert_eq!(
            Path::new(&clone_git(&dest, &["rev-parse", "--show-toplevel"])),
            dest
        );
        assert_eq!(clone_git(&dest, &["branch", "--show-current"]), "trunk");
        assert_eq!(clone_git(&dest, &["config", "remote.origin.url"]), *source);
        assert_eq!(
            clone_git(&dest, &["rev-parse", "HEAD"]),
            clone_git(&src, &["rev-parse", "HEAD"])
        );
        assert_eq!(fs::read(dest.join("bytes.bin")).unwrap(), bytes);
    }
    assert_eq!(fs::read_dir(&root).unwrap().count(), 3);
    // Optional live loopback leg, driven by git-16/clone_server.py with
    // an isolated Git configuration and a one-use test CA.
    if let Ok(port) = env::var("ALULA_TEST_CLONE_PORT") {
        let port: u16 = port.parse().unwrap();
        let source = format!("https://127.0.0.1:{port}/network.git");
        let result = clone_call(&root, &source, "network", false).unwrap();
        assert_eq!(result.exit_code, 0, "{:?}", result.diagnostic);
        let dest = root.join("network");
        assert_eq!(
            Path::new(&clone_git(&dest, &["rev-parse", "--show-toplevel"])),
            dest
        );
        assert_eq!(clone_git(&dest, &["branch", "--show-current"]), "primary");
        assert_eq!(clone_git(&dest, &["config", "remote.origin.url"]), source);
        assert_eq!(
            clone_git(&dest, &["rev-parse", "HEAD"]),
            env::var("ALULA_TEST_CLONE_OID").unwrap()
        );
        assert_eq!(
            fs::read(dest.join("data.bin")).unwrap(),
            b"\0\xffnetwork\r\n"
        );
        println!("loopback HTTPS verified root, primary, origin, HEAD and bytes");
    }
}

#[test]
fn rejects_unsafe_targets_and_cleans_only_private_output() {
    let (_temp, root, src) = clone_fixture();
    let raw = src.to_str().unwrap();
    for leaf in [
        ".",
        "..",
        ".GiT",
        "../sibling",
        "a/b",
        r"a\b",
        "CON.txt",
        "x.",
        "F:stream",
        "x ",
    ] {
        assert!(matches!(
            clone_call(&root, raw, leaf, false),
            Err(Failure::Invalid)
        ));
    }
    for url in [
        "https://user:SECRET@example.com/a.git",
        "--upload-pack=test",
        "ext::test",
        "file://host/foo",
    ] {
        assert!(matches!(
            clone_call(&root, url, "dest", false),
            Err(Failure::Invalid)
        ));
    }
    let dest = root.join("taken");
    fs::create_dir(&dest).unwrap();
    assert_eq!(
        clone_call(&root, raw, "taken", false).unwrap().diagnostic,
        Some(Diagnostic::CloneDestination)
    );
    fs::write(dest.join("keep"), "user").unwrap();
    assert_eq!(
        clone_call(&root, raw, "taken", false).unwrap().diagnostic,
        Some(Diagnostic::CloneDestination)
    );
    assert!(matches!(
        clone_call(&root, raw, "new", true),
        Err(Failure::Cancelled)
    ));
    assert_ne!(
        clone_call(&root, dest.to_str().unwrap(), "new", false)
            .unwrap()
            .exit_code,
        0
    );
    assert_eq!(fs::read(dest.join("keep")).unwrap(), b"user");
    assert_eq!(fs::read_dir(&root).unwrap().count(), 1);
}

#[cfg(unix)]
#[test]
fn readonly_clone_parent_is_preserved() {
    use std::os::unix::fs::PermissionsExt;
    let (_temp, root, src) = clone_fixture();
    let original = root.metadata().unwrap().permissions();
    fs::set_permissions(&root, fs::Permissions::from_mode(0o555)).unwrap();
    let reply = clone_call(&root, src.to_str().unwrap(), "new", false);
    fs::set_permissions(&root, original).unwrap();
    assert_eq!(reply.unwrap().diagnostic, Some(Diagnostic::Permission));
    assert_eq!(fs::read_dir(root).unwrap().count(), 0);
}

#[test]
fn clone_recursive_result() {
    use editor_git::{execute_with_progress, CloneProgress};
    use std::sync::Arc;
    let (_temp, root, source) = clone_fixture();
    let child = root.with_file_name("child");
    let leaf = root.with_file_name("leaf");
    let commit = |cwd: &Path| {
        clone_git(
            cwd,
            &[
                "-c",
                "user.name=test",
                "-c",
                "user.email=fixture@example.org",
                "commit",
                "--allow-empty",
                "-m",
                "test",
            ],
        );
        clone_git(cwd, &["rev-parse", "HEAD"])
    };
    for dir in [&child, &leaf] {
        fs::create_dir(dir).unwrap();
        clone_git(dir, &["init", "-b", "main"]);
    }
    fs::write(leaf.join("data"), "fixture").unwrap();
    clone_git(&leaf, &["add", "data"]);
    let leaf_id = commit(&leaf);
    let add = |parent: &Path, module: &Path| {
        // Match checkout and isolated readback even with system autocrlf.
        fs::write(parent.join(".gitattributes"), "* text=auto eol=lf\n").unwrap();
        clone_git(parent, &["add", ".gitattributes"]);
        clone_git(
            parent,
            &[
                "-c",
                "protocol.file.allow=always",
                "submodule",
                "add",
                "--",
                &module.to_str().unwrap().replace('\\', "/"),
                "sub",
            ],
        );
        commit(parent)
    };
    let child_id = add(&child, &leaf);
    let main_id = add(&source, &child);
    let url = source.to_str().unwrap();
    assert_eq!(clone_call(&root, url, "plain", false).unwrap().exit_code, 0);
    assert!(clone_git(&root.join("plain"), &["submodule", "status"])
        .starts_with(&format!("-{child_id}")));
    let run = |target: &str| {
        let executable = env::split_paths(&env::var_os("PATH").unwrap())
            .map(|d| d.join(if cfg!(windows) { "git.exe" } else { "git" }))
            .find(|p| p.is_absolute() && p.is_file())
            .unwrap();
        let progress = Arc::new(CloneProgress::default());
        let result = execute_with_progress(
            Invocation {
                root: root.clone(),
                executable,
                args: ["clone", "--recursive", "--", url, target]
                    .into_iter()
                    .map(String::from)
                    .collect(),
                timeout_ms: 30000,
            },
            None,
            &AtomicBool::new(false),
            None,
            None,
            false,
            Some(progress.clone()),
        )
        .unwrap();
        assert!(result.stdout.is_empty() && result.stderr.is_empty());
        assert_eq!(progress.snapshot(), ("submodules", None));
        result
    };
    let result = run("full");
    assert_eq!(result.exit_code, 0, "{:?}", result.diagnostic);
    for (dir, oid) in [
        ("full", main_id),
        ("full/sub", child_id),
        ("full/sub/sub", leaf_id),
    ] {
        assert_eq!(clone_git(&root.join(dir), &["rev-parse", "HEAD"]), oid);
        assert_eq!(
            clone_git(&root.join(dir), &["status", "--porcelain"]),
            "",
            "{dir}"
        );
    }
    assert_eq!(
        fs::read(root.join("full/sub/sub/data")).unwrap(),
        b"fixture"
    );
    fs::rename(&leaf, leaf.with_file_name("offline")).unwrap();
    assert_eq!(
        run("missing").diagnostic,
        Some(Diagnostic::CloneModulesFailed)
    );
    assert_eq!(fs::read_dir(&root).unwrap().count(), 2);
}
