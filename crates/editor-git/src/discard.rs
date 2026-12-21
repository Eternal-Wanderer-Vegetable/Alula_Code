//! Materialize only the confirmed stage-zero file. Never let checkout-index
//! unlink the user's copy before a filter or an object read can fail.
use crate::{write_guard, Failure, Invocation};
use std::{
    fs,
    io::ErrorKind,
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
};
use tempfile::TempDir;

pub(crate) enum Discard<'a> {
    Inspect(&'a str),
    Restore(&'a str),
}

impl<'a> Discard<'a> {
    pub(crate) fn parse(args: &'a [String]) -> Option<Self> {
        match args {
            [literal, op, stage, z, sep, path]
                if literal == "--literal-pathspecs"
                    && op == "ls-files"
                    && stage == "--stage"
                    && z == "-z"
                    && sep == "--" =>
            {
                Some(Self::Inspect(path))
            }
            [literal, op, sep, path]
                if literal == "--literal-pathspecs" && op == "checkout-index" && sep == "--" =>
            {
                Some(Self::Restore(path))
            }
            _ => None,
        }
    }

    fn path(&self) -> &str {
        match self {
            Self::Inspect(path) | Self::Restore(path) => path,
        }
    }

    pub(crate) fn receipt(&self, req: &Invocation, cancelled: &AtomicBool) -> Option<String> {
        let name = self.path();
        if !write_guard::single_file(&req.root, name)
            || name
                .split('/')
                .any(|p| p.is_empty() || p == "." || p.eq_ignore_ascii_case(".git"))
            || (cfg!(windows) && name.contains(['\\', ':']))
        {
            return None;
        }
        let dest = req.root.join(name);
        let exists = match dest.symlink_metadata() {
            Ok(meta) if meta.is_file() => true,
            Err(e) if e.kind() == ErrorKind::NotFound => false,
            _ => return None,
        };
        let check = Invocation {
            args: vec![
                "--literal-pathspecs".into(),
                "checkout-index".into(),
                "--".into(),
                name.into(),
            ],
            executable: req.executable.clone(),
            root: req.root.clone(),
            timeout_ms: req.timeout_ms,
        };
        let digest = write_guard::stamp(&check, cancelled)?;
        Some(format!(
            "{}:{digest}",
            if exists { "file" } else { "missing" }
        ))
    }

    pub(crate) fn regular_entry(&self, output: &[u8]) -> bool {
        let Some(tab) = output.iter().position(|&b| b == b'\t') else {
            return false;
        };
        let header = &output[..tab];
        (header.starts_with(b"100644 ") || header.starts_with(b"100755 "))
            && header.ends_with(b" 0")
            && output[tab + 1..].strip_suffix(&[0]) == Some(self.path().as_bytes())
    }

    pub(crate) fn publish(
        &self,
        req: &Invocation,
        temp: &TempDir,
        expected: &str,
        cancelled: &AtomicBool,
    ) -> Result<(), Failure> {
        let name = self.path();
        let src = temp.path().join(name);
        let dst = req.root.join(name);
        if !src.symlink_metadata().is_ok_and(|m| m.is_file())
            || self.receipt(req, cancelled).as_deref() != Some(expected)
        {
            return Err(Failure::WriteChanged);
        }
        if cancelled.load(Ordering::Acquire) {
            return Err(Failure::Cancelled);
        }
        if expected.starts_with("missing:") {
            let parent = dst.parent().ok_or(Failure::Invalid)?;
            fs::create_dir_all(parent).map_err(|_| Failure::Unavailable)?;
            if !write_guard::single_file(&req.root, name) {
                return Err(Failure::WriteChanged);
            }
            // No overwrite if the deleted file came back during confirmation.
            fs::hard_link(src, dst).map_err(|_| Failure::WriteChanged)
        } else {
            if !writable_file(&dst) {
                return Err(Failure::WriteChanged);
            }
            fs::rename(src, dst).map_err(|_| Failure::Unavailable)
        }
    }
}

fn writable_file(path: &Path) -> bool {
    path.symlink_metadata()
        .is_ok_and(|m| m.is_file() && !m.permissions().readonly())
}
