//! Treat an initialized gitlink as one index entry, never a directory pathspec.
use super::file_move::{endpoint, plain, valid};
use crate::{runner::execute_local, Failure, Invocation};
use sha2::{Digest, Sha256};
use std::{fs, io::Read, path::Path, sync::atomic::AtomicBool};

pub(crate) mod update;

pub(crate) struct Gitlink<'a> {
    pub cacheinfo: String,
    pub stamp: String,
    path: &'a str,
}

impl Gitlink<'_> {
    pub fn current(&self, req: &Invocation, cancelled: &AtomicBool) -> Result<bool, Failure> {
        Ok(snapshot(req, self.path, cancelled)?.0 == self.stamp)
    }
}

fn read(
    req: &Invocation,
    root: &Path,
    args: &[&str],
    cancelled: &AtomicBool,
) -> Result<Vec<u8>, Failure> {
    let result = execute_local(
        Invocation {
            executable: req.executable.clone(),
            root: root.to_owned(),
            args: args.iter().copied().map(str::to_owned).collect(),
            timeout_ms: req.timeout_ms.min(5000),
        },
        cancelled,
    )?;
    if result.exit_code != 0 {
        return Err(Failure::WriteChanged);
    }
    Ok(result.stdout)
}

fn oid(value: &[u8]) -> Result<&str, Failure> {
    let id = std::str::from_utf8(value)
        .map_err(|_| Failure::WriteChanged)?
        .trim_end();
    if !matches!(id.len(), 40 | 64) || !id.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(Failure::WriteChanged);
    }
    Ok(id)
}

// Never follow a redirected gitfile to another checkout. For absorbed
// modules the section name, not necessarily the checkout name, owns gitdir.
fn module_name(root: &Path, path: &str) -> Option<String> {
    let config = root.join(".gitmodules");
    let metadata = plain(&config)?;
    if !metadata.is_file() || metadata.len() > 1024 * 1024 {
        return None;
    }
    let mut text = String::new();
    fs::File::open(config)
        .ok()?
        .take(1024 * 1024 + 1)
        .read_to_string(&mut text)
        .ok()?;
    if text.len() > 1024 * 1024 {
        return None;
    }
    let mut section = None;
    let mut found = None;
    for line in text.trim_start_matches('\u{feff}').lines().map(str::trim) {
        if line.starts_with('[') {
            section = line
                .strip_prefix("[submodule \"")
                .and_then(|s| s.strip_suffix("\"]"));
        } else if let Some((key, value)) = line.split_once('=') {
            if key.trim() == "path" && value.trim().trim_matches('"') == path {
                if found.is_some() {
                    return None;
                }
                found = section.filter(|s| valid(s) && !s.contains('\\'));
            }
        }
    }
    found.map(str::to_owned)
}

fn identity(hash: &mut Sha256, root: &Path, path: &str) -> Option<()> {
    let name = module_name(root, path)?;
    let child = endpoint(root, path)?;
    let parent = super::operation_git_dir(root)?;
    let admin = super::operation_git_dir(&child)?;
    let marker = child.join(".git");
    if !plain(&root.join(".git"))?.is_dir() {
        // A linked parent must have a backlink. A nested submodule instead
        // lives under its superproject's modules directory.
        let backlink =
            super::line(&parent.join("gitdir")).and_then(|s| parent.join(s).canonicalize().ok());
        if backlink != Some(root.join(".git").canonicalize().ok()?) {
            let ancestor = root.ancestors().skip(1).find(|d| d.join(".git").exists())?;
            let rel = root
                .strip_prefix(ancestor)
                .ok()?
                .to_str()?
                .replace('\\', "/");
            let registered = super::operation_git_dir(ancestor)?
                .canonicalize()
                .ok()?
                .join("modules")
                .join(module_name(ancestor, &rel)?);
            if registered != parent.canonicalize().ok()? {
                return None;
            }
        }
    }
    if !plain(&marker)?.is_dir()
        && parent.canonicalize().ok()?.join("modules").join(name) != admin.canonicalize().ok()?
    {
        return None;
    }
    for dir in [root, &parent, &child, &admin] {
        let meta = plain(dir)?;
        if !meta.is_dir() {
            return None;
        }
        super::field(
            hash,
            dir.canonicalize().ok()?.as_os_str().as_encoded_bytes(),
        );
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            hash.update(meta.dev().to_le_bytes());
            hash.update(meta.ino().to_le_bytes());
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt;
            hash.update(meta.creation_time().to_le_bytes());
        }
    }
    super::field(hash, super::line(&admin.join("HEAD"))?.as_bytes());
    Some(())
}

fn snapshot(
    req: &Invocation,
    path: &str,
    cancelled: &AtomicBool,
) -> Result<(String, String), Failure> {
    let mut hash = Sha256::new();
    identity(&mut hash, &req.root, path).ok_or(Failure::WriteChanged)?;
    for arg in &req.args {
        super::field(&mut hash, arg.as_bytes());
    }
    let child = req.root.join(path);
    let head = read(
        req,
        &child,
        &["rev-parse", "--verify", "--quiet", "HEAD^{commit}"],
        cancelled,
    )?;
    let head = oid(&head)?;
    super::field(&mut hash, head.as_bytes());
    // Reuse the ordinary write receipt to bind .gitmodules, the complete
    // parent index, HEAD, branch, operation state and executable. No add runs.
    let state = parent_stamp(req, cancelled)?;
    super::field(&mut hash, state.as_bytes());
    Ok((
        format!("gitlink:{}", super::digest_hex(hash.finalize())),
        head.to_owned(),
    ))
}

fn parent_stamp(req: &Invocation, cancelled: &AtomicBool) -> Result<String, Failure> {
    let parent = Invocation {
        executable: req.executable.clone(),
        root: req.root.clone(),
        args: ["--literal-pathspecs", "add", "--", ".gitmodules"]
            .map(String::from)
            .into(),
        timeout_ms: req.timeout_ms,
    };
    super::stamp(&parent, cancelled).ok_or(Failure::WriteChanged)
}

fn index_entry(
    req: &Invocation,
    path: &str,
    cancelled: &AtomicBool,
) -> Result<Option<String>, Failure> {
    let rows = read(req, &req.root, &super::STAGED, cancelled)?;
    gitlink_id(&rows, path)
}

fn gitlink_id(rows: &[u8], path: &str) -> Result<Option<String>, Failure> {
    for row in rows.split(|&b| b == 0) {
        let Some(tab) = row.iter().position(|&b| b == b'\t') else {
            continue;
        };
        if &row[tab + 1..] != path.as_bytes()
            || !row.get(2..).is_some_and(|s| s.starts_with(b"160000 "))
        {
            continue;
        }
        let id = row[..tab]
            .strip_prefix(b"H 160000 ")
            .and_then(|s| s.strip_suffix(b" 0"))
            .ok_or(Failure::WriteChanged)?;
        return Ok(Some(oid(id)?.to_owned()));
    }
    Ok(None)
}

pub(crate) fn prepare<'a>(
    req: &'a Invocation,
    cancelled: &AtomicBool,
) -> Result<Option<Gitlink<'a>>, Failure> {
    let (path, reset) = match req.args.as_slice() {
        [literal, op, sep, path]
            if literal == "--literal-pathspecs" && op == "add" && sep == "--" =>
        {
            (path, false)
        }
        [literal, op, q, head, sep, path]
            if literal == "--literal-pathspecs"
                && op == "reset"
                && q == "-q"
                && head == "HEAD"
                && sep == "--" =>
        {
            (path, true)
        }
        _ => return Ok(None),
    };
    if !valid(path) || path.contains(['\\', '\n', '\r']) || module_name(&req.root, path).is_none() {
        return Ok(None);
    }
    // A stale declaration must not block regular blob writes. Conversely a
    // replacement file cannot turn a registered gitlink into a staged blob.
    let child = endpoint(&req.root, path).ok_or(Failure::WriteChanged)?;
    if !plain(&child).is_some_and(|m| m.is_dir()) {
        return if index_entry(req, path, cancelled)?.is_none() {
            Ok(None)
        } else {
            Err(Failure::WriteChanged)
        };
    }
    let (stamp, head) = snapshot(req, path, cancelled)?;
    let top = read(req, &child, &["rev-parse", "--show-toplevel"], cancelled)?;
    let top = std::str::from_utf8(&top)
        .map_err(|_| Failure::WriteChanged)?
        .trim_end();
    if Path::new(top).canonicalize().ok() != child.canonicalize().ok() {
        return Err(Failure::WriteChanged);
    }
    let indexed = index_entry(req, path, cancelled)?.ok_or(Failure::WriteChanged)?;
    // A replacement repository with an unrelated history cannot supply the
    // commit currently recorded in the superproject's index.
    let object = read(
        req,
        &child,
        &[
            "rev-parse",
            "--verify",
            "--quiet",
            &format!("{indexed}^{{commit}}"),
        ],
        cancelled,
    )?;
    if oid(&object)? != indexed {
        return Err(Failure::WriteChanged);
    }
    let target = if reset {
        let raw = read(
            req,
            &req.root,
            &[
                "--literal-pathspecs",
                "diff",
                "--cached",
                "--raw",
                "--no-abbrev",
                "--no-renames",
                "--no-ext-diff",
                "--ignore-submodules=none",
                "-z",
                "HEAD",
                "--",
                path,
            ],
            cancelled,
        )?;
        let header = raw
            .strip_suffix(format!("\0{path}\0").as_bytes())
            .and_then(|s| s.strip_prefix(b":160000 160000 "))
            .and_then(|s| s.strip_suffix(format!(" {indexed} M").as_bytes()))
            .ok_or(Failure::WriteChanged)?;
        oid(header)?.to_owned()
    } else {
        head
    };
    Ok(Some(Gitlink {
        path,
        stamp,
        cacheinfo: format!("160000,{target},{path}"),
    }))
}
