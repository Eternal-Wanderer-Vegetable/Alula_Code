//! Move one tracked file, leaving Git in charge of the worktree and index.
use super::line;
use crate::{discard::Discard, execute, Failure, Invocation};
use std::{
    fs::Metadata,
    io::ErrorKind,
    path::{Path, PathBuf},
    sync::atomic::AtomicBool,
};

pub(super) fn valid(path: &str) -> bool {
    path.len() <= 4096
        && !path.contains('\0')
        && path.split('/').all(|part| {
            !matches!(part, "" | "." | "..")
                && !part.eq_ignore_ascii_case(".git")
                && !(cfg!(windows)
                    && (part.contains(['\\', ':'])
                        || part.ends_with(['.', ' '])
                        || part.eq_ignore_ascii_case("git~1")))
        })
}

pub(crate) fn paths(args: &[String]) -> Option<(&str, &str)> {
    match args {
        [op, sep, from, to]
            if op == "mv" && sep == "--" && from != to && valid(from) && valid(to) =>
        {
            Some((from, to))
        }
        _ => None,
    }
}

const INDEX: [&str; 5] = ["--literal-pathspecs", "ls-files", "--stage", "-z", "--"];

pub(crate) fn index_query(args: &[String]) -> bool {
    args.len() == 7 && args[..5] == INDEX && valid(&args[5]) && valid(&args[6])
}

pub(super) fn plain(path: &Path) -> Option<Metadata> {
    let meta = path.symlink_metadata().ok()?;
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return None;
        }
    }
    Some(meta)
}

// A copied gitfile must not redirect a move into another worktree's index.
pub(super) fn repository(root: &Path) -> Option<()> {
    if !plain(root)?.is_dir() {
        return None;
    }
    let marker = root.join(".git");
    let admin = if plain(&marker)?.is_dir() {
        marker
    } else {
        let admin = root.join(line(&marker)?.strip_prefix("gitdir: ")?);
        let backlink = admin.join(line(&admin.join("gitdir"))?);
        if backlink.canonicalize().ok()? != marker.canonicalize().ok()? {
            return None;
        }
        admin
    };
    plain(&admin.join("index"))?.is_file().then_some(())
}

pub(super) fn endpoint(root: &Path, path: &str) -> Option<PathBuf> {
    let mut dir = root.to_owned();
    let mut parts = path.split('/').peekable();
    while let Some(part) = parts.next() {
        dir.push(part);
        if parts.peek().is_none() {
            return Some(dir);
        }
        if !plain(&dir)?.is_dir()
            || !matches!(dir.join(".git").symlink_metadata(), Err(e) if e.kind() == ErrorKind::NotFound)
            || (dir.join("HEAD").is_file()
                && dir.join("objects").is_dir()
                && dir.join("refs").is_dir())
        {
            return None;
        }
    }
    None
}

fn safe(root: &Path, from: &str, to: &str) -> Option<()> {
    repository(root)?;
    let source = endpoint(root, from)?;
    let target = endpoint(root, to)?;
    if !plain(&source)?.is_file() {
        return None;
    }
    match target.symlink_metadata() {
        Err(e) if e.kind() == ErrorKind::NotFound => Some(()),
        // On a case-insensitive volume both spellings can already resolve.
        // Compare names on disk, not just file IDs (two hard links can differ).
        Ok(_)
            if source.parent() == target.parent()
                && from.to_lowercase() == to.to_lowercase()
                && plain(&target)?.is_file()
                && source.canonicalize().ok()? == target.canonicalize().ok()? =>
        {
            Some(())
        }
        _ => None,
    }
}

// A target's parent may be a directory on disk but a staged file in Git.
// Git mv can then silently evict that index entry. Check the bounded index
// projection, since querying only the two endpoints misses such ancestors.
fn compatible_index(rows: &[u8], from: &str, to: &str) -> bool {
    let mut found = false;
    let mut target = to.to_owned();
    if cfg!(any(windows, target_os = "macos")) {
        target = target.to_lowercase();
    }
    let target = Path::new(&target);
    for row in rows.split(|&b| b == 0).filter(|r| !r.is_empty()) {
        let Some(tab) = row.iter().position(|&b| b == b'\t') else {
            return false;
        };
        let header = &row[..tab];
        let name = &row[tab + 1..];
        if name == from.as_bytes() {
            if found
                || !header.ends_with(b" 0")
                || !(header.starts_with(b"H 100644 ") || header.starts_with(b"H 100755 "))
            {
                return false;
            }
            found = true;
            continue;
        }
        // Even a non-UTF-8 child can occupy a valid destination directory.
        let path = String::from_utf8_lossy(name);
        let folded;
        let other = if cfg!(any(windows, target_os = "macos")) {
            folded = path.to_lowercase();
            Path::new(&folded)
        } else {
            Path::new(path.as_ref())
        };
        if target.starts_with(other) || other.starts_with(target) {
            return false;
        }
    }
    found
}

pub(crate) fn check(
    request: &Invocation,
    from: &str,
    to: &str,
    cancelled: &AtomicBool,
) -> Result<Option<String>, Failure> {
    safe(&request.root, from, to).ok_or(Failure::WriteChanged)?;
    let index = execute(
        Invocation {
            executable: request.executable.clone(),
            root: request.root.clone(),
            args: super::STAGED.map(String::from).into(),
            timeout_ms: request.timeout_ms.min(5000),
        },
        cancelled,
    )?;
    if index.exit_code != 0 || !compatible_index(&index.stdout, from, to) {
        return Err(Failure::WriteChanged);
    }
    let stamp = Discard::Inspect(from).receipt(request, cancelled);
    safe(&request.root, from, to).ok_or(Failure::WriteChanged)?;
    Ok(stamp)
}

#[cfg(test)]
#[test]
fn indexed_non_utf8_child_still_blocks_a_move_onto_its_directory() {
    let index = b"H 100644 abc 0\tsource\0H 100644 def 0\tfolder/\xff\0";
    assert!(!compatible_index(index, "source", "folder"));
    assert!(compatible_index(index, "source", "folder/sibling"));
}
