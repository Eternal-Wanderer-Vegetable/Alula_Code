//! Discover candidate worktrees off the UI thread. Git still validates each
//! distinct marker before the workbench publishes a repository.
use serde::{Deserialize, Serialize};
use std::{
    collections::{HashSet, VecDeque},
    fs,
    path::{Component, Path, PathBuf},
    sync::atomic::{AtomicBool, Ordering},
};

const ROOTS: usize = 64;
const REPOSITORIES: usize = 64;
const DIRECTORIES: usize = 4096;
const ENTRIES: usize = 65_536;
const CONFIG_PATHS: usize = 128;

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanFolder {
    path: PathBuf,
    depth: i32,
    skip: Vec<String>,
    include: Vec<PathBuf>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanOptions {
    folders: Vec<ScanFolder>,
    ignored: Vec<PathBuf>,
    active_file: Option<PathBuf>,
    detect_editor: bool,
}

#[derive(Default, Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct ScanResult {
    candidates: Vec<PathBuf>,
    // Keep input positions even for missing folders. Resource settings on
    // the Dart side must stay paired with their canonical workspace root.
    workspace_roots: Vec<Option<PathBuf>>,
    active_file: Option<PathBuf>,
    directories: usize,
    entries: usize,
    truncated: bool,
}

pub(crate) fn physical(path: &Path) -> Option<PathBuf> {
    if !path.is_absolute() {
        return None;
    }
    let resolved = path.canonicalize().ok()?;
    let name = resolved.to_str()?;
    // std returns a verbatim Windows path, while Git returns a DOS/UNC path.
    if cfg!(windows) {
        if let Some(remote) = name.strip_prefix(r"\\?\UNC\") {
            return Some(PathBuf::from(format!(r"\\{remote}")));
        }
        if let Some(local) = name.strip_prefix(r"\\?\") {
            return Some(PathBuf::from(local));
        }
    }
    Some(resolved)
}

fn key(path: &Path) -> PathBuf {
    if cfg!(any(windows, target_os = "macos")) {
        return PathBuf::from(path.to_string_lossy().to_lowercase());
    }
    path.into()
}

fn marker(dir: &Path) -> bool {
    let git = dir.join(".git");
    git.metadata().is_ok_and(|m| m.is_file() || m.is_dir())
}

fn nearest(dir: &Path) -> Option<&Path> {
    dir.ancestors().find(|p| marker(p))
}

#[derive(Default)]
struct Inventory {
    result: ScanResult,
    excluded: HashSet<PathBuf>,
    seen: HashSet<PathBuf>,
}

impl Inventory {
    fn add(&mut self, dir: &Path) {
        let id = key(dir);
        if self.excluded.contains(&id) || self.seen.contains(&id) {
            return;
        }
        if self.result.candidates.len() == REPOSITORIES {
            self.result.truncated = true;
            return;
        }
        self.seen.insert(id);
        self.result.candidates.push(dir.to_owned());
    }
}

pub fn scan(options: ScanOptions, cancelled: &AtomicBool) -> Option<ScanResult> {
    let live = || !cancelled.load(Ordering::Acquire);
    let mut inventory = Inventory::default();
    let mut roots = Vec::new();
    inventory.result.truncated =
        options.folders.len() > ROOTS || options.ignored.len() > CONFIG_PATHS;
    for mut folder in options.folders.into_iter().take(ROOTS) {
        if !live() {
            return None;
        }
        let resolved = physical(&folder.path).filter(|p| p.is_dir());
        inventory.result.workspace_roots.push(resolved.clone());
        let Some(root) = resolved else {
            continue;
        };
        if folder.include.len() > CONFIG_PATHS || folder.skip.len() > CONFIG_PATHS {
            inventory.result.truncated = true;
        }
        folder.skip.truncate(CONFIG_PATHS);
        folder.include.truncate(CONFIG_PATHS);
        folder.path = root;
        roots.push(folder);
    }
    for path in options.ignored.iter().take(CONFIG_PATHS) {
        // Absolute paths apply globally. Relative paths use each workspace root.
        if path.is_absolute() {
            if let Some(ignored) = physical(path) {
                inventory.excluded.insert(key(&ignored));
            }
            continue;
        }
        for folder in &roots {
            if !live() {
                return None;
            }
            if let Some(ignored) = physical(&folder.path.join(path)) {
                inventory.excluded.insert(key(&ignored));
            }
        }
    }
    // Reserve priority for workspace roots and the active document before
    // allowing a large directory tree to consume the traversal budget.
    for folder in &roots {
        if !live() {
            return None;
        }
        if let Some(repo) = nearest(&folder.path) {
            inventory.add(repo);
        } else if std::env::var_os("GIT_DIR").is_some()
            || std::env::var_os("GIT_WORK_TREE").is_some()
        {
            inventory.add(&folder.path);
        }
    }
    if let Some(file) = options.active_file.as_deref().and_then(physical) {
        // Like the editor listener in the reference model, only add a
        // candidate for an editor that does not already have an owner.
        if options.detect_editor
            && !inventory
                .result
                .candidates
                .iter()
                .any(|p| file.starts_with(p))
            && (roots.is_empty() || roots.iter().any(|f| file.starts_with(&f.path)))
        {
            if let Some(repo) = file.parent().and_then(nearest) {
                inventory.add(repo);
            }
        }
        inventory.result.active_file = Some(file);
    }
    let mut queue = VecDeque::new();
    let mut scheduled = HashSet::new();
    for (i, folder) in roots.iter().enumerate() {
        for relative in &folder.include {
            if !live() {
                return None;
            }
            if relative.components().any(|c| {
                !matches!(c, Component::CurDir | Component::Normal(_))
                    || c.as_os_str().eq_ignore_ascii_case(".git")
            }) {
                continue;
            }
            if let Some(path) = physical(&folder.path.join(relative)) {
                if path.starts_with(&folder.path) && path.is_dir() {
                    if let Some(repo) = nearest(&path) {
                        inventory.add(repo);
                    }
                }
            }
        }
        if folder.depth != 0 && scheduled.insert(key(&folder.path)) {
            queue.push_back((i, folder.path.clone(), 0));
        }
    }
    while let Some((i, dir, depth)) = queue.pop_front() {
        if !live() {
            return None;
        }
        let folder = &roots[i];
        inventory.result.directories += 1;
        if depth != 0 && marker(&dir) {
            inventory.add(&dir);
        }
        if folder.depth != -1 && depth >= folder.depth {
            continue;
        }
        let Ok(children) = fs::read_dir(&dir) else {
            continue;
        };
        let mut paths = Vec::new();
        for child in children {
            if !live() {
                return None;
            }
            if inventory.result.entries >= ENTRIES || scheduled.len() >= DIRECTORIES {
                inventory.result.truncated = true;
                break;
            }
            inventory.result.entries += 1;
            let Ok(child) = child else { continue };
            // Only explicitly configured paths may follow aliases.
            if !child.file_type().is_ok_and(|ty| ty.is_dir())
                || child.file_name().to_str().is_none()
            {
                continue;
            }
            let path = child.path();
            let name = key(Path::new(&child.file_name()));
            if name == Path::new(".git") || folder.skip.iter().any(|s| key(Path::new(s)) == name) {
                continue;
            }
            if scheduled.insert(key(&path)) {
                paths.push(path);
            }
        }
        paths.sort_unstable();
        queue.extend(paths.into_iter().map(|path| (i, path, depth + 1)));
    }
    live().then_some(inventory.result)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn folder(path: &Path, depth: i32) -> ScanFolder {
        ScanFolder {
            path: path.into(),
            depth,
            skip: vec!["node_modules".into()],
            include: vec![],
        }
    }
    fn repo(path: &Path) -> PathBuf {
        fs::create_dir_all(path.join(".git")).unwrap();
        physical(path).unwrap()
    }
    #[test]
    fn roots_parent_nested_editor_and_limits() {
        let tmp = tempfile::tempdir().unwrap();
        let root = repo(&tmp.path().join("repo 👨‍💻"));
        let child = root.join("sub");
        let nested = repo(&child.join("x/deep"));
        let ignored = repo(&child.join("node_modules"));
        let file = nested.join("e\u{301}.txt");
        fs::write(&file, "\u{feff}😀\r\n").unwrap();
        let options = |depth, detect_editor| ScanOptions {
            folders: vec![folder(&child, depth), folder(&root, 0)],
            ignored: vec![],
            active_file: Some(file.clone()),
            detect_editor,
        };
        let cancel = AtomicBool::new(false);
        let mut missing = options(1, false);
        missing.folders.insert(0, folder(&root.join("missing"), 0));
        assert_eq!(
            scan(missing, &cancel).unwrap().workspace_roots,
            [None, Some(child.clone()), Some(root.clone())]
        );
        let run = |o| scan(o, &cancel).unwrap().candidates;
        assert_eq!(run(options(1, false)), std::slice::from_ref(&root));
        assert_eq!(run(options(0, true)), std::slice::from_ref(&root));
        assert_eq!(run(options(-1, false)), [root.clone(), nested.clone()]);
        let mut o = options(0, false);
        o.folders[0].include = vec!["node_modules".into(), ".git".into(), nested.clone()];
        assert_eq!(run(o), [root.clone(), ignored]);
        let mut o = options(-1, true);
        o.ignored = vec!["x/deep".into(), root.clone()];
        assert!(run(o).is_empty());
        assert!(scan(options(-1, true), &AtomicBool::new(true)).is_none());
    }
    #[test]
    fn bounded_and_deterministic() {
        let tmp = tempfile::tempdir().unwrap();
        for i in (0..REPOSITORIES + 2).rev() {
            repo(&tmp.path().join(format!("r{i:03}")));
        }
        let result = scan(
            ScanOptions {
                folders: vec![folder(tmp.path(), 1)],
                ignored: vec![],
                active_file: None,
                detect_editor: false,
            },
            &AtomicBool::new(false),
        )
        .unwrap();
        assert_eq!(result.candidates.len(), REPOSITORIES);
        assert!(result.truncated);
        assert!(result.candidates[0].ends_with("r000"));
    }
}
