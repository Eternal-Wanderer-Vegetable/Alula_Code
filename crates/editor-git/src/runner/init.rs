//! Build only the metadata in a private, same-filesystem worktree. Git
//! itself is allowed to reinitialize an existing repository; this UI is not.
use super::{https::Remote, remote, Execution, Failure, Invocation};
use crate::{scan::physical, Diagnostic};
use std::{
    fs,
    io::{self, ErrorKind, Read},
    path::Path,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
};
use tempfile::TempDir;

pub(super) enum Init {
    Ready(TempDir),
    Rejected(Execution),
}

pub(super) fn valid(args: &[String]) -> bool {
    args == ["init"]
        || matches!(args, [op, flag, name] if op == "init" && flag == "-b"
        && name.len() <= 1024 && remote::name(name))
}

fn reject(reason: Diagnostic) -> Execution {
    Execution {
        command: "init".into(),
        pid: 0,
        exit_code: 128,
        stdout: vec![],
        stderr: vec![],
        diagnostic: Some(reason),
        retry_stamp: None,
    }
}

fn exists(path: &Path) -> io::Result<bool> {
    match path.symlink_metadata() {
        Ok(_) => Ok(true),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(false),
        Err(e) => Err(e),
    }
}

fn destination(root: &Path) -> io::Result<Option<Diagnostic>> {
    for dir in root.ancestors() {
        // A broken symlink or an unreadable gitfile can hide a checkout.
        // Also reject bare stores and administrative directories themselves.
        if dir
            .file_name()
            .is_some_and(|n| n.eq_ignore_ascii_case(".git"))
            || exists(&dir.join(".git"))?
            || exists(&dir.join("objects"))?
                && (exists(&dir.join("HEAD"))?
                    || exists(&dir.join("refs"))? && exists(&dir.join("config"))?)
            || exists(&dir.join("commondir"))? && exists(&dir.join("gitdir"))?
        {
            return Ok(Some(if dir == root {
                Diagnostic::ExistingRepository
            } else {
                Diagnostic::ParentRepository
            }));
        }
    }
    Ok(None)
}

pub(super) fn check_root(root: &Path) -> Result<(), Failure> {
    if !root.is_dir()
        || physical(root).as_deref() != Some(root)
        || [
            "GIT_DIR",
            "GIT_COMMON_DIR",
            "GIT_WORK_TREE",
            "GIT_INDEX_FILE",
            "GIT_CONFIG",
            "GIT_NAMESPACE",
            "GIT_OBJECT_DIRECTORY",
            "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_SHALLOW_FILE",
            "GIT_REPLACE_REF_BASE",
        ]
        .iter()
        .any(|key| std::env::var_os(key).is_some())
    {
        return Err(Failure::WriteChanged);
    }
    Ok(())
}

pub(super) fn prepare(root: &Path, command: &mut Command) -> Result<Init, Failure> {
    check_root(root)?;
    match destination(root) {
        Ok(Some(diagnostic)) => return Ok(Init::Rejected(reject(diagnostic))),
        Err(_) => return Ok(Init::Rejected(reject(Diagnostic::Permission))),
        Ok(None) => (),
    }
    #[cfg(unix)]
    if root.metadata().is_ok_and(|m| m.permissions().readonly()) {
        return Ok(Init::Rejected(reject(Diagnostic::Permission)));
    }
    let dir = match tempfile::Builder::new()
        .prefix(".alula-init-")
        .tempdir_in(root)
    {
        Ok(dir) => dir,
        Err(e) => {
            return Ok(Init::Rejected(reject(match e.kind() {
                ErrorKind::PermissionDenied | ErrorKind::ReadOnlyFilesystem => {
                    Diagnostic::Permission
                }
                ErrorKind::StorageFull => Diagnostic::DiskFull,
                _ => Diagnostic::WriteFailed,
            })))
        }
    };
    Remote::clean_environment(command);
    // Honor init.defaultBranch when -b is absent. Do not inherit a template
    // that installs executable hooks or replaces the initial HEAD.
    command
        .current_dir(dir.path())
        .env_remove("GIT_CONFIG_COUNT")
        .env("GIT_TEMPLATE_DIR", "")
        .env("GIT_ALLOW_PROTOCOL", "");
    Ok(Init::Ready(dir))
}

pub(super) fn publish(
    req: &Invocation,
    dir: TempDir,
    mut out: Execution,
    cancelled: &AtomicBool,
) -> Result<Execution, Failure> {
    out.stdout.clear();
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    if out.exit_code != 0 {
        out.diagnostic = Some(match crate::diagnose(&out.stderr, out.exit_code) {
            Some(d @ (Diagnostic::Permission | Diagnostic::DiskFull)) => d,
            _ => Diagnostic::WriteFailed,
        });
        out.stderr.clear();
        return Ok(out);
    }
    out.stderr.clear();
    let source = dir.path().join(".git");
    if physical(&req.root).as_ref() != Some(&req.root)
        || physical(&source).as_ref() != Some(&source)
        || !["objects", "refs"].iter().all(|name| {
            source
                .join(name)
                .symlink_metadata()
                .is_ok_and(|m| m.is_dir())
        })
        || !["HEAD", "config"].iter().all(|name| {
            source
                .join(name)
                .symlink_metadata()
                .is_ok_and(|m| m.is_file())
        })
    {
        return Err(Failure::WriteChanged);
    }
    let mut head = String::new();
    fs::File::open(source.join("HEAD"))
        .and_then(|f| f.take(4097).read_to_string(&mut head))
        .map_err(|_| Failure::WriteChanged)?;
    let name = head
        .trim_end_matches(['\r', '\n'])
        .strip_prefix("ref: refs/heads/")
        .filter(|name| remote::name(name))
        .ok_or(Failure::WriteChanged)?;
    if req.args.get(2).is_some_and(|expected| expected != name) {
        return Err(Failure::WriteChanged);
    }
    if let Some(reason) = destination(&req.root).unwrap_or(Some(Diagnostic::Permission)) {
        return Ok(reject(reason));
    }
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    // Neither a file nor a newly-created empty .git directory may be replaced.
    match rename(&source, &req.root.join(".git")) {
        Ok(()) => Ok(out),
        Err(e) => Ok(reject(match e.kind() {
            ErrorKind::AlreadyExists => Diagnostic::ExistingRepository,
            ErrorKind::PermissionDenied | ErrorKind::ReadOnlyFilesystem => Diagnostic::Permission,
            _ => Diagnostic::WriteFailed,
        })),
    }
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
pub(super) fn rename(source: &Path, target: &Path) -> io::Result<()> {
    use rustix::fs::{renameat_with, RenameFlags, CWD};
    renameat_with(CWD, source, CWD, target, RenameFlags::NOREPLACE).map_err(Into::into)
}

#[cfg(windows)]
pub(super) fn rename(source: &Path, target: &Path) -> io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::MoveFileExW;
    let encode = |p: &Path| p.as_os_str().encode_wide().chain([0]).collect::<Vec<_>>();
    let source = encode(source);
    let target = encode(target);
    // SAFETY: both nul-terminated buffers outlive this synchronous call.
    if unsafe { MoveFileExW(source.as_ptr(), target.as_ptr(), 0) } == 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

#[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
pub(super) fn rename(_source: &Path, _target: &Path) -> io::Result<()> {
    Err(ErrorKind::Unsupported.into())
}
