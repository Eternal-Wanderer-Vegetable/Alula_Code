//! Ordinary pushes only. The remote and URL are independently verified and
//! every explicit refspec uses a pinned object, with no leading force marker.
use super::remote::{self, Action, Fetch};
use super::{execute, merge_stamp, Execution, Failure, Invocation, GRAPH_REFS};
use crate::Diagnostic;
use std::{collections::BTreeMap, process::Command, sync::atomic::AtomicBool};

pub(super) const OPTIONS: [&str; 4] = [
    "config",
    "--null",
    "--get-regexp",
    r"^(remote\..*\.(fetch|vcs|mirror|receivepack|push)|remote\.pushdefault|branch\..*\.(remote|merge|pushremote)|push\.default)$",
];

pub(super) fn preference(args: &[String]) -> bool {
    matches!(args,[op,get,key] if op=="config" && get=="--get" && (key=="remote.pushDefault" ||
        key.strip_prefix("branch.").and_then(|s|s.strip_suffix(".pushRemote")).is_some_and(remote::name)))
}

pub(super) fn preference_output(mut out: Execution) -> Result<Execution, Failure> {
    if !out.stderr.is_empty() {
        return Err(Failure::Unavailable);
    }
    match out.exit_code {
        1 if out.stdout.is_empty() => (),
        0 => {
            let value = std::str::from_utf8(&out.stdout).map_err(|_| Failure::Invalid)?;
            let line = value.strip_suffix('\n').ok_or(Failure::Invalid)?;
            if !remote::name(line.strip_suffix('\r').unwrap_or(line)) {
                return Err(Failure::Invalid);
            }
        }
        _ => return Err(Failure::Unavailable),
    }
    out.retry_stamp = None;
    Ok(out)
}

pub(super) struct Push<'a> {
    pub action: Action<'a>,
    pub catalog: &'a str,
    pub publish: bool,
    head: &'a str,
    current: &'a str,
    remote: &'a str,
    destination: Option<&'a str>,
    default: bool,
    follow: bool,
    tags: BTreeMap<&'a str, &'a str>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Step {
    Send,
    SetUpstream,
    Verify,
}

fn target(reference: &str) -> Option<&str> {
    let name = reference.strip_prefix("refs/heads/")?;
    (super::branch(name) && !name.ends_with('.')).then_some(name)
}

impl<'a> Push<'a> {
    pub fn parse(args: &'a [String], expected: Option<&'a str>) -> Option<Self> {
        let [op, format, recurse, rest @ ..] = args else {
            return None;
        };
        let mut rest = rest;
        if op != "push" || format != "--porcelain" || recurse != "--no-recurse-submodules" {
            return None;
        }
        let mut fields = expected?.split('\n');
        let catalog = fields.next()?;
        let head = fields.next()?;
        let current = fields.next()?;
        let oid = |s: &str| {
            matches!(s.len(), 40 | 64)
                && s.bytes().all(|c| matches!(c,b'0'..=b'9'|b'a'..=b'f'))
                && s.bytes().any(|b| b != b'0')
        };
        if !catalog.starts_with("remote:")
            || !oid(head)
            || (current != "HEAD" && target(current).is_none())
        {
            return None;
        }
        let all = rest.first().is_some_and(|flag| flag == "--tags");
        let follow = rest.first().is_some_and(|flag| flag == "--follow-tags");
        let publish = rest.first().is_some_and(|flag| flag == "--set-upstream");
        if all || follow || publish {
            rest = &rest[1..];
        }
        let default = rest
            .first()
            .is_some_and(|flag| flag == "--alula-default-push");
        if default && !publish {
            rest = &rest[1..];
        }
        let [end, remote, url, specs @ ..] = rest else {
            return None;
        };
        if end != "--" || !remote::name(remote) || !remote::address(url, true) {
            return None;
        }
        let (destination, scope) = match specs {
            [] if all => (None, Fetch::First),
            [spec] if !all && current != "HEAD" => {
                let (source, dest) = spec.split_once(':')?;
                if source != current || publish && dest != current {
                    return None;
                }
                (Some(dest), Fetch::Branch(target(dest)?))
            }
            _ => return None,
        };
        let mut tags = BTreeMap::new();
        let mut length = 0;
        for row in fields {
            let (id, reference) = row.split_once(' ')?;
            if !(all || follow)
                || tags.len() >= 1024
                || !oid(id)
                || id.len() != head.len()
                || !reference
                    .strip_prefix("refs/tags/")
                    .is_some_and(remote::name)
                || tags.insert(reference, id).is_some()
            {
                return None;
            }
            length += row.len() + 2;
        }
        if all && (tags.is_empty() || length > if cfg!(windows) { 24000 } else { 524288 }) {
            return None;
        }
        Some(Self {
            action: Action::Fetch(remote, url, scope),
            catalog,
            publish,
            head,
            current,
            remote,
            destination,
            default,
            follow,
            tags,
        })
    }

    pub fn inspect_options(&self, result: &mut Execution) -> Result<(), Failure> {
        let options = std::str::from_utf8(&result.stdout).map_err(|_| Failure::WriteChanged)?;
        let prefix = format!("remote.{}.", self.remote);
        let branch = self.current.strip_prefix("refs/heads/").unwrap_or("");
        let owner = format!("branch.{branch}.");
        let mut preferred = None;
        let mut fallback = None;
        let mut upstream = None;
        let mut merge = None;
        let mut policy = "simple";
        let mut mapped = false;
        let mut tracking = None;
        for entry in options.split_terminator('\0') {
            let (key, value) = entry.split_once('\n').ok_or(Failure::WriteChanged)?;
            match key.strip_prefix(&prefix) {
                Some("receivepack") => return Err(Failure::WriteChanged),
                Some("push") => mapped = true,
                Some("fetch") if self.publish => {
                    let mapping = value.strip_prefix('+').unwrap_or(value);
                    if tracking.replace(mapping).is_some() {
                        return Err(Failure::WriteChanged);
                    }
                }
                _ => (),
            }
            match key.strip_prefix(&owner) {
                Some("remote") => upstream = Some(value),
                Some("merge") => merge = Some(value),
                Some("pushremote") => preferred = Some(value),
                _ => (),
            }
            if key == "remote.pushdefault" {
                fallback = Some(value);
            }
            if key == "push.default" {
                policy = value;
            }
        }
        // An upstream whose destination no longer exists is still configured.
        // Require a single fetch mapping that Git can reverse unambiguously.
        if self.publish
            && (upstream.is_some()
                || merge.is_some()
                || !tracking.is_some_and(|mapping| {
                    mapping == format!("refs/heads/*:refs/remotes/{}/*", self.remote)
                        || mapping
                            == format!("{}:refs/remotes/{}/{branch}", self.current, self.remote)
                }))
        {
            result.diagnostic = Some(Diagnostic::UnsupportedPushTarget);
        }
        // push/pushRef explicitly name the configured upstream. Only the
        // upstream application's bare --tags/--follow-tags select a push remote.
        if self.default && (self.follow || self.destination.is_none()) {
            let selected = preferred.or(fallback).or(upstream);
            let different = upstream != Some(self.remote);
            let invalid_branch = self.follow
                && match policy {
                    "simple" if different => self.destination != Some(self.current),
                    "simple" => self.destination != Some(self.current) || self.destination != merge,
                    "current" => self.destination != Some(self.current),
                    "upstream" | "tracking" => different || self.destination != merge,
                    _ => true,
                };
            if mapped || selected.is_some_and(|n| n != self.remote) || invalid_branch {
                result.diagnostic = Some(Diagnostic::UnsupportedPushTarget);
            }
        }
        Ok(())
    }

    pub fn check(
        &self,
        req: &Invocation,
        cancelled: &AtomicBool,
        step: Step,
    ) -> Result<(), Failure> {
        let default = self.default && !self.follow && self.destination.is_some();
        if default || self.follow || self.destination.is_none() || self.publish {
            let out = execute(
                Invocation {
                    executable: req.executable.clone(),
                    root: req.root.clone(),
                    args: GRAPH_REFS.map(str::to_owned).into(),
                    timeout_ms: req.timeout_ms.min(5000),
                },
                cancelled,
            )?;
            let refs = std::str::from_utf8(&out.stdout).map_err(|_| Failure::WriteChanged)?;
            if out.exit_code != 0 || refs.lines().count() > 1024 {
                return Err(Failure::WriteChanged);
            }
            let upstream = self.destination.map(|dest| {
                format!(
                    "refs/remotes/{}/{}",
                    self.remote,
                    &dest["refs/heads/".len()..]
                )
            });
            let mut tracked = false;
            let mut source_matches = false;
            let mut published = false;
            let mut tags = 0;
            for line in refs.lines() {
                let fields = line.split('\0').collect::<Vec<_>>();
                let [name, id, kind, _, _, tracking, symbolic] = fields.as_slice() else {
                    return Err(Failure::WriteChanged);
                };
                if *name == self.current && *id == self.head && symbolic.is_empty() {
                    tracked = upstream.as_deref() == Some(*tracking);
                    source_matches = *kind == "commit"
                        && if step == Step::Verify {
                            tracked
                        } else {
                            tracking.is_empty()
                        };
                }
                if self.publish && upstream.as_deref() == Some(*name) {
                    if !symbolic.is_empty() || *kind != "commit" {
                        return Err(Failure::WriteChanged);
                    }
                    published = *id == self.head;
                }
                if name.starts_with("refs/tags/") && (self.follow || self.destination.is_none()) {
                    if !symbolic.is_empty() || self.tags.get(name) != Some(id) {
                        return Err(Failure::WriteChanged);
                    }
                    tags += 1;
                }
            }
            if default && !tracked || tags != self.tags.len() {
                return Err(Failure::WriteChanged);
            }
            if self.publish && (!source_matches || step != Step::Send && !published) {
                return Err(Failure::WriteChanged);
            }
        }
        if merge_stamp(req, "HEAD", cancelled)?
            != format!("{}\n{}\n{}", self.head, self.current, self.head)
        {
            return Err(Failure::WriteChanged);
        }
        Ok(())
    }

    // Git push -u requires a mutable local ref. Send only the approved OID
    // instead and let Git set its upstream after the tracking ref is verified.
    pub fn set_upstream(&self, command: &mut Command) -> Result<(), Failure> {
        if !self.publish {
            return Err(Failure::Invalid);
        }
        let branch = target(self.current).ok_or(Failure::Invalid)?;
        command
            .args(["-c", "branch.autoSetupRebase=never", "branch"])
            .arg(format!(
                "--set-upstream-to=refs/remotes/{}/{branch}",
                self.remote
            ))
            .args(["--", branch]);
        Ok(())
    }

    pub fn configure(&self, command: &mut Command) {
        command
            .env_remove("GIT_PUSH_OPTION_COUNT")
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
                "--no-prune",
            ])
            .arg(if self.follow {
                "--follow-tags"
            } else {
                "--no-follow-tags"
            })
            .args(["--", self.remote]);
        if let Some(dest) = self.destination {
            command.arg(format!("{}:{dest}", self.head));
        } else {
            for (tag, id) in &self.tags {
                command.arg(format!("{id}:{tag}"));
            }
        }
    }

    fn report(&self, out: &Execution) -> Result<Option<Diagnostic>, Failure> {
        let mut branch = false;
        let mut tags = 0;
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            let Some((flag, fields)) = line.split_once('\t') else {
                continue;
            };
            let Some((mapping, summary)) = fields.split_once('\t') else {
                continue;
            };
            let Some((_, dest)) = mapping.split_once(':') else {
                continue;
            };
            if flag == "!" && out.exit_code != 0 {
                return Ok(Some(
                    if summary.starts_with("[remote rejected]") && summary.contains("hook declined")
                    {
                        Diagnostic::HookRejected
                    } else if summary.starts_with("[rejected]")
                        && (summary.contains("(non-fast-forward)")
                            || summary.contains("(fetch first)"))
                    {
                        Diagnostic::NonFastForward
                    } else if dest.starts_with("refs/tags/") && summary.contains("(already exists)")
                    {
                        Diagnostic::TagConflict
                    } else {
                        Diagnostic::PushRejected
                    },
                ));
            }
            if out.exit_code == 0 {
                if !matches!(flag, " " | "*" | "=") {
                    return Err(Failure::WriteUnknown);
                }
                if Some(dest) == self.destination {
                    branch = true;
                } else if self.tags.contains_key(dest) {
                    tags += 1;
                } else {
                    return Err(Failure::WriteUnknown);
                }
            }
        }
        if out.exit_code == 0
            && (branch != self.destination.is_some() || !self.follow && tags != self.tags.len())
        {
            return Err(Failure::WriteUnknown);
        }
        Ok(None)
    }

    pub fn project(
        &self,
        mut out: Execution,
        transport: Option<(&super::https::Remote, bool, Option<Diagnostic>)>,
    ) -> Result<Execution, Failure> {
        let report = self.report(&out)?;
        let fallback = remote::fetch_diagnostic(&out.stderr).unwrap_or(Diagnostic::PushRejected);
        out.stdout.clear();
        if let Some((remote, silent, rejected)) = transport {
            if out.exit_code == 0 || report.is_some() {
                out.stderr.clear();
            }
            out = remote.complete(out, silent, rejected)?;
            if !matches!(out.diagnostic, None | Some(Diagnostic::Other)) {
                return Ok(out);
            }
        } else {
            out.stderr.clear();
        }
        if out.exit_code != 0 {
            out.diagnostic = Some(report.unwrap_or(fallback));
        }
        Ok(out)
    }
}
