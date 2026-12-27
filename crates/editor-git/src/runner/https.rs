//! One branch read, shared by HTTPS and SSH. Keep the transport overrides
//! command-local. Git and SSH own credential lookup and trust.
use super::{Execution, Failure};
use crate::Diagnostic;
use std::process::Command;

pub(super) struct Remote<'a> {
    pub url: &'a str,
    pub host: String,
    pub ssh: bool,
    reference: &'a str,
}

impl<'a> Remote<'a> {
    pub fn parse(args: &'a [String]) -> Option<Self> {
        let [command, heads, separator, url, reference] = args else {
            return None;
        };
        if command != "ls-remote"
            || heads != "--heads"
            || separator != "--"
            || !reference
                .strip_prefix("refs/heads/")
                .is_some_and(super::branch)
            || reference.ends_with('.')
            || url.len() > 4096
        {
            return None;
        }
        Self::address(url, reference)
    }

    pub fn for_fetch(url: &'a str) -> Option<Self> {
        Self::address(url, "")
    }

    fn address(url: &'a str, reference: &'a str) -> Option<Self> {
        let (host, ssh, path) =
            if let Some(scp) = url.strip_prefix("git@").filter(|_| reference.is_empty()) {
                let (host, path) = scp.split_once(':')?;
                (
                    crate::askpass::server(&host.to_ascii_lowercase())?,
                    true,
                    path.strip_prefix('/').unwrap_or(path),
                )
            } else {
                let (protocol, rest) = url.split_once("://")?;
                let (authority, path) = rest.split_once('/')?;
                let host = match protocol {
                    "https" => crate::askpass::server(authority)?,
                    "ssh" => super::ssh::authority(authority)?,
                    _ => return None,
                };
                (host, protocol == "ssh", path)
            };
        if path
            .strip_suffix('/')
            .unwrap_or(path)
            .split('/')
            .any(|part| {
                matches!(part, "" | "." | "..")
                    || !part.bytes().all(|b| {
                        b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~')
                    })
            })
        {
            return None;
        }
        Some(Self {
            url,
            host,
            ssh,
            reference,
        })
    }

    pub fn clean_environment(command: &mut Command) {
        command
            .env("GIT_TERMINAL_PROMPT", "0")
            .env("LC_ALL", "C")
            .env("LANGUAGE", "C");
        for name in [
            "GIT_CONFIG_PARAMETERS",
            "GIT_SSL_NO_VERIFY",
            "SSLKEYLOGFILE",
            "GIT_CURL_VERBOSE",
            "GIT_TRACE",
            "GIT_TRACE_PACKET",
            "GIT_TRACE_PACK_ACCESS",
            "GIT_TRACE_PACKFILE",
            "GIT_TRACE_PERFORMANCE",
            "GIT_TRACE_SETUP",
            "GIT_TRACE_SHALLOW",
            "GIT_TRACE_CURL",
            "GIT_TRACE_CURL_NO_DATA",
            "GIT_TRACE_REDACT",
            "GIT_TRACE2",
            "GIT_TRACE2_EVENT",
            "GIT_TRACE2_PERF",
            "GIT_TRACE2_ENV_VARS",
            "GIT_TRACE2_CONFIG_PARAMS",
            "GCM_TRACE",
            "GCM_TRACE_SECRETS",
            "GCM_TRACE_MSAUTH",
        ] {
            command.env_remove(name);
        }
    }

    pub fn prepare(&self, command: &mut Command, non_interactive: bool) {
        Self::clean_environment(command);
        command.env("GIT_ALLOW_PROTOCOL", if self.ssh { "ssh" } else { "https" });
        // The longest prefix wins over a shorter insteadOf rule.
        let mut options = vec![(format!("url.{}.insteadOf", self.url), self.url)];
        if self.ssh {
            super::ssh::prepare(command, non_interactive);
        } else {
            // Git's URL-specific settings take priority over general settings.
            // Override both forms, without changing credential.helper or sslCAInfo.
            options.extend([
                ("http.sslVerify".to_owned(), "true"),
                ("http.followRedirects".to_owned(), "false"),
                (format!("http.{}.sslVerify", self.url), "true"),
                (format!("http.{}.followRedirects", self.url), "false"),
            ]);
        }
        if non_interactive && !self.ssh {
            // Existing helpers are still queried. Suppress UI and terminal
            // fallback even on Git versions predating credential.interactive.
            options.extend([
                ("credential.interactive".to_owned(), "false"),
                (format!("credential.{}.interactive", self.url), "false"),
                ("core.askPass".to_owned(), ""),
            ]);
            command
                .env("GIT_ASKPASS", "")
                .env("SSH_ASKPASS", "")
                .env("SSH_ASKPASS_REQUIRE", "never")
                .env("GCM_INTERACTIVE", "never")
                .env("GCM_GUI_PROMPT", "0");
        }
        command.env("GIT_CONFIG_COUNT", options.len().to_string());
        for (i, (key, value)) in options.into_iter().enumerate() {
            command
                .env(format!("GIT_CONFIG_KEY_{i}"), key)
                .env(format!("GIT_CONFIG_VALUE_{i}"), value);
        }
    }

    // A configured rewrite with the exact same prefix can win a tie with
    // our command-local rule. Resolve offline, and retain neither stream.
    pub fn verify_url(&self, mut result: Execution) -> Result<Execution, Failure> {
        let line = result
            .stdout
            .strip_suffix(b"\n")
            .ok_or(Failure::Unavailable)?;
        if result.exit_code != 0 || line.strip_suffix(b"\r").unwrap_or(line) != self.url.as_bytes()
        {
            return Err(Failure::Unavailable);
        }
        result.stdout.clear();
        result.stderr.clear();
        Ok(result)
    }

    pub fn complete(
        &self,
        mut result: Execution,
        non_interactive: bool,
        rejected: Option<Diagnostic>,
    ) -> Result<Execution, Failure> {
        let stderr = String::from_utf8_lossy(&result.stderr).to_ascii_lowercase();
        let diagnostic = if self.ssh {
            // OpenSSH can lose the final disconnect packet after Git has
            // already received the requested ref. Still require a successful
            // exit, a nonempty exact reply and no other transport failure.
            let mut text = stderr.trim_end();
            if result.exit_code == 0 && !result.stdout.is_empty() {
                let final_notice = "client_loop: send disconnect: broken pipe";
                if let Some(prefix) = text.strip_suffix(final_notice) {
                    if prefix.is_empty() || prefix.ends_with('\n') {
                        text = prefix;
                    }
                }
            }
            super::ssh::classify(text, non_interactive)
        } else {
            classify(&stderr, non_interactive)
        };
        result.stderr.clear();
        if let Some(reason) = rejected {
            // A denied host must not be mistaken for a missing branch, even
            // when a transport wrapper returns success with empty stdout.
            if result.exit_code == 0 {
                result.exit_code = 128;
            }
            result.stdout.clear();
            result.diagnostic = Some(reason);
        } else if result.exit_code != 0 {
            result.stdout.clear();
            result.diagnostic = Some(diagnostic.unwrap_or(Diagnostic::Other));
        } else if diagnostic.is_some() || !self.valid_reply(&result.stdout) {
            return Err(Failure::Unavailable);
        }
        Ok(result)
    }

    fn valid_reply(&self, bytes: &[u8]) -> bool {
        if bytes.is_empty() {
            return true; // The named branch does not exist.
        }
        let Some((oid, name)) = std::str::from_utf8(bytes)
            .ok()
            .and_then(|s| s.strip_suffix('\n'))
            .and_then(|s| s.split_once('\t'))
        else {
            return false;
        };
        name.strip_suffix('\r').unwrap_or(name) == self.reference
            && matches!(oid.len(), 40 | 64)
            && oid.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
            && oid.bytes().any(|b| b != b'0')
    }
}

// Remote-controlled errors must never offer a local lock retry or an unsafe
// repository grant. Keep these categories independent of the write path.
fn classify(text: &str, non_interactive: bool) -> Option<Diagnostic> {
    let has = |patterns: &[&str]| patterns.iter().any(|p| text.contains(p));
    if has(&[
        "ssl certificate",
        "server certificate",
        "certificate verify failed",
        "certificate verification failed",
        "certificate subject name",
        "certificate problem",
        "self-signed certificate",
        "cert_e_",
        "sec_e_untrusted_root",
        "cert_trust_",
    ]) {
        Some(Diagnostic::Certificate)
    } else if has(&[
        "authentication failed",
        "authentication denied",
        "invalid credentials",
        "returned error: 401",
        "returned error: 403",
    ]) {
        Some(Diagnostic::Authentication)
    } else if has(&[
        "terminal prompts disabled",
        "could not read username",
        "could not read password",
        "could not get a username",
        "could not get a password",
        "unable to get password from user",
        "unable to get username from user",
        "interaction is disabled",
        "user interaction has been disabled",
    ]) {
        Some(if non_interactive {
            Diagnostic::InteractionRequired
        } else {
            Diagnostic::Authentication
        })
    } else if has(&[
        "could not resolve host",
        "failed to connect",
        "could not connect",
    ]) {
        Some(Diagnostic::CannotConnect)
    } else {
        None
    }
}
