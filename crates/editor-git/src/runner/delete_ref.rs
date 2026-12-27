//! Remote ref pickers and single, conditional deletes. Preserve raw tag
//! identities (including unpeeled objects absent from the local database).
use super::remote::{self, Action, Fetch};
use super::{execute, Execution, Failure, Invocation, GRAPH_REFS};
use crate::Diagnostic;
use std::{collections::HashSet, process::Command, sync::atomic::AtomicBool};

pub(super) const OPTIONS: [&str; 4] = [
    "config",
    "--null",
    "--get-regexp",
    r"^remote\..*\.(fetch|vcs|mirror|receivepack|uploadpack)$",
];

#[derive(Clone, Copy)]
pub(super) struct DeleteRef<'a> {
    pub catalog: &'a str,
    pub action: Action<'a>,
    pub branch: bool,
    pub target: Option<(&'a str, &'a str)>,
    // A post-interruption check is a silent read of one approved push URL.
    // It neither relies on nor updates local tracking references.
    pub readback: Option<&'a str>,
    remote: &'a str,
    url: &'a str,
}

fn valid_oid(id: &str) -> bool {
    matches!(id.len(), 40 | 64)
        && id.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
        && id.bytes().any(|b| b != b'0')
}

impl<'a> DeleteRef<'a> {
    pub fn parse(args: &'a [String], expected: Option<&'a str>) -> Option<Self> {
        let mut readback = None;
        let (catalog, remote, url, branch, target, scope) = match args {
            [op, refs, heads, sep, remote, url, reference]
                if op == "ls-remote" && refs == "--refs" && heads == "--heads" && sep == "--" =>
            {
                let name = reference.strip_prefix("refs/heads/")?;
                if !remote::name(name) {
                    return None;
                }
                readback = Some(reference.as_str());
                (expected?, remote, url, true, None, Fetch::Branch(name))
            }
            [op, refs, kind, sep, remote, url]
                if op == "ls-remote"
                    && refs == "--refs"
                    && sep == "--"
                    && matches!(kind.as_str(), "--heads" | "--tags") =>
            {
                (
                    expected?,
                    remote,
                    url,
                    kind == "--heads",
                    None,
                    Fetch::First,
                )
            }
            [op, porcelain, recurse, delete, sep, remote, url, reference]
                if op == "push"
                    && porcelain == "--porcelain"
                    && recurse == "--no-recurse-submodules"
                    && delete == "--delete"
                    && sep == "--" =>
            {
                let (catalog, approval) = expected?.split_once('\n')?;
                let id = approval.strip_prefix(&format!("delete {remote} {reference} "))?;
                if !valid_oid(id) {
                    return None;
                }
                let (short, scope) = if let Some(name) = reference.strip_prefix("refs/heads/") {
                    (name, Fetch::Branch(name))
                } else {
                    (reference.strip_prefix("refs/tags/")?, Fetch::First)
                };
                if !remote::name(short) {
                    return None;
                }
                (
                    catalog,
                    remote,
                    url,
                    matches!(scope, Fetch::Branch(_)),
                    Some((reference.as_str(), id)),
                    scope,
                )
            }
            _ => return None,
        };
        if !remote::name(remote)
            || !remote::address(url, true)
            || !catalog
                .strip_prefix("remote:")
                .is_some_and(|s| s.len() == 64 && valid_oid(s))
        {
            return None;
        }
        Some(Self {
            catalog,
            action: Action::Fetch(remote, url, scope),
            branch,
            target,
            readback,
            remote,
            url,
        })
    }

    pub fn configure(self, cmd: &mut Command) {
        if let Some((reference, id)) = self.target {
            cmd.env_remove("GIT_PUSH_OPTION_COUNT")
                .args([
                    "-c",
                    "core.quotePath=false",
                    "-c",
                    "push.autoSetupRemote=false",
                    "-c",
                    "push.pushOption=",
                    "push",
                    "--porcelain",
                    "--no-recurse-submodules",
                    "--no-force",
                    "--no-follow-tags",
                    "--no-prune",
                ])
                .arg(format!("--force-with-lease={reference}:{id}"))
                .args(["--", self.remote])
                .arg(format!(":{reference}"));
        } else {
            // The selected receiver can have a push URL different from the
            // fetch URL. The literal is independently resolved offline first.
            cmd.args([
                "ls-remote",
                "--refs",
                if self.branch { "--heads" } else { "--tags" },
                "--",
                self.url,
            ]);
            if let Some(reference) = self.readback {
                cmd.arg(reference);
            }
        }
    }

    // A push updates mapped tracking refs locally. A custom mapping must
    // never delete a local tag, branch or another receiver's tracking ref.
    pub fn inspect_options(self, out: &Execution) -> Result<(), Failure> {
        let prefix = format!("remote.{}.", self.remote);
        let mut mapping = None;
        for row in std::str::from_utf8(&out.stdout)
            .map_err(|_| Failure::WriteChanged)?
            .split_terminator('\0')
        {
            let (key, value) = row.split_once('\n').ok_or(Failure::WriteChanged)?;
            match key.strip_prefix(&prefix) {
                Some("receivepack" | "uploadpack") => return Err(Failure::WriteChanged),
                Some("fetch") => {
                    let value = value.strip_prefix('+').unwrap_or(value);
                    if mapping.replace(value).is_some() {
                        return Err(Failure::WriteChanged);
                    }
                }
                _ => (),
            }
        }
        if self.readback.is_some() {
            return Ok(());
        }
        match mapping {
            Some(m) if m == format!("refs/heads/*:refs/remotes/{}/*", self.remote) => Ok(()),
            Some(m) if self.branch => {
                let (src, dst) = m.split_once(':').ok_or(Failure::WriteChanged)?;
                let short = src
                    .strip_prefix("refs/heads/")
                    .ok_or(Failure::WriteChanged)?;
                if !remote::name(short)
                    || self.target.is_some_and(|(name, _)| name != src)
                    || dst != format!("refs/remotes/{}/{short}", self.remote)
                {
                    return Err(Failure::WriteChanged);
                }
                Ok(())
            }
            None if !self.branch => Ok(()),
            _ => Err(Failure::WriteChanged),
        }
    }

    pub fn check(self, req: &Invocation, cancelled: &AtomicBool) -> Result<(), Failure> {
        let Some((reference, id)) = self.target.filter(|_| self.branch) else {
            return Ok(());
        };
        let read = |args: &[&str]| {
            execute(
                Invocation {
                    executable: req.executable.clone(),
                    root: req.root.clone(),
                    args: args.iter().copied().map(String::from).collect(),
                    timeout_ms: req.timeout_ms.min(5000),
                },
                cancelled,
            )
        };
        let head = read(&["symbolic-ref", "--quiet", "HEAD"])?;
        let current = match head.exit_code {
            0 => Some(
                std::str::from_utf8(&head.stdout)
                    .map_err(|_| Failure::WriteChanged)?
                    .trim_end(),
            ),
            1 => None,
            _ => return Err(Failure::WriteChanged),
        };
        let rows = read(&GRAPH_REFS)?;
        let rows = if rows.exit_code == 0 && rows.stderr.is_empty() {
            std::str::from_utf8(&rows.stdout).map_err(|_| Failure::WriteChanged)?
        } else {
            return Err(Failure::WriteChanged);
        };
        let tracking = format!(
            "refs/remotes/{}/{}",
            self.remote,
            &reference["refs/heads/".len()..]
        );
        let mut found = false;
        let mut active_checked = current.is_none();
        if rows.lines().count() > 1024 {
            return Err(Failure::OutputLimit);
        }
        for line in rows.lines() {
            let fields = line.split('\0').collect::<Vec<_>>();
            let [name, oid, kind, _, _, upstream, symbolic] = fields.as_slice() else {
                return Err(Failure::WriteChanged);
            };
            if Some(*name) == current {
                active_checked = *upstream != tracking;
            }
            if *name == tracking {
                found = *oid == id && *kind == "commit" && symbolic.is_empty();
            }
        }
        if !found || !active_checked {
            return Err(Failure::WriteChanged);
        }
        Ok(())
    }

    fn entries(self, raw: &[u8]) -> Result<(), Failure> {
        let prefix = if self.branch {
            "refs/heads/"
        } else {
            "refs/tags/"
        };
        if !raw.is_empty() && !raw.ends_with(b"\n") {
            return Err(Failure::Unavailable);
        }
        let mut names = HashSet::new();
        for line in std::str::from_utf8(raw)
            .map_err(|_| Failure::Unavailable)?
            .lines()
        {
            let (id, full) = line.split_once('\t').ok_or(Failure::Unavailable)?;
            if !valid_oid(id)
                || !full.strip_prefix(prefix).is_some_and(remote::name)
                || self.readback.is_some_and(|reference| full != reference)
                || !names.insert(full)
            {
                return Err(Failure::Unavailable);
            }
            if names.len() > 1024 {
                return Err(Failure::OutputLimit);
            }
        }
        Ok(())
    }

    pub fn project(
        self,
        mut out: Execution,
        transport: Option<(&super::https::Remote, bool, Option<Diagnostic>)>,
    ) -> Result<Execution, Failure> {
        let raw = std::mem::take(&mut out.stdout);
        let mut diagnostic = remote::fetch_diagnostic(&out.stderr);
        if let Some((reference, _)) = self.target {
            let mut deleted = false;
            for row in String::from_utf8_lossy(&raw).lines() {
                let Some((flag, rest)) = row.split_once('\t') else {
                    continue;
                };
                let Some((mapping, status)) = rest.split_once('\t') else {
                    continue;
                };
                // Rejections use "(delete):<ref>", successes use ":<ref>".
                let source = mapping.strip_suffix(reference);
                if source != Some(":") && !(flag == "!" && source == Some("(delete):")) {
                    return Err(Failure::WriteUnknown);
                }
                if flag == "!" && out.exit_code != 0 {
                    diagnostic = Some(if status.ends_with("(stale info)") {
                        Diagnostic::LeaseRejected
                    } else if status.contains("hook declined") {
                        Diagnostic::HookRejected
                    } else {
                        Diagnostic::PushRejected
                    });
                } else if flag == "-" && status.starts_with("[deleted]") && !deleted {
                    deleted = true;
                } else {
                    return Err(Failure::WriteUnknown);
                }
            }
            if out.exit_code == 0 && !deleted {
                return Err(Failure::WriteUnknown);
            }
            if String::from_utf8_lossy(&out.stderr).contains("deleting a non-existent ref") {
                out.exit_code = 1;
                diagnostic = Some(Diagnostic::LeaseRejected);
            }
        }
        if let Some((remote, silent, rejected)) = transport {
            out = remote.complete(out, silent, rejected)?;
        } else {
            out.stderr.clear();
        }
        if out.exit_code != 0 {
            if matches!(out.diagnostic, None | Some(Diagnostic::Other)) {
                out.diagnostic = Some(diagnostic.unwrap_or(if self.target.is_some() {
                    Diagnostic::PushRejected
                } else {
                    Diagnostic::Other
                }));
            }
        } else if self.target.is_none() {
            self.entries(&raw)?;
            out.stdout = raw;
        }
        Ok(out)
    }
}
