use std::fs;
use std::io::{self, ErrorKind};
use std::path::Path;

/// Stage one complete resource on the destination volume, then publish it
/// exclusively. Resolve the parent before creating any staging directories.
pub fn copy_entry(source: &str, parent: &str) -> io::Result<(String, bool)> {
    let source = Path::new(source);
    let name = source
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or(ErrorKind::InvalidInput)?;
    let parent = Path::new(parent).canonicalize()?;
    let metadata = fs::symlink_metadata(source)?;
    let directory = metadata.is_dir();
    if directory && parent.starts_with(source.canonicalize()?) {
        return Err(io::Error::new(
            ErrorKind::InvalidInput,
            "Cannot copy a directory into itself or its descendants",
        ));
    }
    let staging = tempfile::Builder::new()
        .prefix(".alula-copy-")
        .tempdir_in(&parent)?;
    let staged = staging.path().join("entry");
    copy_contents(source, &staged, metadata)?;

    let mut name = name.to_owned();
    loop {
        let target = parent.join(&name);
        // Check occupied paths including dangling links. The exclusive rename
        // also covers a competing creator after this check.
        match fs::symlink_metadata(&target) {
            Ok(_) => {}
            Err(error) if error.kind() == ErrorKind::NotFound => {
                match super::rename_without_replace(&staged, &target) {
                    Ok(()) => return Ok((name, directory)),
                    Err(error) if error.kind() == ErrorKind::AlreadyExists => {}
                    Err(error) => return Err(error),
                }
            }
            Err(error) => return Err(error),
        }
        name = next_name(&name, directory);
    }
}

fn copy_contents(source: &Path, target: &Path, metadata: fs::Metadata) -> io::Result<()> {
    if metadata.is_dir() {
        fs::create_dir(target)?;
        for entry in fs::read_dir(source)? {
            let entry = entry?;
            let source = entry.path();
            copy_contents(
                &source,
                &target.join(entry.file_name()),
                fs::symlink_metadata(&source)?,
            )?;
        }
    } else if metadata.is_file() {
        fs::copy(source, target)?;
    } else if metadata.file_type().is_symlink() {
        copy_link(source, target, &metadata)?;
    } else {
        return Err(io::Error::new(
            ErrorKind::Unsupported,
            "Unsupported resource type",
        ));
    }
    Ok(())
}

#[cfg(unix)]
fn copy_link(source: &Path, target: &Path, _metadata: &fs::Metadata) -> io::Result<()> {
    std::os::unix::fs::symlink(fs::read_link(source)?, target)
}

#[cfg(windows)]
fn copy_link(source: &Path, target: &Path, metadata: &fs::Metadata) -> io::Result<()> {
    use std::os::windows::fs::{symlink_dir, symlink_file, FileTypeExt};
    let link = fs::read_link(source)?;
    if metadata.file_type().is_symlink_dir() {
        symlink_dir(link, target)
    } else {
        symlink_file(link, target)
    }
}

#[cfg(not(any(unix, windows)))]
fn copy_link(_source: &Path, _target: &Path, _metadata: &fs::Metadata) -> io::Result<()> {
    Err(ErrorKind::Unsupported.into())
}

fn next_name(name: &str, directory: bool) -> String {
    let extension = (!directory)
        .then(|| Path::new(name).extension().and_then(|ext| ext.to_str()))
        .flatten()
        .map_or("", |ext| &name[name.len() - ext.len() - 1..]);
    let stem = &name[..name.len() - extension.len()];
    if stem.ends_with(" copy") && stem.len() > " copy".len() {
        return format!("{stem} 2{extension}");
    }
    if let Some((prefix, number)) = stem.rsplit_once(' ') {
        if prefix.ends_with(" copy")
            && prefix.len() > " copy".len()
            && !number.is_empty()
            && number.bytes().all(|byte| byte.is_ascii_digit())
        {
            match number.trim_start_matches('0').parse::<u32>() {
                Err(_) if number.bytes().all(|byte| byte == b'0') => {
                    return format!("{prefix}{extension}");
                }
                Ok(n) if n < (1 << 30) - 1 => {
                    return format!("{prefix} {}{extension}", n + 1);
                }
                _ => {}
            }
        }
    }
    format!("{stem} copy{extension}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copies_tree_bytes_without_replacing_conflicts_or_recursing_into_source() {
        let root = tempfile::tempdir().unwrap();
        let source = root.path().join("dir.v1");
        fs::create_dir_all(source.join("nested")).unwrap();
        fs::create_dir(source.join("empty")).unwrap();
        fs::write(source.join("nested/bytes"), [0, 255, 13, 10]).unwrap();
        fs::write(root.path().join("dir.v1 copy"), b"occupied").unwrap();
        let copied = copy_entry(source.to_str().unwrap(), root.path().to_str().unwrap()).unwrap();
        assert_eq!(copied, ("dir.v1 copy 2".into(), true));
        let target = root.path().join(copied.0);
        assert!(target.join("empty").is_dir());
        assert_eq!(
            fs::read(target.join("nested/bytes")).unwrap(),
            [0, 255, 13, 10]
        );
        assert_eq!(
            fs::read(root.path().join("dir.v1 copy")).unwrap(),
            b"occupied"
        );
        assert_eq!(
            copy_entry(
                source.to_str().unwrap(),
                source.join("nested").to_str().unwrap()
            )
            .unwrap_err()
            .kind(),
            ErrorKind::InvalidInput
        );
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn denied_descendant_does_not_publish_a_partial_tree() {
        use std::os::unix::fs::PermissionsExt;

        let root = tempfile::tempdir().unwrap();
        let source = root.path().join("src");
        let destination = root.path().join("dest");
        fs::create_dir(&source).unwrap();
        fs::create_dir(&destination).unwrap();
        fs::write(source.join("ok"), b"payload").unwrap();
        let denied = source.join("denied");
        fs::write(&denied, b"source remains").unwrap();
        fs::set_permissions(&denied, fs::Permissions::from_mode(0o000)).unwrap();
        // Root can legitimately read the fixture despite its permissions.
        if fs::File::open(&denied).is_ok() {
            return;
        }
        assert_eq!(
            copy_entry(source.to_str().unwrap(), destination.to_str().unwrap())
                .unwrap_err()
                .kind(),
            ErrorKind::PermissionDenied
        );
        assert_eq!(fs::read_dir(&destination).unwrap().count(), 0);
        fs::set_permissions(&denied, fs::Permissions::from_mode(0o600)).unwrap();
        assert_eq!(fs::read(&denied).unwrap(), b"source remains");
    }

    #[cfg(windows)]
    #[test]
    fn locked_source_does_not_publish_a_partial_file() {
        use std::os::windows::fs::OpenOptionsExt;

        let root = tempfile::tempdir().unwrap();
        let source = root.path().join("locked.txt");
        let destination = root.path().join("dest");
        fs::write(&source, b"source remains").unwrap();
        fs::create_dir(&destination).unwrap();
        let lock = fs::OpenOptions::new()
            .read(true)
            .share_mode(0)
            .open(&source)
            .unwrap();
        assert!(copy_entry(source.to_str().unwrap(), destination.to_str().unwrap()).is_err());
        assert_eq!(fs::read_dir(&destination).unwrap().count(), 0);
        drop(lock);
        assert_eq!(fs::read(&source).unwrap(), b"source remains");
    }
}
