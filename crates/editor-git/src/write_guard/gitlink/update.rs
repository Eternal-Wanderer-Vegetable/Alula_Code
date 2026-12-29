//! The discard action can restore one initialized child to its local indexed
//! commit. Never dispatch the submodule helper: it can fetch, run an arbitrary
//! update strategy or recurse into another worktree.
use super::{endpoint, gitlink_id, module_name, oid, parent_stamp, plain, read, snapshot, valid};
use crate::{runner::execute_local, write_guard, Execution, Failure, Invocation};
use sha2::{Digest, Sha256};
use std::{
    io::ErrorKind,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::AtomicBool,
};

pub(crate) fn path<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a str> {
    match args {
        [literal, op, action, sep, path]
            if literal == "--literal-pathspecs"
                && op == "submodule"
                && sep == "--"
                && valid(path)
                && !path.contains(['\\', '\r', '\n'])
                && ((action == "status" && expected.is_none())
                    || (action == "update"
                        && expected.is_some_and(|s| s.starts_with("gitlink-update:")))) =>
        {
            Some(path)
        }
        _ => None,
    }
}

pub(crate) fn local_only(cmd: &mut Command) {
    cmd.env("GIT_NO_LAZY_FETCH", "1")
        .env("GIT_ALLOW_PROTOCOL", "")
        .env("GIT_NO_REPLACE_OBJECTS", "1")
        .env_remove("GIT_CONFIG_COUNT")
        .env_remove("GIT_CONFIG_PARAMETERS")
        .args([
            "-c",
            "submodule.recurse=false",
            "-c",
            "core.fsmonitor=false",
            "-c",
            "core.hooksPath=.git/HEAD",
        ]);
}

pub(crate) struct Plan {
    pub child: PathBuf,
    pub receipt: String,
    admin: PathBuf,
    target: String,
    parent: String,
}

fn proof(
    req: &Invocation,
    path: &str,
    admin: &Path,
    target: &str,
    cancelled: &AtomicBool,
) -> Result<(String, String), Failure> {
    // The read and the subsequent confirmation must sign the same action.
    let mut args = req.args.clone();
    args[2] = "update".into();
    let command = Invocation {
        executable: req.executable.clone(),
        root: req.root.clone(),
        args,
        timeout_ms: req.timeout_ms,
    };
    let (state, head) = snapshot(&command, path, cancelled)?;
    let mut hash = Sha256::new();
    hash.update(state);
    if write_guard::file(&mut hash, &admin.join("index"), cancelled) != Some(true) {
        return Err(Failure::WriteChanged);
    }
    Ok((
        format!(
            "gitlink-update:{target}:{head}:{}",
            write_guard::digest_hex(hash.finalize())
        ),
        head,
    ))
}

fn clean(req: &Invocation, child: &Path, cancelled: &AtomicBool) -> Result<bool, Failure> {
    if !write_guard::can_start_merge(child) {
        return Ok(false);
    }
    let status = read(
        req,
        child,
        &[
            "status",
            "--porcelain",
            "-z",
            "--untracked-files=all",
            "--ignore-submodules=none",
        ],
        cancelled,
    )?;
    if !status.is_empty() {
        return Ok(false);
    }
    // Assume-unchanged / skip-worktree flags hide local edits from status.
    let rows = read(req, child, &write_guard::STAGED, cancelled)?;
    Ok(rows
        .split(|&b| b == 0)
        .all(|row| row.is_empty() || row.starts_with(b"H ")))
}

fn probe(
    req: &Invocation,
    dir: &Path,
    args: &[&str],
    cancelled: &AtomicBool,
) -> Result<Execution, Failure> {
    execute_local(
        Invocation {
            executable: req.executable.clone(),
            root: dir.to_owned(),
            args: args.iter().copied().map(String::from).collect(),
            timeout_ms: req.timeout_ms.min(5000),
        },
        cancelled,
    )
}

pub(crate) fn inspect(
    req: &Invocation,
    path: &str,
    cancelled: &AtomicBool,
) -> Result<(Execution, Option<Plan>), Failure> {
    let parent = parent_stamp(req, cancelled)?;
    let mut result = probe(req, &req.root, &write_guard::STAGED, cancelled)?;
    if result.exit_code != 0 || module_name(&req.root, path).is_none() {
        return Err(Failure::WriteChanged);
    }
    let target = gitlink_id(&result.stdout, path)?.ok_or(Failure::WriteChanged)?;
    let child = endpoint(&req.root, path).ok_or(Failure::WriteChanged)?;
    result.command = "submodule".into();
    result.stderr.clear();
    let finish = move |state: &str, plan: Option<Plan>| {
        result.stdout = state.as_bytes().to_vec();
        result.retry_stamp = plan.as_ref().map(|p| p.receipt.clone());
        Ok((result, plan))
    };
    if matches!(child.symlink_metadata(),Err(e) if e.kind()==ErrorKind::NotFound)
        || (plain(&child).is_some_and(|m| m.is_dir())
            && matches!(child.join(".git").symlink_metadata(),Err(e) if e.kind()==ErrorKind::NotFound))
    {
        return finish("uninitialized", None);
    }
    // identity() compares canonical locations. Keep Git's own path spelling
    // for --git-dir: Git for Windows rejects verbatim Win32 drive prefixes.
    let admin = write_guard::operation_git_dir(&child).ok_or(Failure::WriteChanged)?;
    let (receipt, head) = proof(req, path, &admin, &target, cancelled)?;
    let top = read(req, &child, &["rev-parse", "--show-toplevel"], cancelled)?;
    let top = std::str::from_utf8(&top)
        .map_err(|_| Failure::WriteChanged)?
        .trim_end();
    if Path::new(top).canonicalize().ok() != child.canonicalize().ok() {
        return Err(Failure::WriteChanged);
    }
    if !clean(req, &child, cancelled)? {
        return finish("dirty", None);
    }
    if head == target {
        return finish("current", None);
    }
    let object = probe(
        req,
        &child,
        &[
            "rev-parse",
            "--verify",
            "--quiet",
            &format!("{target}^{{commit}}"),
        ],
        cancelled,
    )?;
    if object.exit_code != 0 || oid(&object.stdout)? != target {
        return finish("missing", None);
    }
    // Validate the selected tree and blobs locally before checkout begins.
    let objects = probe(
        req,
        &child,
        &[
            "rev-list",
            "--objects",
            "--no-object-names",
            "--no-walk",
            "--missing=print",
            &target,
        ],
        cancelled,
    )?;
    if objects.exit_code != 0 || objects.stdout.contains(&b'?') {
        return finish("missing", None);
    }
    if parent_stamp(req, cancelled)? != parent {
        return Err(Failure::WriteChanged);
    }
    finish(
        "ready",
        Some(Plan {
            child,
            receipt,
            admin,
            target,
            parent,
        }),
    )
}

impl Plan {
    pub fn recheck(&self, req: &Invocation, cancelled: &AtomicBool) -> Result<(), Failure> {
        let path = &req.args[4];
        if !clean(req, &self.child, cancelled)?
            || proof(req, path, &self.admin, &self.target, cancelled)?.0 != self.receipt
        {
            return Err(Failure::WriteChanged);
        }
        Ok(())
    }
    pub fn checkout(&self, cmd: &mut Command) {
        cmd.arg("--git-dir").arg(&self.admin).args([
            "--work-tree=.",
            "checkout",
            "--detach",
            "--no-overwrite-ignore",
            "--no-recurse-submodules",
            &self.target,
        ]);
    }
    pub fn verify(&self, req: &Invocation) -> Result<(), Failure> {
        let token = AtomicBool::new(false);
        let head = read(
            req,
            &self.child,
            &["rev-parse", "--verify", "--quiet", "HEAD^{commit}"],
            &token,
        )?;
        let branch = probe(
            req,
            &self.child,
            &["symbolic-ref", "--quiet", "HEAD"],
            &token,
        )?;
        if oid(&head)? != self.target
            || branch.exit_code != 1
            || parent_stamp(req, &token)? != self.parent
        {
            return Err(Failure::WriteUnknown);
        }
        Ok(())
    }
}
