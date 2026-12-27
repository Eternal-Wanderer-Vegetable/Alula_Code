//! Test-only Git launcher for https_server.py. Restrict the two repositories,
//! isolate process configuration and retain the supervisor's prompt policy.
//! Real Git still performs the HTTPS request and calls the credential helper.
use std::{env, io, process::Command};

fn run() -> io::Result<i32> {
    let invalid = || io::Error::from(io::ErrorKind::InvalidInput);
    let root = env::current_dir()?;
    let parent = root.parent().ok_or_else(invalid)?;
    let id = root
        .file_name()
        .and_then(|s| s.to_str())
        .ok_or_else(invalid)?;
    let host = match id {
        "a" => "localhost",
        "b" => "127.0.0.1",
        _ => return Err(invalid()),
    };
    let home = parent.join("home");
    let global = parent.join("global");
    let args = env::args().skip(1).collect::<Vec<_>>();
    let url = match args.as_slice() {
        [cmd, action, sep, url] if cmd == "ls-remote" && action == "--get-url" && sep == "--" => {
            url
        }
        [cmd, action, sep, url, branch]
            if cmd == "ls-remote"
                && action == "--heads"
                && sep == "--"
                && matches!(branch.as_str(), "refs/heads/main" | "refs/heads/missing") =>
        {
            url
        }
        _ => return Err(invalid()),
    };
    let port = url
        .strip_prefix(&format!("https://{host}:"))
        .and_then(|s| s.strip_suffix(&format!("/{id}.git")))
        .and_then(|v| v.parse::<u16>().ok())
        .unwrap_or(0);
    if port == 0
        || !home.is_dir()
        || !parent.join("events.jsonl").is_file()
        || !parent.join("local.pem").is_file()
        || !global.is_file()
        || global.metadata()?.len() != 0
    {
        return Err(invalid());
    }
    let executable = if cfg!(windows) { "git.exe" } else { "git" };
    let path = env::split_paths(&env::var_os("PATH").unwrap_or_default())
        .filter(|dir| dir.is_absolute())
        .map(|dir| dir.join(executable))
        .find(|p| p.is_file())
        .ok_or_else(invalid)?;
    let mut git = Command::new(path);
    git.env_clear().args(&args);
    for key in [
        "PATH",
        "SYSTEMROOT",
        "WINDIR",
        "COMSPEC",
        "PATHEXT",
        "LC_ALL",
        "LANGUAGE",
        "GIT_TERMINAL_PROMPT",
        "GIT_ALLOW_PROTOCOL",
        "GIT_ASKPASS",
        "SSH_ASKPASS",
        "SSH_ASKPASS_REQUIRE",
        "GCM_INTERACTIVE",
        "GCM_GUI_PROMPT",
        "ALULA_GIT_ASKPASS_PORT",
        "ALULA_GIT_ASKPASS_TOKEN",
    ] {
        if let Some(value) = env::var_os(key) {
            git.env(key, value);
        }
    }
    // The native HTTPS runner removes inherited Git overrides before
    // supplying its command-scoped TLS and non-interactive settings.
    let count = env::var("GIT_CONFIG_COUNT")
        .ok()
        .and_then(|n| n.parse::<usize>().ok())
        .filter(|n| (1..=24).contains(n))
        .ok_or_else(invalid)?;
    git.env("GIT_CONFIG_COUNT", count.to_string());
    for i in 0..count {
        let key = format!("GIT_CONFIG_KEY_{i}");
        let value = format!("GIT_CONFIG_VALUE_{i}");
        git.env(&key, env::var_os(&key).ok_or_else(invalid)?);
        git.env(&value, env::var_os(&value).unwrap_or_default());
    }
    for key in [
        "HOME",
        "USERPROFILE",
        "XDG_CONFIG_HOME",
        "TEMP",
        "TMP",
        "TMPDIR",
    ] {
        git.env(key, &home);
    }
    git.env("GIT_CONFIG_GLOBAL", global)
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_CEILING_DIRECTORIES", parent)
        .env("GIT_ATTR_NOSYSTEM", "1");
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        Err(git.exec())
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        Ok(git.creation_flags(0x08000000).status()?.code().unwrap_or(1))
    }
}
fn main() {
    std::process::exit(run().unwrap_or(1))
}
