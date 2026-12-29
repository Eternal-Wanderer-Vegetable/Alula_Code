//! A remote catalog belongs to one physical checkout and its common config.
use super::{field, file, line};
use crate::scan::physical;
use sha2::{Digest, Sha256};
use std::{
    io::ErrorKind,
    path::{Path, PathBuf},
    sync::atomic::AtomicBool,
};

fn absent(path: &Path) -> bool {
    matches!(path.symlink_metadata(), Err(e) if e.kind() == ErrorKind::NotFound)
}

fn common(root: &Path) -> Option<PathBuf> {
    if physical(root)? != root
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
        return None;
    }
    let marker = root.join(".git");
    if physical(&marker)? != marker {
        return None;
    }
    let common = if marker.symlink_metadata().ok()?.is_dir() {
        marker
    } else {
        // A gitfile alone cannot authorize modifying another repository.
        // Bind both links, the registration directory and the common dir.
        let admin = physical(&root.join(line(&marker)?.strip_prefix("gitdir: ")?))?;
        let registrations = admin.parent()?;
        let primary = registrations.parent()?;
        if registrations.file_name()? != "worktrees"
            || primary.file_name()? != ".git"
            || root.starts_with(primary)
            || primary.starts_with(root)
            || physical(&admin.join(line(&admin.join("commondir"))?))? != primary
            || physical(&admin.join(line(&admin.join("gitdir"))?))? != marker
        {
            return None;
        }
        primary.to_owned()
    };
    absent(&common.join("commondir")).then_some(common)
}

pub(crate) fn stamp(root: &Path, writing: bool, cancelled: &AtomicBool) -> Option<String> {
    let common = common(root)?;
    let path = common.join("config");
    // Git can remove tracking refs before attempting to acquire this lock.
    // Never create or remove the lock ourselves.
    if physical(&path)? != path || writing && !absent(&common.join("config.lock")) {
        return None;
    }
    let mut hash = Sha256::new();
    field(&mut hash, root.to_str()?.as_bytes());
    field(&mut hash, path.to_str()?.as_bytes());
    file(&mut hash, &path, cancelled)?
        .then(|| format!("remote:{}", super::digest_hex(hash.finalize())))
}
