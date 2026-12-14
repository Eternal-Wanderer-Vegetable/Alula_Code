//! 本地工作区文件元数据、目录枚举与文本读取。

mod copy;
mod delete;
mod resource_edit;
pub use copy::copy_entry;
pub use delete::{remove_entry, restore_entry, DELETE_UNDO_LIMIT};
pub use resource_edit::{ResourceEdit, ResourceEditTransaction};

use editor_doc::{DecodeError, DecodedTextFile, TextEncoding};
use serde::Serialize;
use std::io;
use std::path::{Component, Path};
use std::time::UNIX_EPOCH;

#[derive(Debug, Clone, Serialize)]
pub struct DirEntry {
    pub name: String,
    /// 完整路径（UI 直接用于下一层枚举/打开）
    pub path: String,
    pub is_dir: bool,
    pub size: u64,
}

#[derive(Debug, Clone, Copy, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum FileKind {
    File,
    Directory,
    Other,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileStat {
    pub kind: FileKind,
    pub size: u64,
    pub modified_ms: Option<i64>,
    pub readonly: bool,
    pub is_symlink: bool,
}

#[derive(Debug)]
pub enum WorkspaceError {
    NotFound(String),
    NotADirectory(String),
    IsADirectory(String),
    PermissionDenied(String),
    BinaryFile(String),
    UnsupportedEncoding(String, String),
    Io(String),
}

impl std::fmt::Display for WorkspaceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            WorkspaceError::NotFound(p) => write!(f, "路径不存在: {p}"),
            WorkspaceError::NotADirectory(p) => write!(f, "不是目录: {p}"),
            WorkspaceError::IsADirectory(p) => write!(f, "路径是目录: {p}"),
            WorkspaceError::PermissionDenied(p) => write!(f, "权限被拒绝: {p}"),
            WorkspaceError::BinaryFile(p) => write!(f, "二进制文件（MVP 暂不支持）: {p}"),
            WorkspaceError::UnsupportedEncoding(p, detail) => {
                write!(f, "不支持或无法识别文件编码 ({p}): {detail}")
            }
            WorkspaceError::Io(e) => write!(f, "IO 错误: {e}"),
        }
    }
}

fn entry_path(dir: &Path, name: &std::ffi::OsStr) -> Option<String> {
    dir.join(name).to_str().map(|s| s.to_string())
}

fn workspace_io_error(path: &str, error: io::Error) -> WorkspaceError {
    match error.kind() {
        io::ErrorKind::NotFound => WorkspaceError::NotFound(path.to_string()),
        io::ErrorKind::NotADirectory => WorkspaceError::NotADirectory(path.to_string()),
        io::ErrorKind::IsADirectory => WorkspaceError::IsADirectory(path.to_string()),
        io::ErrorKind::PermissionDenied => WorkspaceError::PermissionDenied(path.to_string()),
        _ => WorkspaceError::Io(error.to_string()),
    }
}

/// 获取本地元数据。符号链接使用目标的元数据，同时保留链接标记。
pub fn stat(path: &str) -> Result<FileStat, WorkspaceError> {
    let link = std::fs::symlink_metadata(path).map_err(|error| workspace_io_error(path, error))?;
    let is_symlink = link.is_symlink();
    let metadata = if is_symlink {
        std::fs::metadata(path).map_err(|error| workspace_io_error(path, error))?
    } else {
        link
    };
    let kind = if metadata.is_file() {
        FileKind::File
    } else if metadata.is_dir() {
        FileKind::Directory
    } else {
        FileKind::Other
    };
    let modified_ms = metadata.modified().ok().and_then(|time| {
        let millis = match time.duration_since(UNIX_EPOCH) {
            Ok(duration) => duration.as_millis() as i128,
            Err(error) => -(error.duration().as_millis() as i128),
        };
        i64::try_from(millis).ok()
    });
    Ok(FileStat {
        kind,
        size: metadata.len(),
        modified_ms,
        readonly: metadata.permissions().readonly(),
        is_symlink,
    })
}

/// Create an empty file or directory beneath an existing parent without replacing a resource.
/// Existing intermediate directories can be reused.
pub fn create_entry(parent: &str, relative: &str, directory: bool) -> io::Result<()> {
    let mut target = Path::new(parent).to_path_buf();
    let relative = Path::new(relative);
    let (Some(leaf), Some(ancestors)) = (relative.file_name(), relative.parent()) else {
        return Err(io::ErrorKind::InvalidInput.into());
    };
    if !relative
        .components()
        .all(|component| matches!(component, Component::Normal(_)))
    {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    if !std::fs::metadata(&target)?.is_dir() {
        return Err(io::ErrorKind::NotADirectory.into());
    }

    for component in ancestors.components() {
        target.push(component);
        match std::fs::create_dir(&target) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                if !std::fs::metadata(&target)?.is_dir() {
                    return Err(io::ErrorKind::NotADirectory.into());
                }
            }
            Err(error) => return Err(error),
        }
    }
    target.push(leaf);
    if directory {
        std::fs::create_dir(target)
    } else {
        std::fs::File::create_new(target).map(drop)
    }
}

/// Rename a sibling entry atomically, preserving any existing destination.
pub fn rename_entry(source: &str, name: &str) -> io::Result<()> {
    let source = Path::new(source);
    let name_path = Path::new(name);
    if name_path.file_name() != Some(name_path.as_os_str())
        || name.contains('\0')
        || (cfg!(windows) && name.contains(':'))
    {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let Some(parent) = source.parent() else {
        return Err(io::ErrorKind::InvalidInput.into());
    };
    let Some(old_name) = source.file_name() else {
        return Err(io::ErrorKind::InvalidInput.into());
    };
    if old_name == name_path.as_os_str() {
        return std::fs::symlink_metadata(source).map(drop);
    }
    rename_without_replace(source, &parent.join(name_path))
}

/// Move a local entry without replacing the destination.
pub fn move_entry(source: &str, destination: &str) -> io::Result<()> {
    let entry_path = |value: &str| {
        let path = Path::new(value);
        path.is_absolute()
            && path
                .file_name()
                .is_some_and(|name| !cfg!(windows) || !name.to_string_lossy().contains(':'))
            && !value.contains('\0')
    };
    if !entry_path(source) || !entry_path(destination) {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let source = Path::new(source);
    let destination = Path::new(destination);
    if source.as_os_str() == destination.as_os_str() {
        return std::fs::symlink_metadata(source).map(drop);
    }
    rename_without_replace(source, destination)
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
fn rename_without_replace(source: &Path, target: &Path) -> io::Result<()> {
    use rustix::fs::{renameat_with, RenameFlags, CWD};

    renameat_with(CWD, source, CWD, target, RenameFlags::NOREPLACE).map_err(Into::into)
}

#[cfg(windows)]
fn rename_without_replace(source: &Path, target: &Path) -> io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::MoveFileExW;

    // Canonicalize only the parent to keep link entries and the requested case.
    let encode = |path: &Path| -> io::Result<Vec<u16>> {
        Ok(path
            .parent()
            .unwrap()
            .canonicalize()?
            .join(path.file_name().unwrap())
            .as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect())
    };
    let source = encode(source)?;
    let target = encode(target)?;
    // Both buffers are NUL-terminated and live through the call.
    if unsafe { MoveFileExW(source.as_ptr(), target.as_ptr(), 0) } == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
fn rename_without_replace(_source: &Path, _target: &Path) -> io::Result<()> {
    Err(io::ErrorKind::Unsupported.into())
}

/// 枚举目录（目录在前，其余按名称不区分大小写排序）。
pub fn list_dir(path: &str) -> Result<Vec<DirEntry>, WorkspaceError> {
    let dir = Path::new(path);
    let read = std::fs::read_dir(dir).map_err(|error| workspace_io_error(path, error))?;
    let mut entries = Vec::new();
    for e in read {
        let e = e.map_err(|error| workspace_io_error(path, error))?;
        let name_os = e.file_name();
        let Some(path_str) = entry_path(dir, &name_os) else {
            continue;
        };
        let mut meta = e
            .metadata()
            .map_err(|error| workspace_io_error(&path_str, error))?;
        if meta.is_symlink() {
            match std::fs::metadata(e.path()) {
                Ok(target) => meta = target,
                // Keep a dangling link visible and report NotFound when opened.
                Err(error) if error.kind() == io::ErrorKind::NotFound => {}
                Err(_) => continue,
            }
        }
        let name = name_os.to_string_lossy().to_string();
        entries.push(DirEntry {
            name,
            path: path_str,
            is_dir: meta.is_dir(),
            size: meta.len(),
        });
    }
    entries.sort_by(|a, b| {
        b.is_dir
            .cmp(&a.is_dir)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    Ok(entries)
}

/// 读取受支持的文本编码并保留编码、BOM 与 EOL 元数据。
pub fn read_file_document(
    path: &str,
    encoding_override: Option<TextEncoding>,
) -> Result<DecodedTextFile, WorkspaceError> {
    let bytes = std::fs::read(path).map_err(|error| {
        // Windows reports access denied when opening a directory as a file.
        if cfg!(windows)
            && error.kind() == io::ErrorKind::PermissionDenied
            && Path::new(path).is_dir()
        {
            WorkspaceError::IsADirectory(path.to_string())
        } else {
            workspace_io_error(path, error)
        }
    })?;
    editor_doc::decode_file(&bytes, encoding_override).map_err(|error| match error {
        DecodeError::BinaryContent => WorkspaceError::BinaryFile(path.to_string()),
        DecodeError::UnsupportedEncoding(detail) | DecodeError::InvalidData(detail) => {
            WorkspaceError::UnsupportedEncoding(path.to_string(), detail)
        }
    })
}

/// 读取受支持编码的文本并返回规范 LF 内容。
pub fn read_file(path: &str) -> Result<String, WorkspaceError> {
    read_file_document(path, None).map(|document| document.text)
}

pub fn exists(path: &str) -> bool {
    Path::new(path).exists()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmpdir(name: &str) -> tempfile::TempDir {
        tempdir_named(name)
    }

    #[test]
    fn create_nested_entries_without_replacing_existing_resources() {
        let root = tempfile::tempdir().unwrap();
        let base = root.path().to_str().unwrap();
        create_entry(base, "nested/deep", true).unwrap();
        create_entry(base, "nested/deep/文档🐙.txt", false).unwrap();
        let file = root.path().join("nested/deep/文档🐙.txt");
        assert_eq!(std::fs::metadata(&file).unwrap().len(), 0);
        std::fs::write(&file, "original").unwrap();

        for (path, directory, kind) in [
            (
                "nested/deep/文档🐙.txt",
                false,
                io::ErrorKind::AlreadyExists,
            ),
            ("nested/deep", true, io::ErrorKind::AlreadyExists),
            (
                "nested/deep/文档🐙.txt/blocked",
                false,
                io::ErrorKind::NotADirectory,
            ),
            ("new/../outside.txt", false, io::ErrorKind::InvalidInput),
        ] {
            assert_eq!(
                create_entry(base, path, directory).unwrap_err().kind(),
                kind
            );
        }
        assert_eq!(std::fs::read(file).unwrap(), b"original");
        assert!(!root.path().join("new").exists());
        assert!(!root.path().join("outside.txt").exists());
    }

    fn tempdir_named(_name: &str) -> tempfile::TempDir {
        tempfile::tempdir().unwrap()
    }

    #[test]
    fn list_dir_sorted_dirs_first_and_metadata() {
        let td = tmpdir("ws-list");
        let root = td.path();
        std::fs::create_dir(root.join("zdir")).unwrap();
        std::fs::create_dir(root.join("adir")).unwrap();
        std::fs::write(root.join("m.txt"), "hello").unwrap();

        let entries = list_dir(root.to_str().unwrap()).unwrap();
        assert_eq!(entries.len(), 3);
        // 目录在前
        assert!(entries[0].is_dir && entries[1].is_dir);
        assert_eq!(entries[0].name, "adir");
        assert_eq!(entries[1].name, "zdir");
        let file = entries.iter().find(|e| e.name == "m.txt").unwrap();
        assert!(!file.is_dir);
        assert_eq!(file.size, 5);
        assert!(file.path.contains("m.txt"));
    }

    #[test]
    fn list_dir_errors() {
        assert!(matches!(
            list_dir("Z:/definitely/not/here"),
            Err(WorkspaceError::NotFound(_)) | Err(WorkspaceError::Io(_))
        ));
    }

    #[cfg(unix)]
    #[test]
    fn lists_linked_directories_and_reads_linked_files() {
        use std::os::unix::fs::symlink;

        let td = tmpdir("ws-symlink");
        let root = td.path();
        std::fs::create_dir(root.join("dir")).unwrap();
        std::fs::write(root.join("中文 100%25 #.txt"), "linked file").unwrap();
        symlink("dir", root.join("dir-link")).unwrap();
        symlink("中文 100%25 #.txt", root.join("file-link")).unwrap();
        symlink("missing", root.join("dangling")).unwrap();

        let entries = list_dir(root.to_str().unwrap()).unwrap();
        let dir = entries
            .iter()
            .find(|entry| entry.name == "dir-link")
            .unwrap();
        assert!(dir.is_dir);
        assert_eq!(dir.path, root.join("dir-link").to_str().unwrap());
        let file = entries
            .iter()
            .find(|entry| entry.name == "file-link")
            .unwrap();
        assert_eq!(file.size, 11);
        assert_eq!(read_file(&file.path).unwrap(), "linked file");
        let dangling = entries
            .iter()
            .find(|entry| entry.name == "dangling")
            .unwrap();
        assert!(matches!(
            read_file(&dangling.path),
            Err(WorkspaceError::NotFound(_))
        ));
    }

    #[cfg(unix)]
    #[test]
    fn inaccessible_paths_report_permission_denied() {
        use std::os::unix::fs::PermissionsExt;

        let td = tmpdir("ws-permission");
        let directory = td.path().join("restricted");
        std::fs::create_dir(&directory).unwrap();
        let file = directory.join("hidden.txt");
        std::fs::write(&file, "content").unwrap();
        std::fs::set_permissions(&directory, std::fs::Permissions::from_mode(0o000)).unwrap();
        let denied = std::fs::read_dir(&directory)
            .is_err_and(|error| error.kind() == io::ErrorKind::PermissionDenied);
        let listing = list_dir(directory.to_str().unwrap());
        let reading = read_file(file.to_str().unwrap());
        std::fs::set_permissions(&directory, std::fs::Permissions::from_mode(0o700)).unwrap();

        // A privileged test runner can still read and traverse the directory.
        if denied {
            assert!(matches!(listing, Err(WorkspaceError::PermissionDenied(_))));
            assert!(matches!(reading, Err(WorkspaceError::PermissionDenied(_))));
        }
    }

    #[test]
    fn read_file_utf8_and_binary() {
        let td = tmpdir("ws-read");
        let f = td.path().join("a.txt");
        std::fs::write(&f, "中文内容\nok").unwrap();
        assert_eq!(read_file(f.to_str().unwrap()).unwrap(), "中文内容\nok");

        let b = td.path().join("b.bin");
        std::fs::write(&b, [0x68, 0x00, 0x69]).unwrap();
        assert!(matches!(
            read_file(b.to_str().unwrap()),
            Err(WorkspaceError::BinaryFile(_))
        ));
    }

    #[test]
    fn read_file_document_detects_bom_and_line_endings() {
        let td = tmpdir("ws-read-encoded");
        let path = td.path().join("utf16.txt");
        let bytes = editor_doc::encode_file(
            "第一行\n第二行",
            editor_doc::TextFileOptions {
                encoding: TextEncoding::Utf16Le,
                bom: true,
                line_ending: editor_doc::LineEnding::CrLf,
            },
        )
        .unwrap();
        std::fs::write(&path, bytes).unwrap();

        let decoded = read_file_document(path.to_str().unwrap(), None).unwrap();
        assert_eq!(decoded.text, "第一行\n第二行");
        assert_eq!(decoded.options.encoding, TextEncoding::Utf16Le);
        assert!(decoded.options.bom);
        assert_eq!(decoded.options.line_ending, editor_doc::LineEnding::CrLf);
    }

    #[test]
    fn read_file_document_can_reopen_with_selected_encoding() {
        let td = tmpdir("ws-read-forced");
        let path = td.path().join("legacy.txt");
        let bytes = editor_doc::encode_file(
            "你好\n世界",
            editor_doc::TextFileOptions {
                encoding: TextEncoding::Gbk,
                bom: false,
                line_ending: editor_doc::LineEnding::CrLf,
            },
        )
        .unwrap();
        std::fs::write(&path, bytes).unwrap();

        let decoded = read_file_document(path.to_str().unwrap(), Some(TextEncoding::Gbk)).unwrap();
        assert_eq!(decoded.text, "你好\n世界");
        assert_eq!(decoded.options.encoding, TextEncoding::Gbk);
        assert_eq!(decoded.options.line_ending, editor_doc::LineEnding::CrLf);
    }
}
