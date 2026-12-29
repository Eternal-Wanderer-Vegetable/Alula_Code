//! Short-lived evidence for an explicit retry. Never acquire or remove a Git
//! lock here. Git remains the writer and owns the final locking transaction.
use crate::Invocation;
pub(crate) mod file_delete;
pub(crate) mod file_move;
pub(crate) mod gitlink;
pub(crate) mod remote;
pub(crate) mod worktree_remove;
use sha2::{Digest, Sha256};
use std::{
    fs::File,
    io::{ErrorKind, Read},
    path::{Component, Path},
    sync::atomic::{AtomicBool, Ordering},
};

pub(crate) const STAGED: [&str; 4] = ["ls-files", "--stage", "-v", "-z"];

// Keep the receipt format stable across sha2 versions, including leading zeros.
pub(crate) fn digest_hex(digest: sha2::digest::Output<Sha256>) -> String {
    use std::fmt::Write;

    let mut hex = String::with_capacity(digest.len() * 2);
    for byte in digest {
        write!(hex, "{byte:02x}").expect("writing to a String cannot fail");
    }
    hex
}

fn field(hash: &mut Sha256, bytes: &[u8]) {
    hash.update((bytes.len() as u64).to_le_bytes());
    hash.update(bytes);
}

// Length-delimit files, including missing vs empty. Refuse devices, links,
// large inputs and unstable reads rather than issuing a partial receipt.
fn file(hash: &mut Sha256, path: &Path, cancelled: &AtomicBool) -> Option<bool> {
    let meta = match path.symlink_metadata() {
        Ok(meta) if meta.is_file() && meta.len() <= 64 * 1024 * 1024 => meta,
        Err(e) if e.kind() == ErrorKind::NotFound => {
            hash.update([0]);
            return Some(false);
        }
        _ => return None,
    };
    hash.update([1]);
    hash.update(meta.len().to_le_bytes());
    let mut stream = File::open(path).ok()?;
    let mut buf = [0; 32768];
    let mut left = meta.len();
    while left > 0 {
        if cancelled.load(Ordering::Acquire) {
            return None;
        }
        let n = stream.read(&mut buf).ok()?;
        if n == 0 {
            return None;
        }
        left = left.checked_sub(n as u64)?;
        hash.update(&buf[..n]);
    }
    if stream.read(&mut buf).ok()? != 0
        || meta.modified().ok()? != stream.metadata().ok()?.modified().ok()?
    {
        return None;
    }
    Some(true)
}

fn line(path: &Path) -> Option<String> {
    let meta = path.symlink_metadata().ok()?;
    if !meta.is_file() || meta.len() > 4096 {
        return None;
    }
    let mut value = String::new();
    File::open(path)
        .ok()?
        .take(4097)
        .read_to_string(&mut value)
        .ok()?;
    if value.len() > 4096 {
        return None;
    }
    Some(value.trim_end_matches(['\n', '\r']).to_owned())
}

fn operation_git_dir(root: &Path) -> Option<std::path::PathBuf> {
    let marker = root.join(".git");
    let git = if marker.symlink_metadata().ok()?.is_dir() {
        marker
    } else {
        root.join(line(&marker)?.strip_prefix("gitdir: ")?)
    };
    if !git.symlink_metadata().ok()?.is_dir() {
        return None;
    }
    Some(git)
}

/// Even if Git stopped before publishing REBASE_HEAD, a staged resolution
/// must not be committed as a new, unrelated commit by the ordinary SCM path.
pub(crate) fn rebase_in_progress(root: &Path) -> bool {
    operation_git_dir(root).is_some_and(|git| {
        ["rebase-apply", "rebase-merge"].iter().any(|name| {
            !matches!(git.join(name).symlink_metadata(), Err(e) if e.kind() == ErrorKind::NotFound)
        })
    })
}

pub(crate) fn can_start_merge(root: &Path) -> bool {
    // A malformed marker is still an active operation. REBASE_HEAD alone
    // can outlive a completed rebase, so check its worktree directories.
    operation_git_dir(root).is_some_and(|git| {
        ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-apply", "rebase-merge", "sequencer"]
            .iter()
            .all(|name| matches!(git.join(name).symlink_metadata(), Err(e) if e.kind() == ErrorKind::NotFound))
    })
}

/// Read the current worktree's operation head immediately before dispatch.
/// Reject multi-head and incomplete operations instead of running against
/// whatever state Git discovers in an enclosing repository.
pub(crate) fn operation_head(root: &Path, name: &str) -> Option<String> {
    let git = operation_git_dir(root)?;
    let rebase = ["rebase-apply", "rebase-merge"]
        .iter()
        .any(|dir| git.join(dir).symlink_metadata().is_ok_and(|m| m.is_dir()));
    let file = match name {
        "rebase" if rebase => "REBASE_HEAD",
        "merge" if !rebase => "MERGE_HEAD",
        "cherry-pick" if !rebase => "CHERRY_PICK_HEAD",
        _ => return None,
    };
    let oid = line(&git.join(file))?;
    (matches!(oid.len(), 40 | 64)
        && oid.bytes().all(|b| b.is_ascii_hexdigit())
        && oid.bytes().any(|b| b != b'0'))
    .then_some(oid)
}

/// Permit only the active local branch (or an existing detached HEAD).
/// A full object id pins both the old value and its first-parent expression.
/// Git owns the ref lock and checks the old value inside the transaction.
pub(crate) fn undo_ref(request: &Invocation) -> bool {
    let (target, old, delete) = match request.args.as_slice() {
        [op, flag, reason, target, new, old]
            if op == "update-ref"
                && flag == "-m"
                && reason == "reset: moving to HEAD~"
                && new.strip_suffix("^1") == Some(old.as_str()) =>
        {
            (target, old, false)
        }
        [op, flag, target, old] if op == "update-ref" && flag == "-d" => (target, old, true),
        _ => return false,
    };
    if !matches!(old.len(), 40 | 64)
        || !old.bytes().all(|b| b.is_ascii_hexdigit())
        || old.bytes().all(|b| b == b'0')
        || [
            "GIT_DIR",
            "GIT_COMMON_DIR",
            "GIT_WORK_TREE",
            "GIT_INDEX_FILE",
            "GIT_NAMESPACE",
        ]
        .iter()
        .any(|key| std::env::var_os(key).is_some())
    {
        return false;
    }
    let marker = request.root.join(".git");
    let git = if marker.symlink_metadata().is_ok_and(|m| m.is_dir()) {
        marker
    } else if let Some(path) =
        line(&marker).and_then(|s| s.strip_prefix("gitdir: ").map(String::from))
    {
        request.root.join(path)
    } else {
        return false;
    };
    let Some(head) = line(&git.join("HEAD")) else {
        return false;
    };
    if target == "HEAD" {
        return !delete && head == *old;
    }
    target.starts_with("refs/heads/") && head.strip_prefix("ref: ") == Some(target.as_str())
}

fn relative(name: &str) -> Option<&Path> {
    let path = Path::new(name);
    if name.is_empty()
        || !path
            .components()
            .all(|part| matches!(part, Component::Normal(_)))
    {
        return None;
    }
    Some(path)
}

// A literal Git pathspec still recurses into a directory. Recheck as
// close to spawn as possible, independently of whether a retry is available.
pub(crate) fn single_file(root: &Path, name: &str) -> bool {
    let Some(path) = relative(name) else {
        return false;
    };
    if !root
        .join(".git")
        .symlink_metadata()
        .is_ok_and(|m| m.is_dir() || m.is_file())
    {
        return false;
    }
    let mut current = root.to_path_buf();
    let mut parts = path.components().peekable();
    while let Some(part) = parts.next() {
        current.push(part);
        match current.symlink_metadata() {
            // The file and even its parent directory may have been deleted.
            Err(e) => return e.kind() == ErrorKind::NotFound,
            Ok(meta) if parts.peek().is_none() => return meta.is_file() || meta.is_symlink(),
            Ok(meta) if !meta.is_dir() => return false,
            _ => {}
        }
    }
    false
}

/// The only untracked query allowed to issue a receipt. Never use a
/// directory pathspec, a linked ancestor, or a path inside another repo.
pub(crate) fn untracked_path(args: &[String]) -> Option<&str> {
    match args {
        [literal, op, other, exclude, z, sep, name]
            if literal == "--literal-pathspecs"
                && op == "ls-files"
                && other == "--others"
                && exclude == "--exclude-standard"
                && z == "-z"
                && sep == "--" =>
        {
            Some(name)
        }
        _ => None,
    }
}

fn untracked_file<'a>(root: &Path, name: &'a str) -> Option<&'a Path> {
    if !single_file(root, name)
        || name
            .split('/')
            .any(|s| s.is_empty() || s == "." || s.eq_ignore_ascii_case(".git"))
        || (cfg!(windows) && name.contains(['\\', ':']))
    {
        return None;
    }
    let rel = relative(name)?;
    let mut parts = rel.components().peekable();
    let mut current = root.to_owned();
    while let Some(part) = parts.next() {
        current.push(part);
        let meta = current.symlink_metadata().ok()?;
        if parts.peek().is_none() {
            return (meta.is_file() || meta.is_symlink()).then_some(rel);
        }
        if !meta.is_dir()
            || !matches!(current.join(".git").symlink_metadata(),Err(e) if e.kind()==ErrorKind::NotFound)
        {
            return None;
        }
    }
    None
}

/// Authorize only the literal add of the regular file that Git will hash.
/// This also excludes nested repositories and linked ancestors.
pub(crate) fn merge_add_request(request: &Invocation) -> Option<Invocation> {
    let [op, sep, path] = request.args.as_slice() else {
        return None;
    };
    if op != "hash-object" || sep != "--" || path.contains('\0') {
        return None;
    }
    let file = untracked_file(&request.root, path)?;
    if !request.root.join(file).symlink_metadata().ok()?.is_file() {
        return None;
    }
    Some(Invocation {
        root: request.root.clone(),
        executable: request.executable.clone(),
        args: ["--literal-pathspecs", "add", "--", path]
            .map(String::from)
            .into(),
        timeout_ms: request.timeout_ms,
    })
}

fn message_commit(args: &[String]) -> bool {
    let (op, flags, reuse) = match args {
        [op, flags @ .., message, _] if message == "-m" => (op, flags, false),
        [op, flags @ .., mode] if mode == "--no-edit" => (op, flags, true),
        _ => return false,
    };
    let flags = match flags {
        [rest @ .., skip] if skip == "--no-verify" => rest,
        _ => flags,
    };
    let flags = match flags {
        [rest @ .., amend] if amend == "--amend" => rest,
        _ if reuse => return false,
        [rest @ .., empty] if empty == "--allow-empty" => rest,
        _ => flags,
    };
    op == "commit"
        && (flags.is_empty()
            || flags == ["--signoff"]
            || flags == ["-S"]
            || flags == ["-S", "--signoff"])
}

pub(crate) fn editor_commit(args: &[String]) -> bool {
    let args = match args {
        [rest @ .., skip] if skip == "--no-verify" => rest,
        _ => args,
    };
    let args = match args {
        [rest @ .., mode] if mode == "--allow-empty" || mode == "--amend" => rest,
        _ => args,
    };
    let args = match args {
        [rest @ .., sign] if sign == "-S" => rest,
        _ => args,
    };
    let args = match args {
        [rest @ .., sign] if sign == "--signoff" => rest,
        _ => args,
    };
    args == ["commit", "--edit", "--quiet"] || args == ["commit", "--edit", "--quiet", "--verbose"]
}

/// Expose the verb for dispatch and retry matching without accepting
/// arbitrary config overrides. The receipt still binds every original arg.
pub(crate) fn scm_args(args: &[String]) -> &[String] {
    match args {
        [flag, policy, rest @ ..]
            if flag == "-c"
                && policy == "user.useConfigOnly=true"
                && (message_commit(rest) || editor_commit(rest)) =>
        {
            rest
        }
        _ => args,
    }
}

/// Only the exact single-file commands and ordinary staged commit produced
/// by SCM can be retried. Unsupported layouts keep the read-only recovery.
pub(crate) fn stamp(request: &Invocation, cancelled: &AtomicBool) -> Option<String> {
    let args = match scm_args(&request.args) {
        [flag, rest @ ..] if flag == "--literal-pathspecs" => rest,
        args => args,
    };
    let query = untracked_path(&request.args);
    let target = match args {
        _ if query.is_some() => Some(untracked_file(&request.root, query?)?),
        [op, sep, path] if (op == "add" || op == "checkout-index") && sep == "--" => {
            Some(relative(path)?)
        }
        [op, q, head, sep, path] if op == "reset" && q == "-q" && head == "HEAD" && sep == "--" => {
            Some(relative(path)?)
        }
        _ if message_commit(args) => None,
        _ => return None,
    };
    if [
        "GIT_DIR",
        "GIT_COMMON_DIR",
        "GIT_INDEX_FILE",
        "GIT_WORK_TREE",
        "GIT_NAMESPACE",
    ]
    .iter()
    .any(|key| std::env::var_os(key).is_some())
    {
        return None;
    }
    let root = request.root.canonicalize().ok()?;
    let mut hash = Sha256::new();
    field(&mut hash, root.to_str()?.as_bytes());
    field(&mut hash, request.executable.to_str()?.as_bytes());
    for arg in &request.args {
        field(&mut hash, arg.as_bytes());
    }
    let marker = root.join(".git");
    let git = if marker.symlink_metadata().ok()?.is_dir() {
        marker
    } else {
        root.join(line(&marker)?.strip_prefix("gitdir: ")?)
            .canonicalize()
            .ok()?
    };
    let common = if git.join("commondir").try_exists().ok()? {
        git.join(line(&git.join("commondir"))?)
            .canonicalize()
            .ok()?
    } else {
        git.clone()
    };
    if common.join("reftable").try_exists().ok()? {
        return None;
    }
    for dir in [&git, &common] {
        field(&mut hash, dir.to_str()?.as_bytes());
    }
    if let Some(path) = target {
        let path = root.join(path);
        let mut parent = path.parent()?;
        if args[0] == "checkout-index" {
            while !parent.try_exists().ok()? {
                parent = parent.parent()?;
            }
        }
        if !parent.canonicalize().ok()?.starts_with(&root) {
            return None;
        }
        #[cfg(unix)]
        if let Ok(meta) = path.symlink_metadata() {
            use std::os::unix::fs::PermissionsExt;
            hash.update((meta.permissions().mode() & 0o111).to_le_bytes());
        }
        if query.is_some() && path.symlink_metadata().ok()?.is_symlink() {
            hash.update([2]);
            field(
                &mut hash,
                path.read_link().ok()?.as_os_str().as_encoded_bytes(),
            );
        } else if !file(&mut hash, &path, cancelled)? && query.is_some() {
            return None;
        }
    }
    if target.is_some() {
        file(&mut hash, &git.join("index"), cancelled)?;
    } else {
        // Even a failed commit can rewrite cache-tree and stat data. Compare
        // the actual staged modes, blobs, stages, flags and NUL-delimited
        // paths. The supervised read has a 4 MiB cap and no optional locks.
        let staged = crate::execute(
            Invocation {
                executable: request.executable.clone(),
                root: request.root.clone(),
                args: STAGED.map(String::from).into(),
                timeout_ms: request.timeout_ms.min(5000),
            },
            cancelled,
        )
        .ok()?;
        if staged.exit_code != 0 {
            return None;
        }
        field(&mut hash, &staged.stdout);
    }
    for state in ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD"] {
        file(&mut hash, &git.join(state), cancelled)?;
    }
    let head = line(&git.join("HEAD"))?;
    field(&mut hash, head.as_bytes());
    if let Some(name) = head.strip_prefix("ref: ") {
        if !name.starts_with("refs/heads/") {
            return None;
        }
        let reference = common.join(relative(name)?);
        if !file(&mut hash, &reference, cancelled)? {
            file(&mut hash, &common.join("packed-refs"), cancelled)?;
        } else if line(&reference)?.starts_with("ref: ") {
            return None;
        }
    } else if !matches!(head.len(), 40 | 64) || !head.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    Some(digest_hex(hash.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn receipt_digest_preserves_lowercase_hex_and_leading_zeros() {
        let bytes: [u8; 32] = std::array::from_fn(|i| i as u8);
        assert_eq!(
            digest_hex(bytes.into()),
            "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
        );
    }

    #[test]
    fn exact_path_rejects_directories_and_parent_repository_fallback() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        assert!(!single_file(root, "missing"));
        fs::create_dir(root.join(".git")).unwrap();
        assert!(single_file(root, "missing/file"));
        fs::create_dir(root.join("original")).unwrap();
        fs::write(root.join("original/other"), "neighbor").unwrap();
        assert!(!single_file(root, "original"));
        assert!(single_file(root, "original/other"));
        assert!(!single_file(root, "original/other/sub"));
        assert!(!single_file(root, "../outside"));
        assert!(!single_file(root, "."));
    }

    #[test]
    fn receipt_binds_worktree_ref_index_path_bytes_and_operation() {
        let tmp = tempfile::tempdir().unwrap();
        let repo = tmp.path();
        let git = repo.join(".git");
        fs::create_dir_all(git.join("refs/heads")).unwrap();
        fs::write(git.join("HEAD"), "ref: refs/heads/main\n").unwrap();
        let name = "-仓库 👨‍💻 e\u{301}.txt";
        let req = Invocation {
            root: repo.to_owned(),
            executable: repo.join("git"),
            timeout_ms: 1000,
            args: vec!["add".into(), "--".into(), name.into()],
        };
        let token = AtomicBool::new(false);
        let bytes = "\u{feff}👩‍💻 e\u{301}\r\n";
        fs::write(repo.join(name), bytes).unwrap();
        let first = stamp(&req, &token).unwrap();
        fs::write(git.join("index.lock"), "other process").unwrap();
        assert_eq!(stamp(&req, &token).unwrap(), first);
        fs::write(repo.join(name), bytes.replace("👩", "👨")).unwrap();
        assert_ne!(stamp(&req, &token).unwrap(), first);
        fs::write(repo.join(name), bytes).unwrap();
        fs::write(git.join("index"), "new").unwrap();
        let index = stamp(&req, &token).unwrap();
        assert_ne!(index, first);
        fs::write(git.join("refs/heads/main"), "a".repeat(40)).unwrap();
        let updated = stamp(&req, &token).unwrap();
        assert_ne!(updated, index);
        let other = Invocation {
            args: vec![
                "reset".into(),
                "-q".into(),
                "HEAD".into(),
                "--".into(),
                name.into(),
            ],
            ..req
        };
        assert_ne!(stamp(&other, &token).unwrap(), updated);
        assert_eq!(fs::read(git.join("index.lock")).unwrap(), b"other process");
    }
}
