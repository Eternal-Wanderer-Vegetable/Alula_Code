//! Run git rm against a private worktree. Git owns the index transaction,
//! but must never unlink a replacement created while it was running.
use super::file_move::{endpoint, plain, repository, valid};
use crate::{discard::Discard, Failure, Invocation};
use sha2::{Digest, Sha256};
use std::{fs, path::Path, sync::atomic::AtomicBool};

pub(crate) enum Delete<'a> {
    Inspect(&'a str),
    Remove(&'a str),
}

impl<'a> Delete<'a> {
    pub(crate) fn parse(args: &'a [String]) -> Option<Self> {
        match args {
            [literal, op, stage, verbose, z, sep, path]
                if literal == "--literal-pathspecs"
                    && op == "ls-files"
                    && stage == "--stage"
                    && verbose == "-v"
                    && z == "-z"
                    && sep == "--"
                    && valid(path) =>
            {
                Some(Self::Inspect(path))
            }
            [op, sep, path] if op == "rm" && sep == "--" && valid(path) => Some(Self::Remove(path)),
            _ => None,
        }
    }

    fn name(&self) -> &str {
        match self {
            Self::Inspect(path) | Self::Remove(path) => path,
        }
    }

    pub(crate) fn regular(&self, row: &[u8]) -> bool {
        row.strip_prefix(b"H ")
            .is_some_and(|entry| Discard::Inspect(self.name()).regular_entry(entry))
    }

    // The index and HEAD change on success. Keep a separate signature for
    // the final disk check, including identity even for identical content.
    fn disk(&self, root: &Path, cancelled: &AtomicBool) -> Option<String> {
        repository(root)?;
        let path = endpoint(root, self.name())?;
        let meta = plain(&path)?;
        if !meta.is_file()
            || meta.permissions().readonly()
            || plain(path.parent()?)?.permissions().readonly()
        {
            return None;
        }
        let mut hash = Sha256::new();
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            hash.update(meta.dev().to_le_bytes());
            hash.update(meta.ino().to_le_bytes());
            hash.update(meta.ctime().to_le_bytes());
            hash.update(meta.ctime_nsec().to_le_bytes());
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt;
            hash.update(meta.creation_time().to_le_bytes());
        }
        hash.update(format!("{:?}", meta.modified().ok()?).as_bytes());
        super::file(&mut hash, &path, cancelled)?.then(|| super::digest_hex(hash.finalize()))
    }

    pub(crate) fn receipt(&self, req: &Invocation, cancelled: &AtomicBool) -> Option<String> {
        let stamp = Discard::Inspect(self.name()).receipt(req, cancelled)?;
        let disk = self.disk(&req.root, cancelled)?;
        Some(format!("delete:{disk}:{}", stamp.strip_prefix("file:")?))
    }

    pub(crate) fn stage(
        &self,
        req: &Invocation,
        expected: &str,
        cancelled: &AtomicBool,
    ) -> Result<tempfile::TempDir, Failure> {
        let temp = tempfile::tempdir().map_err(|_| Failure::Unavailable)?;
        let target = temp.path().join(self.name());
        fs::create_dir_all(target.parent().ok_or(Failure::Invalid)?)
            .map_err(|_| Failure::Unavailable)?;
        fs::copy(req.root.join(self.name()), target).map_err(|_| Failure::Unavailable)?;
        if self.receipt(req, cancelled).as_deref() != Some(expected) {
            return Err(Failure::WriteChanged);
        }
        Ok(temp)
    }

    pub(crate) fn finish(&self, root: &Path, expected: &str) -> Result<(), Failure> {
        // After Git has accepted the write, a late cancellation cannot abort
        // the disk check. Report a partial operation if the original changed.
        let disk = self
            .disk(root, &AtomicBool::new(false))
            .ok_or(Failure::WriteUnknown)?;
        if expected.split(':').nth(1) != Some(disk.as_str()) {
            return Err(Failure::WriteUnknown);
        }
        fs::remove_file(root.join(self.name())).map_err(|_| Failure::WriteUnknown)
    }
}
