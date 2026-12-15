use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor};
use std::env;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, Instant};

const PIPE_LIMIT: u64 = 64 * 1024;
const MAX_DIAGNOSTICS: usize = 64;

#[derive(Debug)]
pub(crate) enum Failure {
    MissingExecutable,
    InvalidExecutable,
    CommandFailed,
    TimedOut,
    Cancelled,
}

impl Failure {
    pub(crate) fn tag(&self) -> &'static str {
        match self {
            Self::MissingExecutable => "missingExecutable",
            Self::InvalidExecutable => "invalidExecutable",
            Self::CommandFailed => "commandFailed",
            Self::TimedOut => "timedOut",
            Self::Cancelled => "cancelled",
        }
    }
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct LintError {
    pub(crate) line: usize,
    pub(crate) message: String,
}

fn executable_file(path: &Path) -> bool {
    if !path.is_absolute() || !path.is_file() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        return path
            .metadata()
            .is_ok_and(|metadata| metadata.permissions().mode() & 0o111 != 0);
    }
    #[cfg(windows)]
    path.extension().is_some_and(|suffix| {
        suffix.eq_ignore_ascii_case("exe") || suffix.eq_ignore_ascii_case("com")
    })
}

fn resolve_executable(configured: Option<&Path>, root: Option<&Path>) -> Result<PathBuf, Failure> {
    if let Some(path) = configured {
        let executable = if path.is_absolute() {
            path.to_path_buf()
        } else {
            root.ok_or(Failure::InvalidExecutable)?.join(path)
        };
        return executable_file(&executable)
            .then_some(executable)
            .ok_or(Failure::InvalidExecutable);
    }
    search_path(env::var_os("PATH").as_deref()).ok_or(Failure::MissingExecutable)
}

fn search_path(paths: Option<&std::ffi::OsStr>) -> Option<PathBuf> {
    let candidate = if cfg!(windows) { "php.exe" } else { "php" };
    env::split_paths(paths?)
        .map(|dir| dir.join(candidate))
        .find(|file| executable_file(file))
}

pub(crate) fn validate(
    configured: Option<&Path>,
    root: Option<&Path>,
    file: &Path,
    buffer: Option<String>,
    cancelled: &AtomicBool,
    timeout: Duration,
) -> Result<Vec<LintError>, Failure> {
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    let executable = resolve_executable(configured, root)?;
    let mut command = Command::new(executable);
    command
        .args([
            "-l",
            "-n",
            "-d",
            "display_errors=On",
            "-d",
            "log_errors=Off",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    // A named file uses PHP's disk mode. Buffer mode sends UTF-8 over stdin.
    if buffer.is_some() {
        command.stdin(Stdio::piped());
    } else {
        command.arg("-f").arg(file).stdin(Stdio::null());
    }
    if let Some(root) = root {
        command.current_dir(root);
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
    let workspace = root.map(|path| path.to_string_lossy().into_owned());
    let output = capture(command, buffer, workspace, cancelled, timeout)?;
    let mut errors = parse_errors(&output.stdout);
    if errors.is_empty() {
        errors = parse_errors(&output.stderr);
    }
    if !errors.is_empty() || (output.status.success() && output.input.is_ok()) {
        Ok(errors)
    } else {
        Err(Failure::CommandFailed)
    }
}

struct Output {
    status: ExitStatus,
    stdout: Vec<u8>,
    stderr: Vec<u8>,
    input: std::io::Result<()>,
}

fn capture(
    mut command: Command,
    buffer: Option<String>,
    workspace: Option<String>,
    cancelled: &AtomicBool,
    timeout: Duration,
) -> Result<Output, Failure> {
    let mut child = ProcessSupervisor::global()
        .spawn(
            &mut command,
            ProcessMetadata::new("PHP lint", ProcessKind::LanguageServer, workspace),
        )
        .map_err(|_| Failure::InvalidExecutable)?;
    let stdout = child.take_stdout().ok_or(Failure::CommandFailed)?;
    let stderr = child.take_stderr().ok_or(Failure::CommandFailed)?;
    let stdin = child.take_stdin();
    let deadline = Instant::now() + timeout;

    thread::scope(|scope| {
        let out = scope.spawn(|| read_pipe(stdout));
        let err = scope.spawn(|| read_pipe(stderr));
        let input = scope.spawn(move || match (stdin, buffer) {
            (Some(mut pipe), Some(text)) => pipe.write_all(text.as_bytes()),
            _ => Ok(()),
        });

        let status = loop {
            if cancelled.load(Ordering::Acquire) {
                break Err(Failure::Cancelled);
            }
            if Instant::now() >= deadline {
                break Err(Failure::TimedOut);
            }
            match child.try_wait() {
                Ok(Some(status)) => break Ok(status),
                Ok(None) => thread::sleep(Duration::from_millis(10)),
                Err(_) => break Err(Failure::CommandFailed),
            }
        };
        // Close the process scope before joining pipe readers owned by this run.
        if status.is_err() && child.kill_tree_and_wait().is_err() {
            drop(child);
            return Err(Failure::CommandFailed);
        }
        let status = status?;
        Ok(Output {
            status,
            stdout: out.join().map_err(|_| Failure::CommandFailed)??,
            stderr: err.join().map_err(|_| Failure::CommandFailed)??,
            input: input.join().map_err(|_| Failure::CommandFailed)?,
        })
    })
}

fn read_pipe(pipe: impl Read) -> Result<Vec<u8>, Failure> {
    let mut data = Vec::new();
    pipe.take(PIPE_LIMIT + 1)
        .read_to_end(&mut data)
        .map_err(|_| Failure::CommandFailed)?;
    if data.len() as u64 > PIPE_LIMIT {
        return Err(Failure::CommandFailed);
    }
    Ok(data)
}

fn parse_errors(data: &[u8]) -> Vec<LintError> {
    String::from_utf8_lossy(data)
        .lines()
        .filter_map(|line| {
            let line = line.trim();
            let line = line.strip_prefix("PHP ").unwrap_or(line);
            let error = line
                .strip_prefix("Parse error: ")
                .or_else(|| line.strip_prefix("Fatal error: "))?;
            let (body, line) = error.rsplit_once(" on line ")?;
            let (message, _) = body.rsplit_once(" in ")?;
            let number = line.trim().parse::<usize>().ok()?.checked_sub(1)?;
            Some(LintError {
                line: number,
                message: message.to_owned(),
            })
        })
        .take(MAX_DIAGNOSTICS)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_only_native_php_error_lines_and_preserves_unicode() {
        let output = "\r\nParse error: unexpected token in expression 😀 in C:\\路径 with spaces\\a.php on line 3\r\nErrors parsing x\r\nPHP Fatal error: bad value in Standard input code on line 1\r\nParse error: malformed in x on line 0";
        assert_eq!(
            parse_errors(output.as_bytes()),
            vec![
                LintError {
                    line: 2,
                    message: "unexpected token in expression 😀".into(),
                },
                LintError {
                    line: 0,
                    message: "bad value".into(),
                },
            ],
        );
    }

    #[test]
    fn ambient_lookup_requires_an_absolute_path_entry() {
        assert!(search_path(None).is_none());
        assert!(search_path(Some(std::ffi::OsStr::new("."))).is_none());
    }

    #[test]
    fn a_missing_explicit_path_is_rejected_and_cancellation_precedes_launch() {
        let root = tempfile::tempdir().unwrap();
        let invalid = Path::new("not-a-php-installation");
        let file = root.path().join("a.php");
        let cancelled = AtomicBool::new(false);
        let run = || {
            validate(
                Some(invalid),
                Some(root.path()),
                &file,
                None,
                &cancelled,
                Duration::from_secs(1),
            )
        };
        assert!(matches!(run(), Err(Failure::InvalidExecutable)));
        cancelled.store(true, Ordering::Release);
        assert!(matches!(run(), Err(Failure::Cancelled)));
    }

    const FIXTURE_DIR: &str = "ALULA_TEST_PHP_LINT_PROCESS_FIXTURE";

    #[test]
    #[ignore = "spawned by the PHP process supervision test"]
    fn lint_fixture_parent() {
        let mut child = fixture_command("lint_fixture_child")
            .stdout(Stdio::inherit())
            .stderr(Stdio::inherit())
            .spawn()
            .unwrap();
        let _ = child.wait();
    }

    #[test]
    #[ignore = "spawned by the PHP process supervision test"]
    fn lint_fixture_child() {
        let scratch = PathBuf::from(env::var_os(FIXTURE_DIR).unwrap());
        std::fs::write(scratch.join("ready"), std::process::id().to_string()).unwrap();
        thread::sleep(Duration::from_secs(30));
    }

    fn fixture_command(name: &str) -> Command {
        let mut command = Command::new(env::current_exe().unwrap());
        command.args([
            "--exact",
            &format!("php_validation::tests::{name}"),
            "--ignored",
        ]);
        command
    }

    #[test]
    fn cancels_and_reaps_the_child_tree_with_open_pipes() {
        let scratch = tempfile::tempdir().unwrap();
        let cancelled = AtomicBool::new(false);
        let mut command = fixture_command("lint_fixture_parent");
        command
            .env(FIXTURE_DIR, scratch.path())
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        thread::scope(|scope| {
            let observed = scope.spawn(|| {
                let until = Instant::now() + Duration::from_secs(10);
                let ready = scratch.path().join("ready");
                while !ready.is_file() && Instant::now() < until {
                    thread::sleep(Duration::from_millis(10));
                }
                let spawned = ready.is_file();
                cancelled.store(true, Ordering::Release);
                spawned
            });
            let started = Instant::now();
            let result = capture(command, None, None, &cancelled, Duration::from_secs(12));
            assert!(
                observed.join().unwrap(),
                "descendant did not enter the fixture"
            );
            assert!(matches!(result, Err(Failure::Cancelled)));
            assert!(
                started.elapsed() < Duration::from_secs(15),
                "descendant retained its pipes"
            );
        });
    }

    #[test]
    fn times_out_waiting_for_a_child_and_releases_its_pipes() {
        let scratch = tempfile::tempdir().unwrap();
        let mut command = fixture_command("lint_fixture_child");
        command
            .env(FIXTURE_DIR, scratch.path())
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        let started = Instant::now();
        let result = capture(
            command,
            None,
            None,
            &AtomicBool::new(false),
            Duration::from_millis(800),
        );
        assert!(matches!(result, Err(Failure::TimedOut)));
        assert!(started.elapsed() < Duration::from_secs(10));
    }
}
