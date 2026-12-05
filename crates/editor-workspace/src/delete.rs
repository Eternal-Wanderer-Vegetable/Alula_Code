use std::fs::{self, File, Metadata};
use std::io::{self, Read, Write};
use std::path::Path;

pub const DELETE_UNDO_LIMIT: usize = 5_000_000;

fn validate(root: &str, path: &Path) -> io::Result<()> {
    let invalid_path = || io::Error::from(io::ErrorKind::InvalidInput);
    let root = Path::new(root);
    let parent = path.parent().ok_or_else(invalid_path)?;
    if !root.is_absolute() || !path.is_absolute() || path.file_name().is_none() {
        return Err(invalid_path());
    }
    // Validate the parent separately so a leaf symlink is operated on as a link.
    let relative_parent = parent.strip_prefix(root).map_err(|_| invalid_path())?;
    if parent.canonicalize()? != root.canonicalize()?.join(relative_parent) {
        return Err(invalid_path());
    }
    Ok(())
}

pub fn remove_entry(
    root: &str,
    path: &str,
    use_trash: bool,
    undo_budget: usize,
) -> io::Result<Option<Vec<u8>>> {
    let path = Path::new(path);
    validate(root, path)?;
    let metadata = path.symlink_metadata()?;
    if use_trash {
        recycle(path)?;
        return Ok(None);
    }

    let undo_budget = undo_budget.min(DELETE_UNDO_LIMIT);
    let snapshot = if metadata.is_file() && metadata.len() <= undo_budget as u64 && undo_budget > 0
    {
        read_snapshot(path, &metadata, undo_budget).ok().flatten()
    } else {
        None
    };

    #[cfg(windows)]
    let directory_link = {
        use std::os::windows::fs::FileTypeExt;
        metadata.file_type().is_symlink_dir()
    };
    #[cfg(not(windows))]
    let directory_link = false;

    if metadata.is_dir() {
        fs::remove_dir_all(path)?;
    } else if directory_link {
        fs::remove_dir(path)?;
    } else {
        fs::remove_file(path)?;
    }
    Ok(snapshot)
}

fn read_snapshot(path: &Path, metadata: &Metadata, limit: usize) -> io::Result<Option<Vec<u8>>> {
    let mut contents = Vec::with_capacity(metadata.len() as usize);
    File::open(path)?
        .take(limit as u64 + 1)
        .read_to_end(&mut contents)?;
    let current = path.symlink_metadata()?;
    Ok((contents.len() <= limit
        && current.is_file()
        && current.len() == contents.len() as u64
        && current.modified()? == metadata.modified()?)
    .then_some(contents))
}

pub fn restore_entry(root: &str, path: &str, contents: &[u8]) -> io::Result<()> {
    let path = Path::new(path);
    validate(root, path)?;
    if contents.len() > DELETE_UNDO_LIMIT {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let mut staged = tempfile::NamedTempFile::new_in(path.parent().unwrap())?;
    staged.write_all(contents)?;
    staged.as_file().sync_all()?;
    staged
        .persist_noclobber(path)
        .map_err(|error| error.error)?;
    Ok(())
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
fn recycle(path: &Path) -> io::Result<()> {
    trash::delete(path).map_err(io::Error::other)
}

#[cfg(windows)]
fn recycle(path: &Path) -> io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows::core::PCWSTR;
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::Shell::{
        FileOperation, IFileOperation, IShellItem, SHCreateItemFromParsingName, FOFX_ADDUNDORECORD,
        FOFX_EARLYFAILURE, FOFX_RECYCLEONDELETE, FOF_NOERRORUI, FOF_SILENT,
    };

    struct ComApartment;
    impl Drop for ComApartment {
        fn drop(&mut self) {
            // Balanced with a successful CoInitializeEx on this thread.
            unsafe { CoUninitialize() };
        }
    }

    let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    // The shell owns the recycling operation. An unavailable bin yields an error.
    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED)
            .ok()
            .map_err(io::Error::other)?;
        let _apartment = ComApartment;
        let operation: IFileOperation =
            CoCreateInstance(&FileOperation, None, CLSCTX_INPROC_SERVER)
                .map_err(io::Error::other)?;
        operation
            .SetOperationFlags(
                FOFX_RECYCLEONDELETE
                    | FOFX_ADDUNDORECORD
                    | FOFX_EARLYFAILURE
                    | FOF_NOERRORUI
                    | FOF_SILENT,
            )
            .map_err(io::Error::other)?;
        let item: IShellItem =
            SHCreateItemFromParsingName(PCWSTR(wide.as_ptr()), None).map_err(io::Error::other)?;
        operation
            .DeleteItem(&item, None)
            .map_err(io::Error::other)?;
        operation.PerformOperations().map_err(io::Error::other)?;
        if operation
            .GetAnyOperationsAborted()
            .map_err(io::Error::other)?
            .as_bool()
            || !matches!(path.symlink_metadata(), Err(error) if error.kind() == io::ErrorKind::NotFound)
        {
            return Err(io::Error::other(
                "The Windows Recycle Bin did not accept the item",
            ));
        }
    }
    Ok(())
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
fn recycle(_path: &Path) -> io::Result<()> {
    Err(io::ErrorKind::Unsupported.into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn permanent_delete_and_restore_preserve_bytes_and_reject_collisions() {
        let fixture = tempfile::tempdir().unwrap();
        let root = fixture.path().to_str().unwrap();
        let path = fixture.path().join("document-🐙.txt");
        let path = path.to_str().unwrap();
        let original = b"\xef\xbb\xbfhello\r\n\x00";
        fs::write(path, original).unwrap();
        let contents = remove_entry(root, path, false, DELETE_UNDO_LIMIT)
            .unwrap()
            .unwrap();
        assert_eq!(contents, original);
        assert!(!Path::new(path).exists());

        fs::write(path, b"replacement").unwrap();
        assert_eq!(
            restore_entry(root, path, &contents).unwrap_err().kind(),
            io::ErrorKind::AlreadyExists,
        );
        assert_eq!(fs::read(path).unwrap(), b"replacement");
        fs::remove_file(path).unwrap();
        restore_entry(root, path, &contents).unwrap();
        assert_eq!(fs::read(path).unwrap(), original);

        assert_eq!(remove_entry(root, path, false, 1).unwrap(), None);
        assert!(!Path::new(path).exists());
        assert!(remove_entry(root, root, false, 0).is_err());
        assert!(Path::new(root).is_dir());
    }

    #[cfg(unix)]
    #[test]
    fn directory_links_can_be_removed_without_entering_their_targets() {
        let fixture = tempfile::tempdir().unwrap();
        let outside = tempfile::tempdir().unwrap();
        let preserved = outside.path().join("keep.txt");
        fs::write(&preserved, b"keep").unwrap();
        let root = fixture.path().to_str().unwrap();
        let link = fixture.path().join("link");
        std::os::unix::fs::symlink(outside.path(), &link).unwrap();
        assert!(remove_entry(root, link.join("keep.txt").to_str().unwrap(), false, 0).is_err());
        remove_entry(root, link.to_str().unwrap(), false, 0).unwrap();
        assert!(link.symlink_metadata().is_err());
        assert_eq!(fs::read(preserved).unwrap(), b"keep");
    }
}
