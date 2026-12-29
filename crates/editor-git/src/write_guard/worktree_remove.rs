//! A removal receipt is valid for one linked checkout and one force mode.
//! Only Git removes files. Never emulate removal or retry a forced operation.
use super::{field, file, line, single_file};
use crate::{execute, scan::physical, Failure, Invocation};
use sha2::{Digest, Sha256};
use std::{
    io::ErrorKind,
    path::{Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

pub(crate) const STATUS: [&str; 7] = [
    "status",
    "--porcelain=v1",
    "-z",
    "--untracked-files=all",
    "--ignored=matching",
    "--no-renames",
    "--ignore-submodules=none",
];

pub(crate) fn target<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a Path> {
    let (path, prefix) = match args {
        [op, remove, sep, path] if op == "worktree" && remove == "remove" && sep == "--" => {
            (path, "worktree-clean:")
        }
        [op, remove, force, sep, path]
            if op == "worktree" && remove == "remove" && force == "--force" && sep == "--" =>
        {
            (path, "worktree-dirty:")
        }
        _ => return None,
    };
    let id = expected?.strip_prefix(prefix)?;
    (id.len() == 64
        && id
            .bytes()
            .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        && path.len() <= 32768
        && !path.chars().any(char::is_control)
        && Path::new(path).is_absolute())
    .then_some(Path::new(path))
}

// A copied gitfile is not membership. Check both directions on disk, and
// only accept a direct child of the primary repository's worktrees directory.
fn registration(root: &Path) -> Option<PathBuf> {
    const BUSY: [&str; 10] = [
        "locked",
        "index.lock",
        "HEAD.lock",
        "MERGE_HEAD",
        "CHERRY_PICK_HEAD",
        "REVERT_HEAD",
        "rebase-merge",
        "rebase-apply",
        "sequencer",
        "BISECT_START",
    ];
    const OVERRIDES: [&str; 4] = [
        "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES",
        "GIT_SHALLOW_FILE",
        "GIT_REPLACE_REF_BASE",
    ];
    let marker = root.join(".git");
    let admin = physical(&root.join(line(&marker)?.strip_prefix("gitdir: ")?))?;
    let worktrees = admin.parent()?;
    let common = worktrees.parent()?;
    if physical(root)? != root
        || worktrees.file_name()? != "worktrees"
        || common.file_name()? != ".git"
        || common.starts_with(root)
        || root.starts_with(common)
        || physical(&admin.join(line(&admin.join("commondir"))?))? != common
        || physical(&admin.join(line(&admin.join("gitdir"))?))? != marker
        || BUSY
            .iter()
            .any(|name| !matches!(admin.join(name).symlink_metadata(), Err(e) if e.kind() == ErrorKind::NotFound))
        || OVERRIDES
            .iter().any(|name| std::env::var_os(name).is_some())
    {
        return None;
    }
    Some(admin)
}

pub(crate) fn recheck(
    request: &Invocation,
    target: &Path,
    cancelled: &AtomicBool,
) -> Result<String, Failure> {
    let owner = physical(&request.root)
        .ok_or(Failure::WriteChanged)?
        .join(".git");
    let admin = registration(target).ok_or(Failure::WriteChanged)?;
    if admin.parent() != Some(&owner.join("worktrees")) {
        return Err(Failure::WriteChanged);
    }
    let receipt = execute(
        Invocation {
            executable: request.executable.clone(),
            root: target.to_owned(),
            args: STATUS.map(String::from).into(),
            timeout_ms: request.timeout_ms.min(5000),
        },
        cancelled,
    )?
    .retry_stamp
    .ok_or(Failure::WriteChanged)?;
    if registration(target).as_ref() != Some(&admin) {
        return Err(Failure::WriteChanged);
    }
    Ok(receipt)
}

// Status omits clean paths and can collapse a nested repository to one
// directory. Check for links and nested markers without traversing either.
fn check_entries(root: &Path, cancelled: &AtomicBool) -> Option<()> {
    let mut dirs = vec![root.to_owned()];
    let mut remaining = 65_536usize;
    while let Some(dir) = dirs.pop() {
        for entry in dir.read_dir().ok()? {
            remaining = remaining.checked_sub(1)?;
            let entry = entry.ok()?;
            let meta = entry.metadata().ok()?;
            #[cfg(windows)]
            {
                use std::os::windows::fs::MetadataExt;
                if meta.file_attributes() & 0x400 != 0 {
                    return None;
                }
            }
            if cancelled.load(Ordering::Acquire)
                || (!meta.is_file() && !meta.is_dir())
                || (dir != root && entry.file_name().eq_ignore_ascii_case(".git"))
                || (entry.file_name().eq_ignore_ascii_case("HEAD")
                    && dir.join("objects").is_dir()
                    && dir.join("refs").is_dir())
            {
                return None;
            }
            if meta.is_dir() {
                dirs.push(entry.path());
            }
        }
    }
    Some(())
}

pub(crate) fn receipt(
    request: &Invocation,
    status: &[u8],
    cancelled: &AtomicBool,
) -> Option<String> {
    let root = &request.root;
    let admin = registration(root)?;
    let mut hash = Sha256::new();
    for path in [root, &admin, &request.executable] {
        field(&mut hash, path.to_str()?.as_bytes());
    }
    // Recreating a checkout at the same path and commit invalidates consent.
    for path in [root, &admin] {
        let metadata = path.symlink_metadata().ok()?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            hash.update(metadata.dev().to_le_bytes());
            hash.update(metadata.ino().to_le_bytes());
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt;
            hash.update(metadata.creation_time().to_le_bytes());
        }
    }
    field(&mut hash, status);
    let head = line(&admin.join("HEAD"))?;
    field(&mut hash, head.as_bytes());
    let query = |args: &[&str]| {
        let output = execute(
            Invocation {
                executable: request.executable.clone(),
                root: root.clone(),
                args: args.iter().copied().map(String::from).collect(),
                timeout_ms: request.timeout_ms.min(5000),
            },
            cancelled,
        )
        .ok()?;
        (output.exit_code == 0 && output.stderr.is_empty()).then_some(output.stdout)
    };
    field(&mut hash, &query(&["rev-parse", "--verify", "HEAD"])?);
    // Reject hidden changes (assume-unchanged / skip-worktree), unresolved
    // stages, symlinks and gitlinks even if the status output is empty.
    let staged = query(&super::STAGED)?;
    for record in staged.split(|&b| b == 0).filter(|s| !s.is_empty()) {
        if !record.starts_with(b"H 100") {
            return None;
        }
    }
    field(&mut hash, &staged);
    check_entries(root, cancelled)?;
    let mut remaining = 64 * 1024 * 1024u64;
    for (index, item) in status.split_inclusive(|&b| b == 0).enumerate() {
        let item = item.strip_suffix(&[0])?;
        let code = item.get(..2)?;
        let name = std::str::from_utf8(item.get(3..)?).ok()?;
        if index >= 4096
            || item[2] != b' '
            || !matches!(
                code,
                b" M"
                    | b" D"
                    | b"M "
                    | b"MM"
                    | b"MD"
                    | b"A "
                    | b"AM"
                    | b"AD"
                    | b"D "
                    | b"??"
                    | b" A"
            )
            || name.ends_with('/')
            || !single_file(root, name)
        {
            return None;
        }
        let path = root.join(name);
        if let Ok(meta) = path.symlink_metadata() {
            remaining = remaining.checked_sub(meta.len())?;
        }
        if !file(&mut hash, &path, cancelled)? && !code.contains(&b'D') {
            return None;
        }
    }
    let mode = if status.is_empty() { "clean" } else { "dirty" };
    Some(format!(
        "worktree-{mode}:{}",
        super::digest_hex(hash.finalize())
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::execute_checked;
    use std::{fs, process::Command};

    #[test]
    fn removal_needs_exact_force_mode_and_an_absolute_path() {
        let path = std::env::temp_dir();
        let path = path.to_str().unwrap();
        let clean = format!("worktree-clean:{}", "c".repeat(64));
        let dirty = format!("worktree-dirty:{}", "d".repeat(64));
        let valid = |args: &[&str], stamp: Option<&str>| {
            target(
                &args.iter().copied().map(String::from).collect::<Vec<_>>(),
                stamp,
            )
            .is_some()
        };
        let plain = ["worktree", "remove", "--", path];
        let force = ["worktree", "remove", "--force", "--", path];
        assert!(valid(&plain, Some(&clean)));
        assert!(valid(&force, Some(&dirty)));
        assert!(!valid(&plain, None));
        assert!(!valid(&plain, Some(&dirty)));
        assert!(!valid(&force, Some(&clean)));
        assert!(!valid(
            &["worktree", "remove", "--", "sibling"],
            Some(&clean)
        ));
        assert!(!valid(
            &["worktree", "remove", "--force", "--force", "--", path],
            Some(&dirty)
        ));
    }

    #[test]
    fn removal_rechecks_membership_locks_branch_index_and_working_bytes() {
        let Some(executable) = crate::system_paths()
            .into_iter()
            .find(|path| path.is_file())
        else {
            return;
        };
        let tmp = tempfile::tempdir().unwrap();
        let base = physical(tmp.path()).unwrap();
        let main = base.join("main");
        let linked = base.join("中文 😀");
        let other = base.join("other");
        let path = linked.to_str().unwrap();
        let git = |cwd: &Path, args: &[&str]| {
            let mut command = Command::new(&executable);
            for (key, _) in std::env::vars_os() {
                if key
                    .to_string_lossy()
                    .to_ascii_uppercase()
                    .starts_with("GIT_")
                {
                    command.env_remove(key);
                }
            }
            let out = command
                .current_dir(cwd)
                .env("GIT_CONFIG_NOSYSTEM", "1")
                .env("GIT_CONFIG_GLOBAL", base.join("config"))
                .args([
                    "-c",
                    "user.name=Test",
                    "-c",
                    "user.email=test@example.invalid",
                    "-c",
                    "commit.gpgsign=false",
                    "-c",
                    "core.hooksPath=disabled-hooks",
                ])
                .args(args)
                .output()
                .unwrap();
            assert!(
                out.status.success(),
                "{args:?}: {}",
                String::from_utf8_lossy(&out.stderr)
            );
        };
        let run = |cwd: &Path, args: &[&str], expected: Option<&str>| {
            execute_checked(
                Invocation {
                    executable: executable.clone(),
                    root: cwd.to_owned(),
                    args: args.iter().copied().map(String::from).collect(),
                    timeout_ms: 5000,
                },
                expected,
                &AtomicBool::new(false),
            )
        };
        let inspect = || run(&linked, &STATUS, None).unwrap().retry_stamp;
        git(&base, &["init", "-q", "main"]);
        git(&base, &["init", "-q", "other"]);
        git(&main, &["config", "core.autocrlf", "false"]);
        fs::write(main.join("test"), "one\n").unwrap();
        fs::write(main.join(".gitignore"), "*.skip\n").unwrap();
        git(&main, &["add", "."]);
        git(&main, &["commit", "-qm", "fixture"]);
        git(&main, &["worktree", "add", "-qb", "feature", path]);
        let clean = inspect().unwrap();
        let remove = ["worktree", "remove", "--", path];
        let force = ["worktree", "remove", "--force", "--", path];
        assert!(run(&main, &STATUS, None).unwrap().retry_stamp.is_none());
        assert_eq!(
            run(&other, &remove, Some(&clean)).err(),
            Some(Failure::WriteChanged)
        );
        let copy = base.join("copy");
        fs::create_dir(&copy).unwrap();
        fs::copy(linked.join(".git"), copy.join(".git")).unwrap();
        assert!(run(&copy, &STATUS, None).unwrap().retry_stamp.is_none());
        git(&main, &["worktree", "lock", path]);
        assert_eq!(
            run(&main, &remove, Some(&clean)).err(),
            Some(Failure::WriteChanged)
        );
        git(&main, &["worktree", "unlock", path]);
        git(&linked, &["update-index", "--assume-unchanged", "test"]);
        assert!(inspect().is_none());
        git(&linked, &["update-index", "--no-assume-unchanged", "test"]);
        git(&linked, &["init", "-q", "nested"]);
        assert!(inspect().is_none());
        fs::rename(linked.join("nested"), base.join("nested")).unwrap();
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(&other, linked.join("symlink")).unwrap();
            assert!(inspect().is_none());
            fs::remove_file(linked.join("symlink")).unwrap();
        }
        git(&linked, &["branch", "-m", "renamed"]);
        assert_eq!(
            run(&main, &remove, Some(&clean)).err(),
            Some(Failure::WriteChanged)
        );

        let tracked = linked.join("test");
        fs::write(&tracked, "two\n").unwrap();
        git(&linked, &["add", "test"]);
        fs::write(&tracked, "three\n").unwrap();
        let dirty = inspect().unwrap();
        fs::write(&tracked, "other\n").unwrap();
        assert_eq!(
            run(&main, &force, Some(&dirty)).err(),
            Some(Failure::WriteChanged)
        );
        git(&linked, &["add", "test"]);
        fs::write(&tracked, "three\n").unwrap();
        assert_eq!(
            run(&main, &force, Some(&dirty)).err(),
            Some(Failure::WriteChanged)
        );
        fs::write(linked.join("note.skip"), "private").unwrap();
        assert!(inspect().is_none());
        fs::remove_file(linked.join("note.skip")).unwrap();
        fs::write(linked.join("untracked"), "local").unwrap();
        let dirty = inspect().unwrap();
        let result = run(&main, &force, Some(&dirty)).unwrap();
        assert_eq!(
            result.exit_code,
            0,
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        assert!(!linked.exists());
        git(
            &main,
            &["show-ref", "--verify", "--quiet", "refs/heads/renamed"],
        );

        git(&main, &["worktree", "add", "-q", path, "renamed"]);
        let clean = inspect().unwrap();
        assert_eq!(run(&main, &remove, Some(&clean)).unwrap().exit_code, 0);
        assert!(!linked.exists() && main.join("test").is_file());
    }
}
