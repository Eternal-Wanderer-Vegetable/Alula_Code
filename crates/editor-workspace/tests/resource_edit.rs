use editor_workspace::{ResourceEdit, ResourceEditTransaction};
use std::{fs, path::PathBuf};

fn create(path: PathBuf, overwrite: bool, ignore_if_exists: bool) -> ResourceEdit {
    ResourceEdit::Create {
        path,
        overwrite,
        ignore_if_exists,
    }
}

#[test]
fn ordered_moves_recover_bytes_on_undo_and_redo() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("project");
    fs::create_dir(&root).unwrap();
    let source = root.join("file");
    let target = root.join("target");
    let nested = root.join("new/deeper/fresh");
    fs::write(&source, b"source").unwrap();
    fs::write(&target, b"target").unwrap();
    let mut edit = ResourceEditTransaction::new(vec![root.clone()]).unwrap();
    assert!(!edit.step(create(target.clone(), false, true)).unwrap());
    assert!(edit
        .step(ResourceEdit::Rename {
            source: source.clone(),
            destination: target.clone(),
            overwrite: true,
            ignore_if_exists: true,
        })
        .unwrap());
    assert!(edit.step(create(nested.clone(), false, false)).unwrap());
    assert!(edit
        .step(ResourceEdit::Delete {
            path: target.clone(),
            recursive: false,
            ignore_if_not_exists: false,
        })
        .unwrap());
    assert!(!edit
        .step(ResourceEdit::Delete {
            path: target.clone(),
            recursive: false,
            ignore_if_not_exists: true,
        })
        .unwrap());
    edit.commit().unwrap();
    assert!(!source.exists());
    assert!(!target.exists());
    assert!(nested.is_file());
    edit.replay_committed(false).unwrap();
    assert_eq!(fs::read(&source).unwrap(), b"source");
    assert_eq!(fs::read(&target).unwrap(), b"target");
    assert!(!root.join("new").exists());
    edit.replay_committed(true).unwrap();
    assert!(!target.exists());
    assert!(nested.is_file());
    fs::write(&nested, b"external change").unwrap();
    assert!(edit.replay_committed(false).is_err());
    assert_eq!(fs::read(&nested).unwrap(), b"external change");
}

#[test]
fn a_failed_step_rolls_back_prior_effects_and_never_touches_outside_paths() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("project");
    fs::create_dir_all(root.join("dir")).unwrap();
    let child = root.join("dir/child");
    let original = root.join("original");
    let outside = temp.path().join("outside");
    fs::write(&child, b"child").unwrap();
    fs::write(&original, b"original").unwrap();
    fs::write(&outside, b"outside").unwrap();
    let mut edit = ResourceEditTransaction::new(vec![root.clone()]).unwrap();
    assert!(edit.step(create(original.clone(), true, false)).unwrap());
    assert_eq!(fs::read(&original).unwrap(), b"");
    let deleted = |path: PathBuf, recursive| ResourceEdit::Delete {
        path,
        recursive,
        ignore_if_not_exists: false,
    };
    assert!(edit.step(deleted(outside.clone(), true)).is_err());
    assert!(edit.step(deleted(root.join("dir"), false)).is_err());
    assert_eq!(fs::read(&child).unwrap(), b"child");
    assert!(edit.step(deleted(root.join("dir"), true)).unwrap());
    assert!(!child.exists());
    assert!(edit.step(create(original.clone(), false, false)).is_err());
    edit.rollback().unwrap();
    assert_eq!(fs::read(&child).unwrap(), b"child");
    assert_eq!(fs::read(&original).unwrap(), b"original");
    assert_eq!(fs::read(&outside).unwrap(), b"outside");
}
