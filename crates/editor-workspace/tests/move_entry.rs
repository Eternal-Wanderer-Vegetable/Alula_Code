#![cfg(any(windows, target_os = "linux", target_os = "macos"))]

use std::{fs, io::ErrorKind, path::Path};

fn move_file(from: &Path, to: &Path) -> std::io::Result<()> {
    editor_workspace::move_entry(from.to_str().unwrap(), to.to_str().unwrap())
}

#[test]
fn move_is_exclusive_and_reversible_for_files_and_directories() {
    let root = tempfile::tempdir().unwrap();
    let source = root.path().join("原始");
    let parent = root.path().join("parent");
    let destination = parent.join(source.file_name().unwrap());
    fs::create_dir_all(source.join("empty")).unwrap();
    fs::create_dir(&parent).unwrap();
    let data = "\u{feff}🦊\r\n".as_bytes();
    fs::write(source.join("file.txt"), data).unwrap();
    fs::create_dir(&destination).unwrap();
    fs::write(destination.join("file.txt"), b"keep me").unwrap();

    assert!(move_file(&source, &destination).is_err());
    assert_eq!(fs::read(source.join("file.txt")).unwrap(), data);
    assert_eq!(fs::read(destination.join("file.txt")).unwrap(), b"keep me");
    assert!(move_file(&source, &source.join("empty/descendant")).is_err());
    fs::remove_dir_all(&destination).unwrap();

    move_file(&source, &destination).unwrap();
    assert!(!source.exists());
    assert!(destination.join("empty").is_dir());
    assert_eq!(fs::read(destination.join("file.txt")).unwrap(), data);
    move_file(&destination, &source).unwrap();
    assert!(!destination.exists());
    assert_eq!(fs::read(source.join("file.txt")).unwrap(), data);

    let file = source.join("file.txt");
    assert_eq!(
        move_file(&file, Path::new("relative")).unwrap_err().kind(),
        ErrorKind::InvalidInput
    );
    assert!(move_file(&file, &root.path().join("missing/file.txt")).is_err());
    assert_eq!(fs::read(file).unwrap(), data);
}

#[cfg(windows)]
#[test]
fn sharing_denial_keeps_source_and_leaves_destination_absent() {
    use std::os::windows::fs::OpenOptionsExt;

    let root = tempfile::tempdir().unwrap();
    let source = root.path().join("source.txt");
    let target = root.path().join("target.txt");
    fs::write(&source, b"original").unwrap();
    let lock = fs::OpenOptions::new()
        .read(true)
        .share_mode(0)
        .open(&source)
        .unwrap();
    assert!(move_file(&source, &target).is_err());
    assert!(!target.exists());
    drop(lock);
    assert_eq!(fs::read(&source).unwrap(), b"original");
    move_file(&source, &target).unwrap();
    assert_eq!(fs::read(&target).unwrap(), b"original");
}
