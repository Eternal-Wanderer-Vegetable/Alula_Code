//! Bounded Git invocations. The caller owns a cancellation token for the
//! whole request, including the time before a worker is dispatched.
use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor};
use serde::{Deserialize, Serialize};
use std::{
    io::{self, Read},
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Invocation {
    pub executable: PathBuf,
    pub root: PathBuf,
    pub args: Vec<String>,
    pub timeout_ms: u64,
}

pub struct Execution {
    pub command: String,
    pub pid: u32,
    pub exit_code: i32,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Failure {
    Invalid,
    Cancelled,
    Timeout,
    OutputLimit,
    Unavailable,
    WriteUnknown,
}

fn drain(mut stream: impl Read, limit: usize, overflow: &AtomicBool) -> io::Result<Vec<u8>> {
    let mut buffer = Vec::new();
    let mut chunk = [0; 8192];
    loop {
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            return Ok(buffer);
        }
        if n > limit - buffer.len() {
            overflow.store(true, Ordering::Release);
            // Keep draining a write so its hook cannot fail with a broken pipe.
            io::copy(&mut stream, &mut io::sink())?;
            return Ok(buffer);
        }
        buffer.extend_from_slice(&chunk[..n]);
    }
}

pub fn execute(request: Invocation, cancelled: &AtomicBool) -> Result<Execution, Failure> {
    let args = &request.args;
    let name = args
        .iter()
        .find(|arg| !matches!(arg.as_str(), "--no-optional-locks" | "--literal-pathspecs"))
        .ok_or(Failure::Invalid)?;
    // Only known reads may be interrupted on refresh. New commands must
    // explicitly declare their policy here before they can be dispatched.
    let write = match name.as_str() {
        "rev-parse" | "status" | "log" | "cat-file" | "diff" => false,
        "symbolic-ref" if args.as_slice() == ["symbolic-ref", "--quiet", "--short", "HEAD"] => {
            false
        }
        "add" | "reset" | "commit" => true,
        _ => return Err(Failure::Invalid),
    };
    if !request.executable.is_absolute()
        || !request.root.is_absolute()
        || (cfg!(windows)
            && !request
                .executable
                .extension()
                .is_some_and(|s| s.eq_ignore_ascii_case("exe")))
    {
        return Err(Failure::Invalid);
    }
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    let deadline = Instant::now()
        + Duration::from_millis(
            request
                .timeout_ms
                .clamp(1, if write { 120_000 } else { 30_000 }),
        );
    let mut command = Command::new(request.executable);
    command
        .args(args)
        .current_dir(&request.root)
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    if !write {
        command.env("GIT_OPTIONAL_LOCKS", "0");
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000);
    }
    let label = format!("git {name}");
    let workspace = request.root.to_string_lossy().into_owned();
    let supervisor = ProcessSupervisor::global();
    let mut child = if write {
        supervisor.spawn_git_write(&mut command, &label, workspace)
    } else {
        supervisor.spawn(
            &mut command,
            ProcessMetadata::new(label, ProcessKind::Git, Some(workspace)),
        )
    }
    .map_err(|_| Failure::Unavailable)?;
    let failure = |cause| if write { Failure::WriteUnknown } else { cause };
    let io_failed = |_| failure(Failure::Unavailable);
    let overflow = Arc::new(AtomicBool::new(false));
    let output = child
        .take_stdout()
        .ok_or_else(|| failure(Failure::Unavailable))?;
    let error = child
        .take_stderr()
        .ok_or_else(|| failure(Failure::Unavailable))?;
    let flag = overflow.clone();
    let stdout = thread::Builder::new()
        .spawn(move || drain(output, 4 * 1024 * 1024, &flag))
        .map_err(io_failed)?;
    let flag = overflow.clone();
    let stderr = thread::Builder::new()
        .spawn(move || drain(error, 256 * 1024, &flag))
        .map_err(io_failed)?;
    let mut status = None;
    loop {
        if !write && cancelled.load(Ordering::Acquire) {
            return Err(Failure::Cancelled);
        }
        if Instant::now() >= deadline {
            return Err(failure(Failure::Timeout));
        }
        if !write && overflow.load(Ordering::Acquire) {
            return Err(Failure::OutputLimit);
        }
        if status.is_none() {
            status = child.try_wait().map_err(io_failed)?;
        }
        if let Some(exit) = status {
            if stdout.is_finished() && stderr.is_finished() {
                let collect = |handle: thread::JoinHandle<io::Result<Vec<u8>>>| {
                    handle
                        .join()
                        .map_err(|_| failure(Failure::Unavailable))?
                        .map_err(io_failed)
                };
                let result = Execution {
                    command: name.clone(),
                    pid: child.id(),
                    exit_code: exit.code().ok_or_else(|| failure(Failure::Unavailable))?,
                    stdout: collect(stdout)?,
                    stderr: collect(stderr)?,
                };
                if overflow.load(Ordering::Acquire) {
                    return Err(failure(Failure::OutputLimit));
                }
                return Ok(result);
            }
        }
        thread::sleep(Duration::from_millis(10));
    }
}
