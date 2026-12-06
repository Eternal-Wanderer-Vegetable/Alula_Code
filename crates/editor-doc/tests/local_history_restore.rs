use editor_doc::{restore_snapshot, SaveError};
use std::fs;
use tempfile::tempdir;

#[test]
fn restore_reuses_atomic_replacement_and_preserves_exact_snapshot_bytes() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("note 🐙.txt");
    let snapshot = dir.path().join("historical.snapshot");
    let historical = "\u{feff}🐙\r\nsecond\n".as_bytes();
    fs::write(&snapshot, historical).unwrap();
    fs::write(&path, b"current").unwrap();
    let target = path.to_str().unwrap();
    let source = snapshot.to_str().unwrap();

    assert!(matches!(
        restore_snapshot(target, source, b"changed"),
        Err(SaveError::TargetChanged(_))
    ));
    assert_eq!(fs::read(&path).unwrap(), b"current");
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 2);

    let mut permissions = fs::metadata(&path).unwrap().permissions();
    let writable = permissions.clone();
    permissions.set_readonly(true);
    fs::set_permissions(&path, permissions).unwrap();
    assert!(matches!(
        restore_snapshot(target, source, b"current"),
        Err(SaveError::ReadOnlyTarget(_))
    ));
    assert_eq!(fs::read(&path).unwrap(), b"current");
    fs::set_permissions(&path, writable).unwrap();

    restore_snapshot(target, source, b"current").unwrap();
    assert_eq!(fs::read(&path).unwrap(), historical);
    assert_eq!(fs::read(&snapshot).unwrap(), historical);
    fs::remove_file(&path).unwrap();
    assert!(restore_snapshot(target, source, historical).is_err());
    assert!(!path.exists());
}
