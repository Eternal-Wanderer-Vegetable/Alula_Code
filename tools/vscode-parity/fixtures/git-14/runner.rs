//! Standalone #688 test binary: rustc --edition 2021 runner.rs -o fixture-git
//! Isolated repos opt in via .git/askpass-mode. Use only the synthetic replies below.
//! Report columns: mode, prompt kind, runner PID, helper PID (0 if absent), event.
use std::env;
use std::ffi::{OsStr, OsString};
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::{self, Command, Stdio};

fn command(path: &Path) -> Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let mut cmd = Command::new(path);
        cmd.creation_flags(0x08000000);
        cmd
    }
    #[cfg(not(windows))]
    Command::new(path)
}

fn forward(args: &[OsString]) -> io::Result<i32> {
    // Skip this executable even if a fixture installs it as git.exe or git.
    let this = env::current_exe()?.canonicalize()?;
    let file = if cfg!(windows) { "git.exe" } else { "git" };
    let real = env::split_paths(&env::var_os("PATH").unwrap_or_default())
        .filter(|dir| dir.is_absolute())
        .map(|dir| dir.join(file))
        .find(|path| path.is_file() && path.canonicalize().is_ok_and(|p| p != this))
        .ok_or(io::ErrorKind::NotFound)?;
    let mut git = command(&real);
    git.args(args);
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        Err(git.exec())
    }
    #[cfg(not(unix))]
    Ok(git.status()?.code().unwrap_or(1))
}

fn is_status(args: &[OsString]) -> bool {
    let mut args = args.iter();
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("--no-optional-locks" | "--literal-pathspecs" | "--no-pager") => {}
            Some("-c" | "--config-env") => {
                args.next();
            }
            Some("status") => return true,
            _ => return false,
        }
    }
    false
}

fn report(mode: &str, kind: &str, helper: u32, event: &str) -> io::Result<()> {
    let path = Path::new(".git/askpass-report");
    if path.symlink_metadata().is_ok_and(|m| !m.is_file()) {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    let line = format!("{mode} {kind} {} {helper} {event}\n", process::id());
    OpenOptions::new()
        .append(true)
        .create(true)
        .open(path)?
        .write_all(line.as_bytes())
}

fn project_helper(ssh: bool) -> Option<PathBuf> {
    // The raw SSH path must match Git's literal or shell-quoted path. Compare
    // spellings only; never interpret helper paths as commands or shell code.
    let raw = env::var("SSH_ASKPASS").ok()?;
    let path = Path::new(&raw);
    let name = if cfg!(windows) {
        "alula-askpass.exe"
    } else {
        "alula-askpass"
    };
    if !path.is_absolute()
        || path.file_name()? != OsStr::new(name)
        || !path.symlink_metadata().ok()?.is_file()
        || env::var("ALULA_GIT_ASKPASS_PORT")
            .ok()?
            .parse::<u16>()
            .ok()?
            == 0
        || env::var_os("ALULA_GIT_ASKPASS_TOKEN")?.is_empty()
    {
        return None;
    }
    if !ssh {
        let value = env::var("GIT_ASKPASS").ok()?;
        let quoted = |s: &str| format!("'{}'", s.replace('\'', "'\\''"));
        let normalized = raw.replace('\\', "/");
        if value != raw
            && value != normalized
            && value != quoted(&raw)
            && value != quoted(&normalized)
        {
            return None;
        }
    }
    Some(path.to_owned())
}

fn ask(mode: &str, kind: &str) -> io::Result<bool> {
    let pidless_error = || report(mode, kind, 0, "error").map(|()| false);
    let Some(path) = project_helper(matches!(kind, "confirm" | "passphrase")) else {
        return pidless_error();
    };
    let (prompt, expected) = match kind {
        "username" => (
            "Username for 'https://sequence.example.test/x':".to_owned(),
            "fixture-user-688".to_owned(),
        ),
        "confirm" => (
            "The authenticity of host 'confirm.example.test' can't be established.\n\
             ED25519 key fingerprint is SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.\n\
             Are you sure you want to continue connecting (yes/no/[fingerprint])?"
                .to_owned(),
            "yes".to_owned(),
        ),
        "passphrase" => (
            "Enter passphrase for key '/fixture/test key':".to_owned(),
            "fixture-passphrase-688".to_owned(),
        ),
        _ => (
            format!("Password for 'https://user@{mode}.example.test/x':"),
            format!("fixture-{mode}-688"),
        ),
    };
    let mut cmd = command(&path);
    cmd.arg(prompt)
        .env_remove("SSH_ASKPASS_PROMPT")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    if kind == "confirm" {
        cmd.env("SSH_ASKPASS_PROMPT", "confirm");
    }
    let Ok(mut helper) = cmd.spawn() else {
        return pidless_error();
    };
    let pid = helper.id();
    if let Err(err) = report(mode, kind, pid, "started") {
        let _ = helper.kill();
        let _ = helper.wait();
        return Err(err);
    }
    let ok = helper.wait_with_output().is_ok_and(|result| {
        let line = result.stdout.strip_suffix(b"\n").unwrap_or(&result.stdout);
        let line = line.strip_suffix(b"\r").unwrap_or(line);
        result.status.success() && line == expected.as_bytes()
    });
    report(mode, kind, pid, if ok { "ok" } else { "error" })?;
    if mode == "echo" && ok {
        // Deliberately exercise output redaction. Never print helper bytes.
        println!("fixture-echo-688");
        eprintln!("fixture-echo-688");
        return Ok(false);
    }
    Ok(ok)
}

fn run() -> io::Result<i32> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let marker = Path::new(".git/askpass-mode");
    if !is_status(&args)
        || !Path::new(".git")
            .symlink_metadata()
            .is_ok_and(|m| m.is_dir())
        || !marker
            .symlink_metadata()
            .is_ok_and(|m| m.is_file() && m.len() <= 64)
    {
        return forward(&args);
    }
    let input = fs::read_to_string(marker)?;
    let mode = input.trim_start_matches('\u{feff}').trim();
    let ok = match mode {
        "alpha" | "beta" | "echo" => ask(mode, "password")?,
        "passphrase" | "confirm" => ask(mode, mode)?,
        "sequence" => ask(mode, "username")? && ask(mode, "password")?,
        "disabled" => {
            let disabled = ["GIT_ASKPASS", "SSH_ASKPASS"]
                .iter()
                .all(|key| !env::var(key).unwrap_or_default().contains("alula-askpass"))
                && env::var_os("ALULA_GIT_ASKPASS_PORT").is_none()
                && env::var_os("ALULA_GIT_ASKPASS_TOKEN").is_none();
            report(mode, "env", 0, if disabled { "disabled" } else { "error" })?;
            disabled
        }
        _ => return forward(&args),
    };
    if ok {
        forward(&args)
    } else {
        Err(io::ErrorKind::Other.into())
    }
}

fn main() {
    process::exit(run().unwrap_or_else(|_| {
        eprintln!("Fixture request failed.");
        1
    }));
}
