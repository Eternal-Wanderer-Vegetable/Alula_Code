use editor_doc::{restore_missing_snapshot, restore_snapshot, SaveError};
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

#[test]
fn missing_restore_preserves_empty_files_directories_and_snapshot_bytes() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("target.txt");
    let snapshot = dir.path().join("snapshot");
    let bytes = "\u{feff}🐙\r\n".as_bytes();
    fs::write(&snapshot, bytes).unwrap();
    let target = path.to_str().unwrap();
    let source = snapshot.to_str().unwrap();

    fs::write(&path, b"").unwrap();
    assert!(matches!(
        restore_missing_snapshot(target, source),
        Err(SaveError::TargetChanged(_))
    ));
    assert_eq!(fs::read(&path).unwrap(), b"");
    fs::remove_file(&path).unwrap();

    fs::create_dir(&path).unwrap();
    assert!(matches!(
        restore_missing_snapshot(target, source),
        Err(SaveError::TargetChanged(_))
    ));
    fs::remove_dir(&path).unwrap();

    restore_missing_snapshot(target, source).unwrap();
    assert_eq!(fs::read(&path).unwrap(), bytes);
    assert_eq!(fs::read(&snapshot).unwrap(), bytes);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 2);
}

#[test]
fn concurrent_missing_restore_publishes_only_once() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("target");
    let snapshot = dir.path().join("snapshot");
    fs::write(&snapshot, b"historical bytes").unwrap();
    let target = path.to_str().unwrap();
    let source = snapshot.to_str().unwrap();
    let barrier = std::sync::Barrier::new(2);
    let mut successes = 0;
    std::thread::scope(|scope| {
        let attempt = || {
            barrier.wait();
            restore_missing_snapshot(target, source)
        };
        let first = scope.spawn(attempt);
        let second = scope.spawn(attempt);
        for result in [first.join().unwrap(), second.join().unwrap()] {
            match result {
                Ok(()) => successes += 1,
                Err(SaveError::TargetChanged(_)) => {}
                other => panic!("unexpected restore result: {other:?}"),
            }
        }
    });
    assert_eq!(successes, 1);
    assert_eq!(fs::read(&path).unwrap(), b"historical bytes");
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 2);
}
