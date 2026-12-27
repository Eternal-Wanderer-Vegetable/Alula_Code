//! Local configuration is the source of truth. The fetch URL is evidence
//! supplied by the caller, never a second Git command argument.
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
    Fetch(&'a str, &'a str, Fetch<'a>),
}

#[derive(Clone, Copy)]
pub(super) enum Fetch<'a> {
    First,
    All { prune: bool },
    Branch(&'a str),
}

impl Fetch<'_> {
    // An existing config may contain both "team" and "team/one". Git's
    // wildcard prune for the former would remove the latter's tracking refs.
    fn overlaps(self, name: &str, other: &str) -> bool {
        if name == other {
            return false;
        }
        let key = |s: &str| {
            if cfg!(any(windows, target_os = "macos")) {
                s.to_lowercase()
            } else {
                s.to_owned()
            }
        };
        let other = key(other);
        let Ok(nested) = Path::new(&other).strip_prefix(key(name)) else {
            return false;
        };
        if let Self::Branch(branch) = self {
            let branch = key(branch);
            return nested.starts_with(&branch) || Path::new(&branch).starts_with(nested);
        }
        true
    }

    pub fn configure_fetch(self, command: &mut Command, remote: &str) {
        command.args([
            "fetch",
            "--no-recurse-submodules",
            "--no-prune-tags",
            "--refmap=",
        ]);
        let branch = match self {
            // Only a full fetch can apply the remote's prune policy.
            Self::All { prune } => {
                if prune {
                    command.arg("--prune");
                }
                "*"
            }
            Self::First => {
                command.arg("--no-prune");
                "*"
            }
            Self::Branch(branch) => {
                command.arg("--no-prune");
                branch
            }
        };
        command.args(["--", remote]).arg(format!(
            "+refs/heads/{branch}:refs/remotes/{remote}/{branch}"
        ));
    }
}

pub(super) fn fetch_diagnostic(stderr: &[u8]) -> Option<Diagnostic> {
    let text = String::from_utf8_lossy(stderr);
    for line in text.lines().map(str::trim) {
        if line.starts_with("! [rejected]") && line.ends_with("(would clobber existing tag)") {
            return Some(Diagnostic::TagConflict);
        }
        if line.starts_with("fatal: couldn't find remote ref ") {
            return Some(Diagnostic::UnknownRevision);
        }
        if line.starts_with("fatal: ")
            && (line.ends_with("does not appear to be a git repository")
                || line.starts_with("fatal: Could not read from remote repository.")
                || line.ends_with("not found"))
        {
            return Some(Diagnostic::CannotConnect);
        }
    }
    None
}

pub(super) fn name(s: &str) -> bool {
    super::branch(s) && !s.ends_with('.') && !s.contains('"')
}

fn local_url(url: &str, allow_missing: bool) -> bool {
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
        && match dir.symlink_metadata() {
            Ok(m) => m.is_dir(),
            Err(err) => allow_missing && err.kind() == std::io::ErrorKind::NotFound,
        }
}

pub(super) fn address(url: &str, allow_missing: bool) -> bool {
    !url.is_empty()
        && url.len() <= 4096
        && !url.contains(['?', '#'])
        && !url.chars().any(char::is_control)
        && (Remote::for_fetch(url).is_some() || local_url(url, allow_missing))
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
                if op == "remote"
                    && action == "add"
                    && sep == "--"
                    && name(n)
                    && address(url, false) =>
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
                    && address(url, false) =>
            {
                Some(Self::Fetch(n, url, Fetch::First))
            }
            [op, flag, map, rest @ ..]
                if op == "fetch" && flag == "--no-recurse-submodules" && map == "--refmap=" =>
            {
                let prune = rest.first().is_some_and(|arg| arg == "--prune");
                let [sep, n, url, tail @ ..] = &rest[usize::from(prune)..] else {
                    return None;
                };
                if sep != "--" || !name(n) || !address(url, true) {
                    return None;
                }
                let mode = match tail {
                    [] => Fetch::All { prune },
                    [reference] => {
                        let branch = reference.strip_prefix("refs/heads/")?;
                        if !super::branch(branch) || branch.ends_with('.') {
                            return None;
                        }
                        Fetch::Branch(branch)
                    }
                    _ => return None,
                };
                Some(Self::Fetch(n, url, mode))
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
        delete_ref: Option<super::delete_ref::DeleteRef<'_>>,
    ) -> Result<(), Failure> {
        let n = match self {
            Self::List => return Ok(()),
            Self::Add(n) | Self::Remove(n) | Self::Fetch(n, ..) => n,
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
        let pushing = req.args[0] == "push" || delete_ref.is_some();
        let mut push_url = None;
        let mut repeated = false;
        for entry in std::str::from_utf8(&list.stdout)
            .map_err(|_| Failure::WriteChanged)?
            .split_terminator('\0')
        {
            let (key, value) = entry.split_once('\n').ok_or(Failure::WriteChanged)?;
            let (other, field) = key
                .strip_prefix("remote.")
                .and_then(|s| s.rsplit_once('.'))
                .ok_or(Failure::WriteChanged)?;
            if let Self::Fetch(_, _, fetch) = self {
                if fetch.overlaps(n, other) {
                    return Err(Failure::WriteChanged);
                }
            }
            if other != n {
                continue;
            }
            if matches!(field, "url" | "pushurl") {
                exists = true
            }
            if field == "url" && target.replace(value).is_some() {
                repeated = true;
            }
            if pushing && field == "pushurl" && push_url.replace(value).is_some() {
                return Err(Failure::WriteChanged);
            }
        }
        if delete_ref.is_some_and(|p| p.branch && p.readback.is_none())
            && (repeated || push_url.is_some() && push_url != target)
        {
            return Err(Failure::WriteChanged);
        }
        match self {
            Self::Add(_) if !exists => Ok(()),
            Self::Remove(_) if exists => Ok(()),
            Self::Fetch(_, url, _)
                if target.is_some()
                    && (push_url.is_some() || !repeated)
                    && push_url.or(target) == Some(url) =>
            {
                Ok(())
            }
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
                let fetch = matches!(self, Self::Fetch(..))
                    .then(|| fetch_diagnostic(&out.stderr))
                    .flatten();
                out.diagnostic = Some(fetch.unwrap_or_else(|| {
                    match crate::diagnose(&out.stderr, out.exit_code) {
                        Some(
                            d @ (Diagnostic::Permission
                            | Diagnostic::DiskFull
                            | Diagnostic::RefLocked
                            | Diagnostic::WriteFailed),
                        ) => d,
                        _ => Diagnostic::Other,
                    }
                }));
            }
        }
        out.stderr.clear();
        Ok(out)
    }

    pub fn inspect_options(self, mut result: Execution) -> Result<Execution, Failure> {
        let name = match self {
            Self::Remove(n) | Self::Fetch(n, ..) => n,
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
