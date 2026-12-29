//! Three explicit operations share the remote guard and the checkout identity.
//! A failed pull can authorize only the precise tags that Git rejected.
use super::remote::{self, Action, Fetch};
use super::{execute, merge_stamp, Execution, Failure, Invocation, GRAPH_REFS};
use crate::Diagnostic;
use sha2::{Digest, Sha256};
use std::{
    collections::VecDeque,
    process::Command,
    sync::{atomic::AtomicBool, Mutex},
    time::{Duration, Instant},
};

const TAG_LIMIT: usize = 64;

#[derive(Clone, Copy)]
enum Transfer<'a> {
    Integrate {
        flags: &'a [String],
        source: &'a str,
    },
    Advance {
        source: &'a str,
        target: &'a str,
        old: &'a str,
    },
    Tags {
        references: &'a [String],
        proof: &'a str,
    },
}

#[derive(Clone, Copy)]
pub(super) struct Pull<'a> {
    pub catalog: &'a str,
    pub action: Action<'a>,
    head: &'a str,
    branch: &'a str,
    remote: &'a str,
    transfer: Transfer<'a>,
}

fn repo_ref(reference: &str) -> Option<&str> {
    let name = reference.strip_prefix("refs/heads/")?;
    (super::branch(name) && !name.ends_with('.')).then_some(name)
}

impl<'a> Pull<'a> {
    pub fn parse(args: &'a [String], expected: Option<&'a str>) -> Option<Self> {
        let mut parts = expected?.split('\n');
        let catalog = parts.next()?;
        let head = parts.next()?;
        let branch = parts.next()?;
        let oid = |s: &str| {
            matches!(s.len(), 40 | 64)
                && s.bytes().all(|b| b.is_ascii_hexdigit())
                && s.bytes().any(|b| b != b'0')
        };
        if !catalog.starts_with("remote:")
            || !oid(head)
            || (branch != "HEAD" && repo_ref(branch).is_none())
        {
            return None;
        }
        let (name, url, transfer, scope) = match args {
            [op, edit, recurse, flags @ .., sep, name, url, source]
                if op == "pull"
                    && edit == "--no-edit"
                    && recurse == "--no-recurse-submodules"
                    && sep == "--" =>
            {
                let mut left = flags;
                for flag in ["--tags", "--autostash", "-r"] {
                    if left.first().is_some_and(|arg| arg == flag) {
                        left = &left[1..];
                    }
                }
                if !left.is_empty() {
                    return None;
                }
                (
                    name,
                    url,
                    Transfer::Integrate { flags, source },
                    Fetch::Branch(repo_ref(source)?),
                )
            }
            [op, recurse, map, sep, name, url, spec]
                if op == "fetch"
                    && recurse == "--no-recurse-submodules"
                    && map == "--refmap="
                    && sep == "--" =>
            {
                let (source, target) = spec.split_once(':')?;
                let old = parts.next()?;
                if !oid(old) || target == branch || repo_ref(target).is_none() {
                    return None;
                }
                (
                    name,
                    url,
                    Transfer::Advance {
                        source,
                        target,
                        old,
                    },
                    Fetch::Branch(repo_ref(source)?),
                )
            }
            [op, recurse, force, sep, name, url, references @ ..]
                if op == "fetch"
                    && recurse == "--no-recurse-submodules"
                    && force == "--force"
                    && sep == "--" =>
            {
                let proof = parts.next()?;
                if !proof.starts_with("tags:")
                    || !(1..=TAG_LIMIT).contains(&references.len())
                    || !references
                        .iter()
                        .all(|r| r.strip_prefix("refs/tags/").is_some_and(remote::name))
                {
                    return None;
                }
                (
                    name,
                    url,
                    Transfer::Tags { references, proof },
                    Fetch::First,
                )
            }
            _ => return None,
        };
        if parts.next().is_some() || !remote::name(name) || !remote::address(url, true) {
            return None;
        }
        Some(Self {
            catalog,
            action: Action::Fetch(name, url, scope),
            head,
            branch,
            remote: name,
            transfer,
        })
    }

    pub fn configure(self, command: &mut Command) {
        match self.transfer {
            Transfer::Integrate { flags, source } => {
                let short = &source["refs/heads/".len()..];
                command
                    .env("GIT_EDITOR", "true")
                    .env("GIT_SEQUENCE_EDITOR", "false")
                    .args([
                        "-c",
                        "color.ui=false",
                        "-c",
                        "fetch.output=full",
                        "pull",
                        "--no-edit",
                        "--no-recurse-submodules",
                        "--no-prune",
                    ])
                    .arg(format!(
                        "--refmap=+{source}:refs/remotes/{}/{short}",
                        self.remote
                    ))
                    .args(flags)
                    .args(["--", self.remote, source]);
            }
            transfer => {
                command.args([
                    "fetch",
                    "--no-recurse-submodules",
                    "--no-tags",
                    "--no-prune",
                    "--no-prune-tags",
                    "--refmap=",
                ]);
                match transfer {
                    Transfer::Advance { source, target, .. } => {
                        command
                            .args(["--", self.remote])
                            .arg(format!("{source}:{target}"));
                    }
                    Transfer::Tags { references, .. } => {
                        command.args(["--force", "--", self.remote]);
                        for r in references {
                            command.arg(format!("{r}:{r}"));
                        }
                    }
                    _ => unreachable!(),
                }
            }
        }
    }

    pub fn check(self, req: &Invocation, cancelled: &AtomicBool) -> Result<(), Failure> {
        let mut proof = None;
        let (target, old) = match self.transfer {
            Transfer::Integrate { .. } => ("HEAD", self.head),
            Transfer::Tags {
                references,
                proof: token,
            } => {
                proof = Some((token, self.binding(req, references, cancelled)?));
                ("HEAD", self.head)
            }
            Transfer::Advance {
                source,
                target,
                old,
            } => {
                let refs = read(req, &GRAPH_REFS, cancelled)?;
                let short = repo_ref(source).ok_or(Failure::Invalid)?;
                let upstream = format!("refs/remotes/{}/{short}", self.remote);
                if !refs.lines().any(|line| {
                    let fields = line.split('\0').collect::<Vec<_>>();
                    matches!(fields.as_slice(), [r, id, "commit", _, _, tracking, ""]
                        if *r == target && *id == old && *tracking == upstream)
                }) {
                    return Err(Failure::WriteChanged);
                }
                let worktrees = read(req, &["worktree", "list", "--porcelain", "-z"], cancelled)?;
                if !worktrees.ends_with('\0')
                    || worktrees
                        .split('\0')
                        .any(|s| s.strip_prefix("branch ") == Some(target))
                {
                    return Err(Failure::WriteChanged);
                }
                (target, old)
            }
        };
        if merge_stamp(req, target, cancelled)? != format!("{}\n{}\n{old}", self.head, self.branch)
        {
            return Err(Failure::WriteChanged);
        }
        if let Some((token, binding)) = proof {
            grant(binding, Some(token))?;
        }
        Ok(())
    }

    fn binding(
        self,
        req: &Invocation,
        references: &[String],
        cancelled: &AtomicBool,
    ) -> Result<[u8; 32], Failure> {
        let refs = read(req, &GRAPH_REFS, cancelled)?;
        let mut hash = Sha256::new();
        for field in [self.catalog, self.head, self.branch, self.remote] {
            hash.update(field.as_bytes());
            hash.update([0]);
        }
        for reference in references {
            let oid = refs
                .lines()
                .find_map(|line| {
                    let mut fields = line.split('\0');
                    let name = fields.next()?;
                    let oid = fields.next()?;
                    (name == reference && fields.nth(4) == Some("")).then_some(oid)
                })
                .ok_or(Failure::WriteChanged)?;
            hash.update(reference.as_bytes());
            hash.update([0]);
            hash.update(oid.as_bytes());
            hash.update([0]);
        }
        Ok(hash.finalize().into())
    }

    pub fn project(
        self,
        req: &Invocation,
        mut out: Execution,
        cancelled: &AtomicBool,
        transport: Option<(&super::https::Remote, bool, Option<Diagnostic>)>,
    ) -> Result<Execution, Failure> {
        let stderr = String::from_utf8_lossy(&out.stderr);
        let integrating = matches!(self.transfer, Transfer::Integrate { .. });
        // Git may report success for the merge, then leave conflicts
        // restoring an autostash. The advisory changed in Git 2.56.
        let conflict = integrating
            && (stderr.contains("Applying autostash resulted in conflicts.")
                || (stderr.contains("Your local changes are stashed, however applying them")
                    && stderr.contains("resulted in conflicts."))
                || (out.exit_code != 0
                    && (stderr.contains("could not apply ")
                        || out
                            .stdout
                            .split(|&b| b == b'\n')
                            .any(|s| s.starts_with(b"CONFLICT (")))));
        let tags = if integrating && out.exit_code != 0 {
            conflicting_tags(&stderr)
        } else {
            None
        };
        let diagnostic = if tags.is_some() {
            Some(Diagnostic::TagConflict)
        } else if conflict {
            Some(Diagnostic::Conflict)
        } else if integrating && out.exit_code != 0 && dirty(&stderr) {
            Some(Diagnostic::DirtyWorkTree)
        } else if out.exit_code != 0 {
            remote::fetch_diagnostic(&out.stderr).or_else(|| {
                match crate::diagnose(&out.stderr, out.exit_code) {
                    Some(
                        d @ (Diagnostic::IdentityMissing
                        | Diagnostic::DiskFull
                        | Diagnostic::WriteFailed),
                    ) => Some(d),
                    _ => Some(Diagnostic::Other),
                }
            })
        } else {
            None
        };
        out.stdout.clear();
        if let Some((remote, silent, rejected)) = transport {
            // A server's advisory can contain unrelated authentication text.
            // Preserve Git's exact rejection, unless the endpoint itself refused.
            if out.exit_code == 0 || tags.is_some() {
                out.stderr.clear();
            }
            out = remote.complete(out, silent, rejected)?;
            if !matches!(out.diagnostic, None | Some(Diagnostic::Other)) {
                return Ok(out);
            }
        } else {
            out.stderr.clear();
        }
        out.diagnostic = diagnostic;
        if let Some(references) = tags {
            if let Ok(token) = self
                .binding(req, &references, cancelled)
                .and_then(|binding| grant(binding, None))
            {
                out.retry_stamp = Some(format!(
                    "{}\n{}\n{}\n{token}",
                    self.catalog, self.head, self.branch
                ));
                for reference in references {
                    out.stdout
                        .extend_from_slice(&reference.as_bytes()["refs/tags/".len()..]);
                    out.stdout.push(0);
                }
            }
        }
        Ok(out)
    }
}

fn read(req: &Invocation, args: &[&str], cancelled: &AtomicBool) -> Result<String, Failure> {
    let check = execute(
        Invocation {
            root: req.root.clone(),
            executable: req.executable.clone(),
            args: args.iter().copied().map(String::from).collect(),
            timeout_ms: req.timeout_ms.min(5000),
        },
        cancelled,
    )?;
    if check.exit_code != 0 {
        return Err(Failure::WriteChanged);
    }
    String::from_utf8(check.stdout).map_err(|_| Failure::WriteChanged)
}

fn dirty(text: &str) -> bool {
    text.lines().any(|line| {
        let Some(message) = line
            .strip_prefix("error: ")
            .or_else(|| line.strip_prefix("fatal: "))
        else {
            return false;
        };
        [
            "Your local changes to the following files would be overwritten by ",
            "The following untracked working tree files would be overwritten by ",
            "The following untracked working tree files would be removed by ",
            "cannot pull with rebase: You have unstaged changes",
            "cannot pull with rebase: Your index contains uncommitted changes",
            "Pulling is not possible because you have unmerged files",
        ]
        .iter()
        .any(|prefix| message.starts_with(prefix))
    })
}

fn conflicting_tags(text: &str) -> Option<Vec<String>> {
    let mut refs = Vec::new();
    for line in text
        .lines()
        .filter(|line| line.ends_with("(would clobber existing tag)"))
    {
        if !line.starts_with(" ! [rejected]") || refs.len() == TAG_LIMIT {
            return None;
        }
        let fields = line.split_whitespace().collect::<Vec<_>>();
        let ["!", "[rejected]", src, "->", dst, "(would", "clobber", "existing", "tag)"] =
            fields.as_slice()
        else {
            return None;
        };
        if src != dst || !remote::name(src) || src.contains('\u{fffd}') {
            return None;
        }
        let reference = format!("refs/tags/{src}");
        if refs.contains(&reference) {
            return None;
        }
        refs.push(reference);
    }
    (!refs.is_empty()).then_some(refs)
}

// Short-lived one-use permissions. A catalog by itself never authorizes a
// forced tag replacement, even for a valid tag in the same repository.
fn grant(binding: [u8; 32], presented: Option<&str>) -> Result<String, Failure> {
    type Ticket = (Instant, String, [u8; 32]);
    static GRANTS: Mutex<VecDeque<Ticket>> = Mutex::new(VecDeque::new());
    let mut grants = GRANTS.lock().map_err(|_| Failure::Unavailable)?;
    grants.retain(|(when, _, _)| when.elapsed() < Duration::from_secs(300));
    if let Some(token) = presented {
        let at = grants
            .iter()
            .position(|(_, id, stamp)| token == id && *stamp == binding)
            .ok_or(Failure::WriteChanged)?;
        grants.remove(at);
        return Ok(String::new());
    }
    let mut bytes = [0; 32];
    getrandom::fill(&mut bytes).map_err(|_| Failure::Unavailable)?;
    let token = format!(
        "tags:{}",
        crate::write_guard::digest_hex(Sha256::digest(bytes))
    );
    if grants.len() == 32 {
        grants.pop_front();
    }
    grants.push_back((Instant::now(), token.clone(), binding));
    Ok(token)
}

#[test]
fn confirmed_tag_diagnostics_take_precedence_over_remote_text() {
    let url = "https://git.example.test/repo";
    let remote = super::https::Remote::for_fetch(url).unwrap();
    let req = Invocation {
        executable: Default::default(),
        root: Default::default(),
        args: [
            "pull",
            "--no-edit",
            "--no-recurse-submodules",
            "--tags",
            "--",
            "one",
            url,
            "refs/heads/main",
        ]
        .map(str::to_owned)
        .into(),
        timeout_ms: 100,
    };
    let stamp = format!(
        "remote:{}\n{}\nrefs/heads/main",
        "a".repeat(64),
        "b".repeat(40)
    );
    let pull = Pull::parse(&req.args, Some(&stamp)).unwrap();
    let out = Execution {
        command:"pull".into(), pid:0, exit_code:1, diagnostic:None, retry_stamp:None,
        stdout:b"private".to_vec(),
        stderr:b"remote: authentication failed on a previous mirror\n ! [rejected]  v1 -> v1 (would clobber existing tag)\n".to_vec(),
    };
    let result = pull
        .project(
            &req,
            out,
            &AtomicBool::new(false),
            Some((&remote, false, None)),
        )
        .unwrap();
    assert_eq!(result.diagnostic, Some(Diagnostic::TagConflict));
    // No local object could be verified. Don't issue a grant or any tag list.
    assert!(result.retry_stamp.is_none() && result.stdout.is_empty() && result.stderr.is_empty());
}
