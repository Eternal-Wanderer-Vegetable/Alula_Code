//! One-use Git launcher for app/tool/parity_git_14_ssh_probe.dart. Compiled
//! with the paths of a single temporary endpoint, never with private data.
use std::{env, io, os::windows::process::CommandExt, path::Path, process::Command};

fn main() -> io::Result<()> {
    let invalid = || io::Error::from(io::ErrorKind::InvalidInput);
    let root = env::current_dir()?;
    let parent = root.parent().ok_or_else(invalid)?;
    let url = env!("TEST_SSH_URL");
    let args = env::args().skip(1).collect::<Vec<_>>();
    let protocol = if args == ["ls-remote", "--get-url", "--", url] {
        ""
    } else if args == ["ls-remote", "--heads", "--", url, "refs/heads/main"] {
        "ssh"
    } else {
        return Err(invalid());
    };
    let port = url
        .strip_prefix("ssh://git@127.0.0.1:")
        .and_then(|p| p.strip_suffix("/repo.git"))
        .and_then(|p| p.parse::<u16>().ok());
    if port.unwrap_or(0) == 0
        || root != Path::new(env!("TEST_SSH_ROOT"))
        || parent.join("global").metadata()?.len() != 0
        || !parent.join("identity").is_file()
        || !parent.join("agent.sock").is_file()
        || env::var("GIT_ALLOW_PROTOCOL").as_deref() != Ok(protocol)
        || env::var("GIT_CONFIG_COUNT").as_deref() != Ok("1")
        || env::var("GIT_CONFIG_KEY_0").ok() != Some(format!("url.{url}.insteadOf"))
        || env::var("GIT_CONFIG_VALUE_0").as_deref() != Ok(url)
    {
        return Err(invalid());
    }
    let mut git = Command::new(env!("TEST_SSH_GIT"));
    git.env_clear().args(args).creation_flags(0x08000000);
    for name in [
        "PATH",
        "SYSTEMROOT",
        "WINDIR",
        "COMSPEC",
        "PATHEXT",
        "LC_ALL",
        "LANGUAGE",
        "GIT_CONFIG_COUNT",
        "GIT_CONFIG_KEY_0",
        "GIT_CONFIG_VALUE_0",
        "GIT_ALLOW_PROTOCOL",
        "GIT_TERMINAL_PROMPT",
        "GIT_ASKPASS",
        "SSH_ASKPASS",
        "SSH_ASKPASS_REQUIRE",
        "ALULA_GIT_ASKPASS_PORT",
        "ALULA_GIT_ASKPASS_TOKEN",
    ] {
        if let Some(value) = env::var_os(name) {
            git.env(name, value);
        }
    }
    for name in [
        "HOME",
        "USERPROFILE",
        "XDG_CONFIG_HOME",
        "TEMP",
        "TMP",
        "TMPDIR",
    ] {
        git.env(name, parent.join("home"));
    }
    let exit = git
        .env("GIT_CONFIG_GLOBAL", parent.join("global"))
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_CEILING_DIRECTORIES", parent)
        .env("GIT_ATTR_NOSYSTEM", "1")
        .env("GIT_SSH_VARIANT", "ssh")
        .env("GIT_SSH_COMMAND", env!("TEST_SSH_COMMAND"))
        .env("SSH_AUTH_SOCK", env!("TEST_SSH_AGENT"))
        .status()?;
    std::process::exit(exit.code().unwrap_or(1))
}
