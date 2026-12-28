//! On-demand discovery of the system Git executable, independent of the editor UI.
mod askpass;
mod commit_editor;
mod diagnostic;
mod discard;
mod runner;
mod scan;
mod write_guard;
pub use askpass::{run_helper, Askpass, Prompt};
pub use commit_editor::CommitEditor;
pub use diagnostic::{diagnose, stdout_preview, Diagnostic};
pub use runner::{
    execute, execute_checked, execute_interactive, execute_with_editor, execute_with_policy,
    execute_with_progress, CloneProgress, Execution, Failure, Invocation,
};
pub use scan::{scan, ScanFolder, ScanOptions, ScanResult};

use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor};
use serde::{Deserialize, Serialize};
use std::env;
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Options {
    pub enabled: bool,
    pub paths: Vec<PathBuf>,
    /// Never execute from an untrusted root, including through a symlink.
    pub excluded_roots: Vec<PathBuf>,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Status {
    Ready,
    Legacy,
    WindowsWarning,
    Disabled,
    Missing,
    Unusable,
    Timeout,
    Cancelled,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Detection {
    pub status: Status,
    pub path: Option<String>,
    pub version: Option<String>,
    pub fallback: bool,
    pub optional_locks: bool,
}

impl Detection {
    fn unavailable(status: Status) -> Self {
        Self {
            status,
            path: None,
            version: None,
            fallback: false,
            optional_locks: false,
        }
    }
}

fn version(raw: &str, windows: bool) -> Option<Detection> {
    let text = raw.trim().strip_prefix("git version ")?;
    if text.len() > 128 || text.chars().any(char::is_control) {
        return None;
    }
    let mut digits = text.split('.');
    let major = digits.next()?.parse::<u32>().ok()?;
    let minor = digits.next()?.parse::<u32>().ok()?;
    let status = match (major, minor) {
        (0..=1, _) => Status::Legacy,
        (2, 25 | 26) if windows => Status::WindowsWarning,
        _ => Status::Ready,
    };
    Some(Detection {
        status,
        version: Some(text.into()),
        optional_locks: (major, minor) >= (2, 15),
        path: None,
        fallback: false,
    })
}

fn system_paths() -> Vec<PathBuf> {
    let mut candidates = Vec::new();
    #[cfg(windows)]
    for key in [
        "ProgramW6432",
        "ProgramFiles(x86)",
        "ProgramFiles",
        "LocalAppData",
    ] {
        if let Some(base) = env::var_os(key) {
            let mut path = PathBuf::from(base);
            if key == "LocalAppData" {
                path.push("Programs");
            }
            candidates.push(path.join("Git").join("cmd").join("git.exe"));
        }
    }
    if let Some(path) = env::var_os("PATH") {
        let file = if cfg!(windows) { "git.exe" } else { "git" };
        candidates.extend(
            env::split_paths(&path)
                .filter(|p| p.is_absolute())
                .take(256)
                .map(|p| p.join(file)),
        );
    }
    candidates
}

fn run(
    path: &Path,
    arg: &str,
    cancelled: &AtomicBool,
    deadline: Instant,
) -> Result<Vec<u8>, Status> {
    let mut command = Command::new(path);
    command
        .arg(arg)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }
    let mut child = ProcessSupervisor::global()
        .spawn(
            &mut command,
            ProcessMetadata::new("Git discovery", ProcessKind::Git, None),
        )
        .map_err(|_| Status::Unusable)?;
    // A version banner fits in a pipe. Never collect unbounded output. On all
    // early returns SupervisedChild drops the process group and waits for it.
    loop {
        if cancelled.load(Ordering::Acquire) {
            return Err(Status::Cancelled);
        }
        if Instant::now() >= deadline {
            return Err(Status::Timeout);
        }
        if let Some(exit) = child.try_wait().map_err(|_| Status::Unusable)? {
            if !exit.success() {
                return Err(Status::Unusable);
            }
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    let mut out = Vec::new();
    child
        .take_stdout()
        .ok_or(Status::Unusable)?
        .take(1025)
        .read_to_end(&mut out)
        .map_err(|_| Status::Unusable)?;
    if out.len() > 1024 {
        return Err(Status::Unusable);
    }
    Ok(out)
}

fn validate(
    path: &Path,
    roots: &[PathBuf],
    cancelled: &AtomicBool,
    deadline: Instant,
) -> Result<Detection, Status> {
    if !path.is_absolute() {
        return Err(Status::Unusable);
    }
    match path.metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Err(Status::Missing),
        Ok(meta) if meta.is_file() => {}
        _ => return Err(Status::Unusable),
    }
    // Do not let Windows invoke cmd.exe for a batch file.
    #[cfg(windows)]
    if !path
        .extension()
        .is_some_and(|e| e.eq_ignore_ascii_case("exe"))
    {
        return Err(Status::Unusable);
    }
    let canonical = path.canonicalize().map_err(|_| Status::Unusable)?;
    if roots
        .iter()
        .any(|r| path.starts_with(r) || canonical.starts_with(r))
    {
        return Err(Status::Unusable);
    }
    #[cfg(target_os = "macos")]
    if canonical == Path::new("/usr/bin/git") {
        // Calling the system stub before developer tools are installed opens a dialog.
        run(
            Path::new("/usr/bin/xcode-select"),
            "-p",
            cancelled,
            deadline,
        )?;
    }
    let output = run(path, "--version", cancelled, deadline)?;
    let mut info = version(
        std::str::from_utf8(&output).map_err(|_| Status::Unusable)?,
        cfg!(windows),
    )
    .ok_or(Status::Unusable)?;
    info.path = Some(path.to_str().ok_or(Status::Unusable)?.to_owned());
    Ok(info)
}

pub fn probe(options: Options, cancelled: &AtomicBool) -> Detection {
    discover(options, cancelled, system_paths, Duration::from_secs(3))
}

fn discover(
    options: Options,
    cancelled: &AtomicBool,
    system: impl FnOnce() -> Vec<PathBuf>,
    timeout: Duration,
) -> Detection {
    if !options.enabled {
        return Detection::unavailable(Status::Disabled);
    }
    let deadline = Instant::now() + timeout;
    let roots: Vec<_> = options
        .excluded_roots
        .iter()
        .map(|p| p.canonicalize().unwrap_or_else(|_| p.clone()))
        .collect();
    let mut last = Status::Missing;
    let mut seen = std::collections::HashSet::new();
    let configured = options.paths.len().min(32);
    for (i, path) in options
        .paths
        .into_iter()
        .take(configured)
        .chain(system())
        .enumerate()
    {
        if cancelled.load(Ordering::Acquire) {
            return Detection::unavailable(Status::Cancelled);
        }
        if Instant::now() >= deadline {
            return Detection::unavailable(Status::Timeout);
        }
        if !seen.insert(path.clone()) {
            continue;
        }
        match validate(&path, &roots, cancelled, deadline) {
            Ok(mut info) => {
                info.fallback = configured > 0 && i >= configured;
                return info;
            }
            Err(status @ (Status::Cancelled | Status::Timeout)) => {
                return Detection::unavailable(status)
            }
            Err(Status::Missing) => {}
            Err(_) => last = Status::Unusable,
        }
    }
    Detection::unavailable(last)
}

#[cfg(test)]
mod tests {
    use super::*;

    // A concurrent fork can inherit the writable fixture descriptor until
    // exec, making the script temporarily unexecutable (ETXTBSY). Cover both
    // script writes and every probe that may spawn in this test process.
    #[cfg(unix)]
    static PROBE_FIXTURES: std::sync::Mutex<()> = std::sync::Mutex::new(());

    fn options(paths: Vec<PathBuf>) -> Options {
        Options {
            enabled: true,
            paths,
            excluded_roots: vec![],
        }
    }

    #[test]
    fn version_warnings_preserve_usable_git() {
        let parse = |s: &str| version(s, true).unwrap();
        assert_eq!(parse("git version 1.9.5\r\n").status, Status::Legacy);
        assert!(!parse("git version 2.14.0").optional_locks);
        assert!(parse("git version 2.15.0").optional_locks);
        assert_eq!(
            parse("git version 2.26.2.windows.1").status,
            Status::WindowsWarning
        );
        assert_eq!(
            version("git version 2.25.0 (Apple Git-110)", false)
                .unwrap()
                .status,
            Status::Ready
        );
        for bad in [
            "\u{feff}git version 2.0.0",
            "unknown",
            "git version 1",
            "git version 2.1.0\r\nnoise",
            "git version 😀.2",
        ] {
            assert!(version(bad, true).is_none());
        }
    }

    #[test]
    fn disabled_missing_unusable_and_cancelled_are_distinct() {
        #[cfg(unix)]
        let _guard = PROBE_FIXTURES.lock().unwrap();
        let flag = AtomicBool::new(false);
        let temp = tempfile::tempdir().unwrap();
        let check = |o| discover(o, &flag, Vec::new, Duration::from_secs(2)).status;
        assert_eq!(
            check(Options {
                enabled: false,
                ..options(vec![])
            }),
            Status::Disabled
        );
        assert_eq!(
            check(options(vec![temp.path().join("没有 git 😀")])),
            Status::Missing
        );
        assert_eq!(check(options(vec![temp.path().into()])), Status::Unusable);
        let file = temp.path().join("工具.exe");
        std::fs::write(&file, b"not executable").unwrap();
        assert_eq!(check(options(vec![file.clone()])), Status::Unusable);
        flag.store(true, Ordering::Release);
        assert_eq!(check(options(vec![file])), Status::Cancelled);
    }

    #[test]
    fn real_git_resolves_in_order_without_reading_a_repository() {
        #[cfg(unix)]
        let _guard = PROBE_FIXTURES.lock().unwrap();
        let flag = AtomicBool::new(false);
        let temp = tempfile::tempdir().unwrap();
        let bad = temp.path().join("不存在 😀");
        let detected = probe(options(vec![bad.clone()]), &flag);
        assert_eq!(detected.status, Status::Ready);
        assert!(detected.fallback);
        let path = PathBuf::from(detected.path.unwrap());
        let direct = probe(options(vec![bad, path.clone()]), &flag);
        assert!(!direct.fallback);
        assert_eq!(direct.version, detected.version);
        assert_eq!(
            discover(
                Options {
                    excluded_roots: vec![path.parent().unwrap().into()],
                    ..options(vec![path])
                },
                &flag,
                Vec::new,
                Duration::from_secs(2)
            )
            .status,
            Status::Unusable
        );
    }

    #[cfg(unix)]
    #[test]
    fn unicode_path_symlink_and_slow_child() {
        let _guard = PROBE_FIXTURES.lock().unwrap();
        use std::os::unix::fs::{symlink, PermissionsExt};
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("工作区 😀");
        std::fs::create_dir(&root).unwrap();
        let path = root.join("工具 git");
        let link = temp.path().join("link");
        symlink(&path, &link).unwrap();
        std::fs::write(&path, "#!/bin/sh\nprintf 'git version 1.9.5\\r\\n'\n").unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o700)).unwrap();
        let check = |o| {
            discover(
                o,
                &AtomicBool::new(false),
                Vec::new,
                Duration::from_millis(500),
            )
            .status
        };
        assert_eq!(check(options(vec![path.clone()])), Status::Legacy);
        assert_eq!(
            check(Options {
                excluded_roots: vec![root],
                ..options(vec![link])
            }),
            Status::Unusable
        );
        std::fs::write(&path, "#!/bin/sh\nsleep 30\n").unwrap();
        assert_eq!(check(options(vec![path])), Status::Timeout);
    }
}
