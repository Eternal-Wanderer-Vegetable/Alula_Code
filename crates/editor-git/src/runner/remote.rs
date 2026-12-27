//! Local configuration is the source of truth. The last fetch argument is
//! evidence supplied by the caller, never a second Git command argument.
use super::https::Remote;
use crate::{execute, write_guard::remote::stamp, Diagnostic, Execution, Failure, Invocation};
use std::{
    path::{Component, Path},
    process::Command,
    sync::atomic::AtomicBool,
};

const CATALOG: [&str; 5] = [
    "config",
    "--local",
    "--null",
    "--get-regexp",
    r"^remote\..*\.(url|pushurl)$",
];

// Internal probe only. Resolve effective options (including includes) but
// never expose them or accept a caller-supplied selector.
pub(super) const OPTIONS: [&str; 4] = [
    "config",
    "--null",
    "--get-regexp",
    r"^remote\..*\.(fetch|vcs|uploadpack|mirror)$",
];

#[derive(Clone, Copy)]
pub(super) enum Action<'a> {
    List,
    Add(&'a str),
    Remove(&'a str),
    Fetch(&'a str, &'a str),
}

fn name(s: &str) -> bool {
    super::branch(s) && !s.ends_with('.') && !s.contains('"')
}

fn local_url(url: &str) -> bool {
    let decoded;
    let path = if let Some(raw) = url.strip_prefix("file://") {
        if !raw.starts_with('/') || raw.starts_with("//") || raw.contains('\\') {
            return false;
        }
        let mut bytes = Vec::with_capacity(raw.len());
        let mut chars = raw.bytes();
        while let Some(b) = chars.next() {
            if b == b'%' {
                let Some(hi) = chars.next().and_then(|c| (c as char).to_digit(16)) else {
                    return false;
                };
                let Some(lo) = chars.next().and_then(|c| (c as char).to_digit(16)) else {
                    return false;
                };
                let value = (hi * 16 + lo) as u8;
                if matches!(value, b'/' | b'\\' | b'?' | b'#' | b'.') || value.is_ascii_control() {
                    return false;
                }
                bytes.push(value);
            } else {
                bytes.push(b)
            }
        }
        let Ok(value) = String::from_utf8(bytes) else {
            return false;
        };
        decoded = value;
        if cfg!(windows) {
            &decoded[1..]
        } else {
            decoded.as_str()
        }
    } else {
        url
    };
    if path.starts_with("//") || path.starts_with('\\') || path.chars().any(char::is_control) {
        return false;
    }
    let dir = Path::new(path);
    dir.is_absolute()
        && dir.components().all(|c| c != Component::ParentDir)
        && dir.symlink_metadata().is_ok_and(|m| m.is_dir())
}

fn address(url: &str) -> bool {
    !url.is_empty()
        && url.len() <= 4096
        && !url.contains(['?', '#'])
        && !url.chars().any(char::is_control)
        && (Remote::for_fetch(url).is_some() || local_url(url))
}

impl<'a> Action<'a> {
    pub fn parse(args: &'a [String], expected: Option<&str>) -> Option<Self> {
        if args == CATALOG && expected.is_none() {
            return Some(Self::List);
        }
        let hash = expected?.strip_prefix("remote:")?;
        if hash.len() != 64
            || !hash
                .bytes()
                .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        {
            return None;
        }
        match args {
            [op, action, sep, n, url]
                if op == "remote" && action == "add" && sep == "--" && name(n) && address(url) =>
            {
                Some(Self::Add(n))
            }
            [op, action, sep, n]
                if op == "remote" && action == "remove" && sep == "--" && name(n) =>
            {
                Some(Self::Remove(n))
            }
            [op, flag, sep, n, url]
                if op == "fetch"
                    && flag == "--no-recurse-submodules"
                    && sep == "--"
                    && name(n)
                    && address(url) =>
            {
                Some(Self::Fetch(n, url))
            }
            _ => None,
        }
    }

    pub fn prepare(self, cmd: &mut Command, resolve: bool) {
        Remote::clean_environment(cmd);
        cmd.env("GIT_DIR", ".git")
            .env("GIT_WORK_TREE", ".")
            .env_remove("GIT_CONFIG_COUNT")
            .env(
                "GIT_ALLOW_PROTOCOL",
                if !resolve && matches!(self, Self::Fetch(..)) {
                    "file"
                } else {
                    ""
                },
            );
    }

    pub fn receipt(self, req: &Invocation, cancelled: &AtomicBool) -> Result<String, Failure> {
        stamp(&req.root, !matches!(self, Self::List), cancelled).ok_or(Failure::WriteChanged)
    }

    pub fn check(
        self,
        req: &Invocation,
        expected: Option<&str>,
        cancelled: &AtomicBool,
    ) -> Result<(), Failure> {
        let n = match self {
            Self::List => return Ok(()),
            Self::Add(n) | Self::Remove(n) | Self::Fetch(n, _) => n,
        };
        if Some(self.receipt(req, cancelled)?.as_str()) != expected {
            return Err(Failure::WriteChanged);
        }
        let list = execute(
            Invocation {
                executable: req.executable.clone(),
                root: req.root.clone(),
                args: CATALOG.map(str::to_owned).into(),
                timeout_ms: req.timeout_ms.min(5000),
            },
            cancelled,
        )?;
        if list.retry_stamp.as_deref() != expected {
            return Err(Failure::WriteChanged);
        }
        let mut exists = false;
        let mut target = None;
        for entry in std::str::from_utf8(&list.stdout)
            .map_err(|_| Failure::WriteChanged)?
            .split_terminator('\0')
        {
            let (key, value) = entry.split_once('\n').ok_or(Failure::WriteChanged)?;
            let Some(suffix) = key.strip_prefix("remote.").and_then(|s| s.strip_prefix(n)) else {
                continue;
            };
            if matches!(suffix, ".url" | ".pushurl") {
                exists = true
            }
            if suffix == ".url"
                && target.replace(value).is_some()
                && matches!(self, Self::Fetch(..))
            {
                return Err(Failure::WriteChanged);
            }
        }
        match self {
            Self::Add(_) if !exists => Ok(()),
            Self::Remove(_) if exists => Ok(()),
            Self::Fetch(_, url) if target == Some(url) => Ok(()),
            _ => Err(Failure::WriteChanged),
        }
    }

    pub fn complete(
        self,
        mut out: Execution,
        req: &Invocation,
        before: Option<&str>,
        cancelled: &AtomicBool,
    ) -> Result<Execution, Failure> {
        let ok = out.exit_code == 0;
        if matches!(self, Self::List) && (ok || out.exit_code == 1) {
            let after = self.receipt(req, cancelled)?;
            if before != Some(&after) {
                return Err(Failure::WriteChanged);
            }
            if (ok && !out.stdout.ends_with(&[0]))
                || (!ok && (!out.stdout.is_empty() || !out.stderr.is_empty()))
            {
                return Err(Failure::Unavailable);
            }
            out.retry_stamp = Some(after);
        } else {
            out.stdout.clear();
            if !ok {
                out.diagnostic = Some(match crate::diagnose(&out.stderr, out.exit_code) {
                    Some(
                        d @ (Diagnostic::Permission
                        | Diagnostic::DiskFull
                        | Diagnostic::RefLocked
                        | Diagnostic::WriteFailed),
                    ) => d,
                    _ => Diagnostic::Other,
                });
            }
        }
        out.stderr.clear();
        Ok(out)
    }

    pub fn inspect_options(self, mut result: Execution) -> Result<Execution, Failure> {
        let name = match self {
            Self::Remove(n) | Self::Fetch(n, _) => n,
            _ => return Err(Failure::Invalid),
        };
        if !matches!(result.exit_code, 0 | 1) || !result.stderr.is_empty() {
            return Err(Failure::WriteChanged);
        }
        let prefix = format!("remote.{name}.");
        let destination = format!("refs/remotes/{name}/");
        let entries = std::str::from_utf8(&result.stdout).map_err(|_| Failure::WriteChanged)?;
        for entry in entries.split_terminator('\0') {
            let (key, value) = entry.split_once('\n').ok_or(Failure::WriteChanged)?;
            let Some(field) = key.strip_prefix(&prefix) else {
                continue;
            };
            match field {
                "vcs" | "uploadpack" if matches!(self, Self::Fetch(..)) => {
                    return Err(Failure::WriteChanged)
                }
                "mirror" if !matches!(value, "false" | "off" | "no" | "0") => {
                    return Err(Failure::WriteChanged)
                }
                "fetch"
                    if value
                        .split_once(':')
                        .is_some_and(|(_, dst)| !dst.starts_with(&destination)) =>
                {
                    return Err(Failure::WriteChanged)
                }
                _ => {}
            }
        }
        result.stdout.clear();
        Ok(result)
    }
}
