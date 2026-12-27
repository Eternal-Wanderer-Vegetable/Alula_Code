//! Only Git's own ordinary message files may cross the terminal bridge.
//! Retain a handle during the interaction so a replacement cannot recycle
//! its file ID, and never open a candidate with truncate/create semantics.
use super::{invalid, MESSAGE_LIMIT};
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Read, Seek, Write},
    path::{Component, Path, PathBuf},
    time::SystemTime,
};

pub(super) struct Editor {
    root: PathBuf,
    target: PathBuf,
    original: File,
    stamp: Stamp,
    pub text: String,
}

#[derive(PartialEq)]
struct Stamp {
    identity: (u64, u64),
    modified: SystemTime,
    size: u64,
}

impl Editor {
    pub fn open(root: &Path, supplied: &Path) -> io::Result<Self> {
        if supplied
            .components()
            .any(|part| matches!(part, Component::ParentDir))
        {
            return Err(invalid());
        }
        let path = std::env::current_dir()?.join(supplied);
        let dir = path.parent().ok_or_else(invalid)?;
        if dir.file_name().is_none_or(|name| name != ".git")
            || dir.parent().ok_or_else(invalid)?.canonicalize()? != root
            || !matches!(
                path.file_name().and_then(|s| s.to_str()),
                Some("COMMIT_EDITMSG" | "MERGE_MSG")
            )
        {
            return Err(invalid());
        }
        // Do not re-use an argument containing a second spelling of the
        // workspace (for example a symlink to an ancestor of the root).
        let path = root
            .join(".git")
            .join(path.file_name().ok_or_else(invalid)?);
        let mut original = open_file(root, &path, false)?;
        let snapshot = stamp(&original)?;
        let text = read_text(&mut original)?;
        if stamp(&original)? != snapshot || stamp(&open_file(root, &path, false)?)? != snapshot {
            return Err(invalid());
        }
        Ok(Self {
            root: root.to_owned(),
            target: path,
            original,
            stamp: snapshot,
            text,
        })
    }

    pub fn write(&mut self, answer: &str) -> io::Result<()> {
        let mut current = open_file(&self.root, &self.target, true)?;
        if stamp(&self.original)? != self.stamp
            || stamp(&current)? != self.stamp
            || read_text(&mut current)? != self.text
            || stamp(&current)? != self.stamp
            || stamp(&open_file(&self.root, &self.target, false)?)? != self.stamp
        {
            return Err(invalid());
        }
        if answer == self.text {
            return Ok(());
        }
        // No plaintext side file. On an I/O error restore the original bytes
        // through the same checked handle, never by reopening the path.
        if let Err(error) = replace(&mut current, answer) {
            let _ = replace(&mut current, &self.text);
            return Err(error);
        }
        Ok(())
    }
}

fn open_file(root: &Path, path: &Path, write: bool) -> io::Result<File> {
    let git = root.join(".git");
    let dir = git.symlink_metadata()?;
    let target = path.symlink_metadata()?;
    if !dir.is_dir()
        || !target.is_file()
        || git.canonicalize()? != git
        || path.canonicalize()? != git.join(path.file_name().ok_or_else(invalid)?)
    {
        return Err(invalid());
    }
    let mut options = OpenOptions::new();
    options.read(true).write(write);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
        use windows_sys::Win32::Storage::FileSystem::{
            FILE_ATTRIBUTE_REPARSE_POINT, FILE_FLAG_OPEN_REPARSE_POINT, FILE_SHARE_READ,
        };
        if (dir.file_attributes() | target.file_attributes()) & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
            return Err(invalid());
        }
        options.custom_flags(FILE_FLAG_OPEN_REPARSE_POINT);
        if write {
            options.share_mode(FILE_SHARE_READ);
        }
    }
    options.open(path)
}

fn read_text(file: &mut File) -> io::Result<String> {
    let mut text = String::new();
    file.take(MESSAGE_LIMIT as u64 + 1)
        .read_to_string(&mut text)?;
    if text.len() > MESSAGE_LIMIT || text.contains('\0') {
        return Err(invalid());
    }
    Ok(text)
}

fn replace(file: &mut File, text: &str) -> io::Result<()> {
    file.rewind()?;
    file.write_all(text.as_bytes())?;
    file.set_len(text.len() as u64)?;
    file.sync_data()
}

fn stamp(file: &File) -> io::Result<Stamp> {
    let meta = file.metadata()?;
    if !meta.is_file() || meta.permissions().readonly() || meta.len() > MESSAGE_LIMIT as u64 {
        return Err(invalid());
    }
    Ok(Stamp {
        identity: identity(file, &meta)?,
        modified: meta.modified()?,
        size: meta.len(),
    })
}

#[cfg(unix)]
fn identity(_file: &File, meta: &fs::Metadata) -> io::Result<(u64, u64)> {
    use std::os::unix::fs::MetadataExt;
    if meta.nlink() != 1 {
        return Err(invalid());
    }
    Ok((meta.dev(), meta.ino()))
}

#[cfg(windows)]
fn identity(file: &File, _meta: &fs::Metadata) -> io::Result<(u64, u64)> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        GetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION, FILE_ATTRIBUTE_REPARSE_POINT,
    };
    let mut info = BY_HANDLE_FILE_INFORMATION::default();
    // SAFETY: the File owns this handle and the output is a live local.
    if unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } == 0 {
        return Err(io::Error::last_os_error());
    }
    if info.nNumberOfLinks != 1 || info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
        return Err(invalid());
    }
    Ok((
        u64::from(info.dwVolumeSerialNumber),
        u64::from(info.nFileIndexHigh) << 32 | u64::from(info.nFileIndexLow),
    ))
}
