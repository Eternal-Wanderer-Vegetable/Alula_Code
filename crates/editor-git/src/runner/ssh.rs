//! OpenSSH owns keys, agents, SSH configuration and known_hosts. Do not
//! synthesize an SSH command, alter trust policy or substitute a key.
use crate::Diagnostic;
use std::process::Command;

pub(super) fn authority(value: &str) -> Option<String> {
    let host = if let Some((user, host)) = value.split_once('@') {
        if user.is_empty()
            || user.len() > 128
            || user.starts_with('-')
            || !user
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b'-'))
        {
            return None;
        }
        host
    } else {
        value
    };
    crate::askpass::server(&host.to_ascii_lowercase())
}

pub(super) fn prepare(command: &mut Command, non_interactive: bool) {
    if non_interactive {
        // A null stdin alone does not stop OpenSSH opening /dev/tty. Direct
        // prompts to a non-executable device, leaving SSH_AUTH_SOCK intact.
        command
            .env("GIT_ASKPASS", "")
            .env("SSH_ASKPASS_REQUIRE", "force")
            .env(
                "SSH_ASKPASS",
                if cfg!(windows) {
                    r"\\.\NUL"
                } else {
                    "/dev/null"
                },
            )
            .env_remove("SSH_ASKPASS_PROMPT");
    }
}

pub(super) fn classify(text: &str, non_interactive: bool) -> Option<Diagnostic> {
    let has = |patterns: &[&str]| patterns.iter().any(|p| text.contains(p));
    if has(&[
        "remote host identification has changed",
        "offending key",
        "host key mismatch",
    ]) || (text.contains("host key for ") && text.contains(" has changed"))
    {
        Some(Diagnostic::HostKeyMismatch)
    } else if has(&["host key verification failed", "host key is known for"]) {
        Some(Diagnostic::HostKeyRejected)
    } else if has(&[
        "permission denied",
        "authentication failed",
        "too many authentication failures",
        "agent refused operation",
        "sign_and_send_pubkey: signing failed",
        "incorrect passphrase",
        "bad passphrase",
    ]) {
        Some(if non_interactive {
            Diagnostic::InteractionRequired
        } else {
            Diagnostic::Authentication
        })
    } else if has(&[
        "could not resolve hostname",
        "connection refused",
        "connection timed out",
        "connection reset",
        "connection closed",
        "broken pipe",
        "no route to host",
        "network is unreachable",
        "kex_exchange_identification",
        "ssh_exchange_identification",
        "unable to negotiate",
        "connect to host",
    ]) {
        Some(Diagnostic::CannotConnect)
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use crate::runner::https::Remote;
    use std::{ffi::OsStr, process::Command};

    #[test]
    fn existing_ssh_command_and_agent_survive_the_transport_policy() {
        let args = [
            "ls-remote",
            "--heads",
            "--",
            "ssh://git@host.example:2233/r.git",
            "refs/heads/main",
        ]
        .map(str::to_owned);
        let target = Remote::parse(&args).unwrap();
        for silent in [false, true] {
            let mut cmd = Command::new("unused");
            let inherited = [
                ("GIT_SSH_COMMAND", "ssh -F /isolated/config"),
                ("SSH_AUTH_SOCK", "/isolated/agent"),
                ("SSH_AGENT_PID", "123"),
            ];
            cmd.envs(inherited);
            target.prepare(&mut cmd, silent);
            for (key, value) in inherited {
                assert!(cmd
                    .get_envs()
                    .any(|(k, v)| k == key && v == Some(OsStr::new(value))));
            }
            assert_eq!(target.host, "host.example:2233");
        }
    }
}
