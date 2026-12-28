//! Clone into a private sibling, then publish the checkout without replacing
//! even an empty directory that appeared after the folder picker closed.
use super::{https::Remote, init, remote, Execution, Failure};
use crate::{scan::physical, Diagnostic};
use std::{
    io::ErrorKind,
    path::Path,
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
};
use tempfile::TempDir;

#[derive(Clone, Copy)]
pub(super) struct CloneTarget<'a> {
    pub source: &'a str,
    leaf: &'a str,
}

fn clone_leaf(name: &str) -> bool {
    let stem = name
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end()
        .to_ascii_uppercase();
    !name.is_empty()
        && name.len() <= 255
        && !name.eq_ignore_ascii_case(".git")
        && !name.ends_with(['.', ' '])
        && !name.chars().any(char::is_control)
        && !name.contains(['/', '\\', ':', '<', '>', '"', '|', '?', '*'])
        && !matches!(
            stem.as_str(),
            "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
        )
        && !matches!(
            stem.strip_prefix("COM")
                .or_else(|| stem.strip_prefix("LPT")),
            Some("1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" | "¹" | "²" | "³")
        )
}

fn rejected(reason: Diagnostic) -> init::Init {
    init::Init::Rejected(Execution {
        command: "clone".into(),
        pid: 0,
        exit_code: 128,
        stdout: vec![],
        stderr: vec![],
        diagnostic: Some(reason),
        retry_stamp: None,
    })
}

fn filesystem_error(kind: ErrorKind) -> Diagnostic {
    match kind {
        ErrorKind::AlreadyExists => Diagnostic::CloneDestination,
        ErrorKind::PermissionDenied | ErrorKind::ReadOnlyFilesystem => Diagnostic::Permission,
        ErrorKind::StorageFull => Diagnostic::DiskFull,
        _ => Diagnostic::WriteFailed,
    }
}

impl<'a> CloneTarget<'a> {
    pub fn parse(args: &'a [String]) -> Option<Self> {
        let [op, separator, source, leaf] = args else {
            return None;
        };
        (op == "clone" && separator == "--" && clone_leaf(leaf) && remote::address(source, false))
            .then_some(Self { source, leaf })
    }

    pub fn prepare(
        self,
        root: &Path,
        cmd: &mut Command,
        resolve: bool,
    ) -> Result<init::Init, Failure> {
        init::check_root(root)?;
        if root.ancestors().any(|p| {
            p.file_name()
                .is_some_and(|n| n.eq_ignore_ascii_case(".git"))
        }) {
            return Ok(rejected(Diagnostic::CloneDestination));
        }
        match root.join(self.leaf).symlink_metadata() {
            Ok(_) => return Ok(rejected(Diagnostic::CloneDestination)),
            Err(e) if e.kind() == ErrorKind::NotFound => (),
            Err(e) => return Ok(rejected(filesystem_error(e.kind()))),
        }
        #[cfg(unix)]
        if root.metadata().is_ok_and(|m| m.permissions().readonly()) {
            return Ok(rejected(Diagnostic::Permission));
        }
        let dir = match tempfile::Builder::new()
            .prefix(".alula-clone-")
            .tempdir_in(root)
        {
            Ok(dir) => dir,
            Err(e) => return Ok(rejected(filesystem_error(e.kind()))),
        };
        Remote::clean_environment(cmd);
        // Do not discover a repository in the selected parent. The supervisor
        // installs its transport-specific settings after these local defaults.
        cmd.current_dir(dir.path())
            .env("GIT_CEILING_DIRECTORIES", root)
            .env_remove("GIT_CONFIG_COUNT")
            .env("GIT_ALLOW_PROTOCOL", if resolve { "" } else { "file" });
        if resolve {
            cmd.args(["ls-remote", "--get-url", "--", self.source]);
        } else {
            cmd.arg("-c")
                .arg(format!(
                    "core.hooksPath={}",
                    dir.path().join("disabled-hooks").display()
                ))
                .args([
                    "clone",
                    "--origin",
                    "origin",
                    "--no-hardlinks",
                    "--progress",
                    "--template=",
                    "--",
                    self.source,
                    "checkout",
                ]);
        }
        Ok(init::Init::Ready(dir))
    }

    pub fn verify_url(self, mut result: Execution) -> Result<Execution, Failure> {
        let line = result
            .stdout
            .strip_suffix(b"\n")
            .ok_or(Failure::Unavailable)?;
        if result.exit_code != 0
            || line.strip_suffix(b"\r").unwrap_or(line) != self.source.as_bytes()
        {
            return Err(Failure::Unavailable);
        }
        result.stdout.clear();
        result.stderr.clear();
        Ok(result)
    }

    pub fn publish(
        self,
        root: &Path,
        dir: TempDir,
        mut out: Execution,
        cancelled: &AtomicBool,
    ) -> Result<Execution, Failure> {
        if out.exit_code != 0 && matches!(out.diagnostic, None | Some(Diagnostic::Other)) {
            out.diagnostic = Some(match crate::diagnose(&out.stderr, out.exit_code) {
                Some(d @ (Diagnostic::Permission | Diagnostic::DiskFull)) => d,
                _ => Diagnostic::CloneFailed,
            });
        }
        out.stderr.clear();
        if out.exit_code != 0 {
            return Ok(out);
        }
        let checkout = dir.path().join("checkout");
        let git = checkout.join(".git");
        if physical(root).as_deref() != Some(root)
            || physical(&git).as_ref() != Some(&git)
            || !["HEAD", "config"]
                .iter()
                .all(|n| git.join(n).symlink_metadata().is_ok_and(|m| m.is_file()))
        {
            return Err(Failure::WriteChanged);
        }
        if cancelled.load(Ordering::Acquire) {
            return Err(Failure::Cancelled);
        }
        if let Err(e) = init::rename(&checkout, &root.join(self.leaf)) {
            out.exit_code = 128;
            out.diagnostic = Some(filesystem_error(e.kind()));
        }
        Ok(out)
    }
}

#[test]
fn no_replace_after_successful_checkout() {
    use std::fs;
    let base = tempfile::tempdir().unwrap();
    let root = physical(base.path()).unwrap();
    let stage = tempfile::tempdir_in(&root).unwrap();
    let git = stage.path().join("checkout/.git");
    fs::create_dir_all(&git).unwrap();
    fs::write(git.join("HEAD"), "ref: refs/heads/main\n").unwrap();
    fs::write(git.join("config"), "").unwrap();
    fs::create_dir(root.join("target")).unwrap();
    let plan = CloneTarget {
        source: "unused",
        leaf: "target",
    };
    let old = Execution {
        command: "clone".into(),
        pid: 10,
        exit_code: 0,
        stdout: vec![],
        stderr: vec![],
        diagnostic: None,
        retry_stamp: None,
    };
    let result = plan
        .publish(&root, stage, old, &AtomicBool::new(false))
        .unwrap();
    assert_ne!(result.exit_code, 0);
    assert_eq!(fs::read_dir(root.join("target")).unwrap().count(), 0);
    assert_eq!(fs::read_dir(&root).unwrap().count(), 1);
}
