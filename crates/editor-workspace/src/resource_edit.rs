use serde::Deserialize;
use std::{
    collections::BTreeMap,
    fs::{self, Metadata},
    io,
    path::{Component, Path, PathBuf},
    time::SystemTime,
};
use tempfile::TempDir;

use crate::rename_without_replace;

const MAX_ROOTS: usize = 128;
const MAX_MOVES: usize = 2048;

#[derive(Debug, Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum ResourceEdit {
    Create {
        path: PathBuf,
        #[serde(default)]
        overwrite: bool,
        #[serde(default)]
        ignore_if_exists: bool,
    },
    Rename {
        source: PathBuf,
        destination: PathBuf,
        #[serde(default)]
        overwrite: bool,
        #[serde(default)]
        ignore_if_exists: bool,
    },
    Delete {
        path: PathBuf,
        #[serde(default)]
        recursive: bool,
        #[serde(default)]
        ignore_if_not_exists: bool,
    },
}

#[derive(Debug, Clone)]
struct Move {
    from: PathBuf,
    to: PathBuf,
}

#[derive(Debug, PartialEq, Eq)]
struct Stamp {
    kind: fs::FileType,
    size: u64,
    modified: Option<SystemTime>,
    readonly: bool,
}

impl From<Metadata> for Stamp {
    fn from(metadata: Metadata) -> Self {
        Self {
            kind: metadata.file_type(),
            size: metadata.len(),
            modified: metadata.modified().ok(),
            readonly: metadata.permissions().readonly(),
        }
    }
}

#[derive(Debug, PartialEq, Eq)]
enum State {
    Open,
    Applied,
    Undone,
    Recovery,
}

/// A local resource edit journal. Removed entries are moved to the same
/// filesystem so rollback preserves their bytes, mode, and symlink identity.
pub struct ResourceEditTransaction {
    roots: Vec<PathBuf>,
    storage: BTreeMap<PathBuf, TempDir>,
    moves: Vec<Move>,
    expected: BTreeMap<PathBuf, Option<Stamp>>,
    next_entry: usize,
    state: State,
}

fn metadata(path: &Path) -> io::Result<Option<Metadata>> {
    match fs::symlink_metadata(path) {
        Ok(value) => Ok(Some(value)),
        Err(error)
            if matches!(
                error.kind(),
                io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
            ) =>
        {
            Ok(None)
        }
        Err(error) => Err(error),
    }
}

fn fail(kind: io::ErrorKind, path: &Path, description: &str) -> io::Error {
    io::Error::new(kind, format!("{description}: {}", path.display()))
}

impl ResourceEditTransaction {
    pub fn new(roots: Vec<PathBuf>) -> io::Result<Self> {
        if roots.is_empty() || roots.len() > MAX_ROOTS {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid workspace root count",
            ));
        }
        let mut roots = roots
            .into_iter()
            .map(fs::canonicalize)
            .collect::<io::Result<Vec<_>>>()?;
        for root in &roots {
            if !root.is_dir() {
                return Err(fail(
                    io::ErrorKind::NotADirectory,
                    root,
                    "invalid workspace root",
                ));
            }
        }
        roots.sort_by_key(|root| std::cmp::Reverse(root.components().count()));
        roots.dedup();
        Ok(Self {
            roots,
            storage: BTreeMap::new(),
            moves: Vec::new(),
            expected: BTreeMap::new(),
            next_entry: 0,
            state: State::Open,
        })
    }

    fn work_path(&self, input: &Path) -> io::Result<(PathBuf, PathBuf)> {
        if !input.is_absolute()
            || input.file_name().is_none()
            || input.components().any(|part| {
                matches!(part, Component::ParentDir)
                    || (cfg!(windows)
                        && matches!(part, Component::Normal(name) if name.to_string_lossy().contains(':')))
            })
        {
            return Err(fail(io::ErrorKind::InvalidInput, input, "invalid resource path"));
        }
        let mut ancestor = input.parent().unwrap();
        let base = loop {
            match fs::canonicalize(ancestor) {
                Ok(path) => break path,
                Err(error) if error.kind() == io::ErrorKind::NotFound => {
                    ancestor = ancestor.parent().ok_or(error)?;
                }
                Err(error) => return Err(error),
            }
        };
        let path = base.join(input.strip_prefix(ancestor).unwrap());
        if self.roots.iter().any(|root| root.starts_with(&path))
            || self
                .storage
                .values()
                .any(|staging| path.starts_with(staging.path()))
        {
            return Err(fail(
                io::ErrorKind::PermissionDenied,
                input,
                "protected workspace path",
            ));
        }
        let root = self
            .roots
            .iter()
            .find(|root| path.starts_with(root))
            .ok_or_else(|| {
                fail(
                    io::ErrorKind::PermissionDenied,
                    input,
                    "resource is outside the workspace",
                )
            })?;
        Ok((path, root.clone()))
    }

    fn stage_path(&mut self, root: &Path) -> io::Result<PathBuf> {
        let staging = match self.storage.entry(root.to_path_buf()) {
            std::collections::btree_map::Entry::Occupied(entry) => entry.into_mut(),
            std::collections::btree_map::Entry::Vacant(entry) => {
                let mut builder = tempfile::Builder::new();
                builder.prefix(".alula-resource-edit-");
                let temp = root
                    .parent()
                    .filter(|parent| {
                        !self
                            .roots
                            .iter()
                            .any(|workspace| parent.starts_with(workspace))
                    })
                    .and_then(|parent| builder.tempdir_in(parent).ok())
                    .map_or_else(|| builder.tempdir_in(root), Ok)?;
                entry.insert(temp)
            }
        };
        let path = staging.path().join(self.next_entry.to_string());
        self.next_entry += 1;
        Ok(path)
    }

    fn record_move(&mut self, from: PathBuf, to: PathBuf) -> io::Result<()> {
        if self.moves.len() >= MAX_MOVES {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "resource edit exceeds the move budget",
            ));
        }
        rename_without_replace(&from, &to)?;
        self.moves.push(Move { from, to });
        Ok(())
    }

    fn displace(&mut self, path: PathBuf, root: &Path, details: &Metadata) -> io::Result<()> {
        if details.permissions().readonly() && !details.file_type().is_symlink() {
            return Err(fail(
                io::ErrorKind::PermissionDenied,
                &path,
                "resource is read-only",
            ));
        }
        let backup = self.stage_path(root)?;
        self.record_move(path, backup)
    }

    fn create_parents(&mut self, path: &Path, root: &Path) -> io::Result<()> {
        let mut missing = Vec::new();
        let mut parent = path.parent().unwrap();
        while !parent.is_dir() {
            if metadata(parent)?.is_some() || !parent.starts_with(root) {
                return Err(fail(
                    io::ErrorKind::NotADirectory,
                    parent,
                    "invalid destination parent",
                ));
            }
            missing.push(parent.to_path_buf());
            parent = parent.parent().unwrap();
        }
        while let Some(parent) = missing.pop() {
            let empty = self.stage_path(root)?;
            fs::create_dir(&empty)?;
            self.record_move(empty, parent)?;
        }
        Ok(())
    }

    pub fn step(&mut self, edit: ResourceEdit) -> io::Result<bool> {
        if self.state != State::Open {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "resource transaction is closed",
            ));
        }
        let start = self.moves.len();
        match self.apply_step(edit) {
            Ok(()) => Ok(self.moves.len() > start),
            Err(error) => match self.replay(start, false) {
                Ok(()) => {
                    self.moves.truncate(start);
                    Err(error)
                }
                Err(rollback) => {
                    self.state = State::Recovery;
                    Err(io::Error::other(format!(
                        "{error}; rollback failed: {rollback}; {}",
                        self.backups()
                    )))
                }
            },
        }
    }

    fn apply_step(&mut self, edit: ResourceEdit) -> io::Result<()> {
        match edit {
            ResourceEdit::Create {
                path,
                overwrite,
                ignore_if_exists,
            } => {
                let (path, root) = self.work_path(&path)?;
                if let Some(details) = metadata(&path)? {
                    if overwrite && !details.is_dir() {
                        self.displace(path.clone(), &root, &details)?;
                    } else if !overwrite && ignore_if_exists {
                        return Ok(());
                    } else {
                        return Err(fail(
                            io::ErrorKind::AlreadyExists,
                            &path,
                            "create destination exists",
                        ));
                    }
                }
                self.create_parents(&path, &root)?;
                let empty = self.stage_path(&root)?;
                fs::File::create_new(&empty)?;
                self.record_move(empty, path)
            }
            ResourceEdit::Rename {
                source,
                destination,
                overwrite,
                ignore_if_exists,
            } => {
                let (source, source_root) = self.work_path(&source)?;
                let (destination, root) = self.work_path(&destination)?;
                let details = fs::symlink_metadata(&source)?;
                if source == destination {
                    return Ok(());
                }
                if destination.starts_with(&source) || source.starts_with(&destination) {
                    return Err(fail(
                        io::ErrorKind::InvalidInput,
                        &destination,
                        "overlapping rename paths",
                    ));
                }
                if details.permissions().readonly() && !details.file_type().is_symlink() {
                    return Err(fail(
                        io::ErrorKind::PermissionDenied,
                        &source,
                        "resource is read-only",
                    ));
                }
                if let Some(target) = metadata(&destination)? {
                    let case_only = source.parent() == destination.parent()
                        && source
                            .file_name()
                            .unwrap()
                            .eq_ignore_ascii_case(destination.file_name().unwrap())
                        && !fs::read_dir(source.parent().unwrap())?.any(|entry| {
                            entry.is_ok_and(|entry| {
                                entry.file_name() == destination.file_name().unwrap()
                            })
                        });
                    if case_only {
                        let backup = self.stage_path(&source_root)?;
                        self.record_move(source, backup.clone())?;
                        return self.record_move(backup, destination);
                    }
                    if overwrite {
                        self.displace(destination.clone(), &root, &target)?;
                    } else if ignore_if_exists {
                        return Ok(());
                    } else {
                        return Err(fail(
                            io::ErrorKind::AlreadyExists,
                            &destination,
                            "rename destination exists",
                        ));
                    }
                }
                self.create_parents(&destination, &root)?;
                self.record_move(source, destination)
            }
            ResourceEdit::Delete {
                path,
                recursive,
                ignore_if_not_exists,
            } => {
                let (path, root) = self.work_path(&path)?;
                let Some(details) = metadata(&path)? else {
                    if ignore_if_not_exists {
                        return Ok(());
                    }
                    return Err(fail(
                        io::ErrorKind::NotFound,
                        &path,
                        "delete target is missing",
                    ));
                };
                if details.is_dir()
                    && !recursive
                    && fs::read_dir(&path)?.next().transpose()?.is_some()
                {
                    return Err(fail(
                        io::ErrorKind::DirectoryNotEmpty,
                        &path,
                        "recursive delete is required",
                    ));
                }
                self.displace(path, &root, &details)
            }
        }
    }

    fn backups(&self) -> String {
        self.storage
            .values()
            .map(|directory| directory.path().display().to_string())
            .collect::<Vec<_>>()
            .join(", ")
    }

    fn replay(&mut self, start: usize, forward: bool) -> io::Result<()> {
        let mut indices: Vec<_> = (start..self.moves.len()).collect();
        if !forward {
            indices.reverse();
        }
        let mut completed = Vec::new();
        let apply = |index: usize, forward| {
            let action = &self.moves[index];
            let (from, to) = if forward {
                (&action.from, &action.to)
            } else {
                (&action.to, &action.from)
            };
            rename_without_replace(from, to)
                .map_err(|error| fail(error.kind(), from, &error.to_string()))
        };
        for index in indices {
            if let Err(error) = apply(index, forward) {
                for index in completed.into_iter().rev() {
                    if let Err(recovery) = apply(index, !forward) {
                        self.state = State::Recovery;
                        return Err(io::Error::other(format!(
                            "{error}; could not restore replay: {recovery}"
                        )));
                    }
                }
                return Err(error);
            }
            completed.push(index);
        }
        Ok(())
    }

    fn stamps(&self) -> io::Result<BTreeMap<PathBuf, Option<Stamp>>> {
        let mut stamps = BTreeMap::new();
        for action in &self.moves {
            for path in [&action.from, &action.to] {
                if !stamps.contains_key(path) {
                    stamps.insert(path.clone(), metadata(path)?.map(Stamp::from));
                }
            }
        }
        Ok(stamps)
    }

    pub fn commit(&mut self) -> io::Result<()> {
        if self.state != State::Open {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "resource transaction is closed",
            ));
        }
        self.expected = self.stamps()?;
        self.state = State::Applied;
        Ok(())
    }

    pub fn rollback(&mut self) -> io::Result<()> {
        if self.state != State::Open {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "resource transaction is not open",
            ));
        }
        if let Err(error) = self.replay(0, false) {
            self.state = State::Recovery;
            return Err(io::Error::other(format!(
                "{error}; retained backups: {}",
                self.backups()
            )));
        }
        self.moves.clear();
        self.state = State::Undone;
        Ok(())
    }

    pub fn replay_committed(&mut self, redo: bool) -> io::Result<()> {
        let (previous, next) = if redo {
            (State::Undone, State::Applied)
        } else {
            (State::Applied, State::Undone)
        };
        if self.state != previous {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "resource history is not in the requested state",
            ));
        }
        for (path, stamp) in &self.expected {
            if metadata(path)?.map(Stamp::from) != *stamp {
                return Err(fail(
                    io::ErrorKind::InvalidData,
                    path,
                    "resource changed after the edit",
                ));
            }
        }
        if let Err(error) = self.replay(0, redo) {
            return Err(io::Error::other(format!(
                "{error}; retained backups: {}",
                self.backups()
            )));
        }
        match self.stamps() {
            Ok(expected) => {
                self.state = next;
                self.expected = expected;
                Ok(())
            }
            Err(error) => {
                if let Err(rollback) = self.replay(0, !redo) {
                    self.state = State::Recovery;
                    return Err(io::Error::other(format!(
                        "{error}; could not restore previous resource state: {rollback}; {}",
                        self.backups()
                    )));
                }
                Err(error)
            }
        }
    }
}

impl Drop for ResourceEditTransaction {
    fn drop(&mut self) {
        if self.state == State::Open {
            let _ = self.rollback();
        }
        if self.state == State::Recovery {
            for (_, directory) in std::mem::take(&mut self.storage) {
                let _ = directory.keep();
            }
        }
    }
}
