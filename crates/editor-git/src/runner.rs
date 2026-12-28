//! Bounded Git invocations. The caller owns a cancellation token for the
//! whole request, including the time before a worker is dispatched.
mod clone;
mod clone_progress;
pub use clone_progress::CloneProgress;
mod delete_ref;
mod https;
mod init;
mod pull;
mod push;
mod remote;
mod ssh;
mod status_limit;

use crate::discard::Discard;
use crate::write_guard::gitlink::update;
use crate::write_guard::{file_delete::Delete, file_move, gitlink, worktree_remove};
use editor_process::{ProcessKind, ProcessMetadata, ProcessSupervisor};
use remote::Action;
use serde::{Deserialize, Serialize};
use std::{
    io::{self, Read},
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Invocation {
    pub executable: PathBuf,
    pub root: PathBuf,
    pub args: Vec<String>,
    pub timeout_ms: u64,
}

pub struct Execution {
    pub command: String,
    pub pid: u32,
    pub exit_code: i32,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
    /// The HTTPS reader projects errors before discarding its private streams.
    pub diagnostic: Option<crate::Diagnostic>,
    pub retry_stamp: Option<String>,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Failure {
    Invalid,
    Cancelled,
    Timeout,
    OutputLimit,
    Unavailable,
    WriteUnknown,
    WriteChanged,
}

fn drain(mut stream: impl Read, limit: usize, overflow: &AtomicBool) -> io::Result<Vec<u8>> {
    let mut buffer = Vec::new();
    let mut chunk = [0; 8192];
    loop {
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            return Ok(buffer);
        }
        if n > limit - buffer.len() {
            overflow.store(true, Ordering::Release);
            // Keep draining a write so its hook cannot fail with a broken pipe.
            io::copy(&mut stream, &mut io::sink())?;
            return Ok(buffer);
        }
        buffer.extend_from_slice(&chunk[..n]);
    }
}

// This is the only configuration write exposed by the runner. Never take
// a suggested command or a path from stderr, or permit wildcard grants.
fn exact_directory_grant(request: &Invocation) -> bool {
    let args = &request.args;
    if args.len() != 5 || args[..4] != ["config", "--global", "--add", "safe.directory"] {
        return false;
    }
    let Some(root) = crate::scan::physical(&request.root) else {
        return false;
    };
    let Some(path) = root.to_str() else {
        return false;
    };
    let expected = if cfg!(windows) {
        path.replace('\\', "/")
    } else {
        path.to_owned()
    };
    expected == args[4]
        && !expected.contains('*')
        && !expected.chars().any(char::is_control)
        && root
            .join(".git")
            .symlink_metadata()
            .is_ok_and(|m| m.is_file() || m.is_dir())
}

// Match the history picker exactly. The extra row detects overflow.
const GRAPH_REFS: [&str; 6] = [
    "for-each-ref",
    "--count=1025",
    "--format=%(refname)%00%(objectname)%00%(objecttype)%00%(*objectname)%00%(*objecttype)%00%(upstream)%00%(symref)",
    "refs/heads",
    "refs/remotes",
    "refs/tags",
];

// Decoration lookup emits repository-relative NUL-delimited paths only.
// Compress ignored directories rather than enumerating their entire contents.
const IGNORED_PATHS: [&str; 6] = [
    "ls-files",
    "--others",
    "--ignored",
    "--exclude-standard",
    "--directory",
    "-z",
];

// Worktree setup intersects two separate queries. Accept only NUL-delimited
// path lists, never arbitrary files as pattern sources or user-supplied flags.
fn worktree_paths(args: &[String]) -> bool {
    if args == ["ls-files", "-z"] {
        return true;
    }
    let Some(options) = args
        .get(4..)
        .filter(|_| args[..4] == ["ls-files", "--others", "--ignored", "-z"])
    else {
        return false;
    };
    let options = match options {
        [dir, rest @ ..] if dir == "--directory" => rest,
        _ => options,
    };
    options == ["--exclude-standard"]
        || ((1..=128).contains(&options.len())
            && options.iter().all(|option| {
                option.strip_prefix("--exclude=").is_some_and(|pattern| {
                    !pattern.is_empty()
                        && pattern.len() <= 4096
                        && !pattern.contains(['\0', '\n', '\r'])
                })
            }))
}

// Merge Editor reads just the selected file's unmerged index stages.
fn merge_stages(args: &[String]) -> bool {
    let [literal, op, mode, zero, separator, path] = args else {
        return false;
    };
    literal == "--literal-pathspecs"
        && op == "ls-files"
        && mode == "-u"
        && zero == "-z"
        && separator == "--"
        && !path.is_empty()
        && !path.contains('\0')
        && !path.ends_with('/')
        && std::path::Path::new(path).components().all(|part| {
            matches!(part, std::path::Component::Normal(s) if !s.eq_ignore_ascii_case(".git"))
        })
}

fn checked_blame(args: &[String]) -> bool {
    let [verb, root, mode, encoding, rest @ ..] = args else {
        return false;
    };
    if verb != "blame"
        || root != "--root"
        || mode != "--incremental"
        || encoding != "--encoding=UTF-8"
    {
        return false;
    }
    let rest = match rest {
        [flag, tail @ ..] if flag == "-w" => tail,
        _ => rest,
    };
    let [oid, separator, name] = rest else {
        return false;
    };
    matches!(oid.len(), 40 | 64)
        && oid.bytes().all(|b| b.is_ascii_hexdigit())
        && separator == "--"
        && !name.is_empty()
        && !name.contains('\0')
        && std::path::Path::new(name).components().all(|part| {
            matches!(part, std::path::Component::Normal(s) if !s.eq_ignore_ascii_case(".git"))
        })
}

// Only the bounded, index-only form produced by the hunk editor is a
// supported write. In particular never accept apply's worktree defaults.
fn checked_patch(args: &[String]) -> bool {
    let Some((file, options)) = args.split_last() else {
        return false;
    };
    if options != ["apply", "--cached", "--whitespace=nowarn", "--"]
        && options
            != [
                "apply",
                "--cached",
                "--whitespace=nowarn",
                "--reverse",
                "--",
            ]
    {
        return false;
    }
    let file = std::path::Path::new(file);
    file.is_absolute()
        && file.file_name().is_some_and(|name| name == "change.patch")
        && file
            .symlink_metadata()
            .is_ok_and(|m| m.is_file() && (1..=8_000_000).contains(&m.len()))
}

// Creation only. Never allow a reset (-B), forced checkout, arbitrary
// revision expression, path checkout or automatic upstream configuration.
fn new_branch_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 4096
        && !name.starts_with('-')
        && !name.contains("@{")
        && !name.chars().any(char::is_control)
}

fn create_branch(args: &[String]) -> bool {
    matches!(args, [op, quiet, create, name, track, ignore, tip, end]
        if op == "checkout" && quiet == "-q" && create == "-b" && new_branch_name(name)
            && track == "--no-track" && ignore == "--no-overwrite-ignore" && end == "--"
            && matches!(tip.len(), 40 | 64) && tip.bytes().all(|c| c.is_ascii_hexdigit()))
}

fn branch(value: &str) -> bool {
    new_branch_name(value)
        && !matches!(value, "HEAD" | "@")
        && !value.contains("..")
        && !value.contains([' ', '~', '^', ':', '?', '*', '[', '\\'])
        && value
            .split('/')
            .all(|part| !part.is_empty() && !part.starts_with('.') && !part.ends_with(".lock"))
}

// Exactly one local ref at a time. Never accept -M, -r, a refspec, or an
// argument that Git might interpret as a revision or another option.
fn manage_branch(args: &[String]) -> bool {
    match args {
        [op, mode, end, old, new] => {
            op == "branch"
                && mode == "-m"
                && end == "--"
                && branch(old)
                && branch(new)
                && new != old
        }
        [op, mode, end, name] => {
            op == "branch" && matches!(mode.as_str(), "-d" | "-D") && end == "--" && branch(name)
        }
        _ => false,
    }
}

// Bind creation to an immutable target. The only allowed removal is a
// compare-and-delete of one tag object (not its peeled commit).
fn local_tag_write(args: &[String]) -> bool {
    let oid = |value: &str| {
        matches!(value.len(), 40 | 64)
            && value.bytes().all(|b| b.is_ascii_hexdigit())
            && value.bytes().any(|b| b != b'0')
    };
    match args {
        [op, mode, end, name, target] if op == "tag" => {
            mode == "--no-sign" && end == "--" && branch(name) && oid(target)
        }
        [op, mode, annotate, flag, message, end, name, target] => {
            op == "tag"
                && mode == "--no-sign"
                && annotate == "-a"
                && flag == "-m"
                && !message.is_empty()
                && message.len() <= 8192
                && !message.contains('\0')
                && end == "--"
                && branch(name)
                && oid(target)
        }
        [op, mode, delete, tag, old] => {
            op == "update-ref"
                && mode == "--no-deref"
                && delete == "-d"
                && tag.strip_prefix("refs/tags/").is_some_and(branch)
                && oid(old)
        }
        _ => false,
    }
}

// Only creation. A message is one literal argument, never a pathspec.
fn create_stash(args: &[String]) -> bool {
    let [verb, action, options @ ..] = args else {
        return false;
    };
    if verb != "stash" || action != "push" {
        return false;
    }
    let message = match options {
        [flag, rest @ ..] if matches!(flag.as_str(), "-u" | "-S") => rest,
        rest => rest,
    };
    message.is_empty()
        || matches!(message, [flag, text] if flag == "-m"
        && !text.is_empty() && text.len() <= 8192 && !text.contains('\0'))
}

// Restore one of the bounded reflog entries, never an arbitrary revision.
// The caller must supply the full object ID it saw when choosing the entry.
fn restore_stash<'a>(args: &'a [String], expected: Option<&str>) -> Option<(&'a str, &'a str)> {
    let (verb, action, selector) = match args {
        [verb, action, selector] => (verb, action, selector),
        [verb, action, flag, selector] if action == "apply" && flag == "--index" => {
            (verb, action, selector)
        }
        _ => return None,
    };
    if verb != "stash" || !matches!(action.as_str(), "apply" | "pop") {
        return None;
    }
    let id = expected?;
    let index = selector
        .strip_prefix("stash@{")?
        .strip_suffix('}')?
        .parse::<u16>()
        .ok()?;
    (index < 512
        && *selector == format!("stash@{{{index}}}")
        && matches!(id.len(), 40 | 64)
        && id
            .bytes()
            .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
        && id.bytes().any(|c| c != b'0'))
    .then_some((action, selector))
}

// The stamp binds the confirmed action and ordinal to every reflog OID.
// One extra record lets us reject a truncated list instead of clearing it.
const STASH_DROP_LIMIT: usize = 4096;

fn stash_deletion<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a str> {
    let (action, records) = expected?.split_once('\n')?;
    if records.len() > STASH_DROP_LIMIT * 65 {
        return None;
    }
    let mut count = 0;
    for oid in records.split('\n') {
        if !matches!(oid.len(), 40 | 64)
            || !oid
                .bytes()
                .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
            || oid.bytes().all(|c| c == b'0')
        {
            return None;
        }
        count += 1;
        if count > STASH_DROP_LIMIT {
            return None;
        }
    }
    match args {
        [verb, clear] if verb == "stash" && clear == "clear" && action == clear => Some(clear),
        [verb, drop, selector] if verb == "stash" && drop == "drop" && action == selector => {
            let index = selector
                .strip_prefix("stash@{")?
                .strip_suffix('}')?
                .parse::<usize>()
                .ok()?;
            (index < count && *selector == format!("stash@{{{index}}}")).then_some(selector)
        }
        _ => None,
    }
}

fn stash_drop_stamp(
    request: &Invocation,
    action: &str,
    cancelled: &AtomicBool,
) -> Result<String, Failure> {
    let check = execute(
        Invocation {
            executable: request.executable.clone(),
            root: request.root.clone(),
            args: [
                "log",
                "-g",
                "--no-show-signature",
                "--no-color",
                "--format=%H",
                "-n",
                &(STASH_DROP_LIMIT + 1).to_string(),
                "refs/stash",
                "--",
            ]
            .into_iter()
            .map(String::from)
            .collect(),
            timeout_ms: request.timeout_ms.min(5000),
        },
        cancelled,
    )?;
    if check.exit_code != 0 {
        return Err(Failure::WriteChanged);
    }
    let ids = std::str::from_utf8(&check.stdout).map_err(|_| Failure::WriteChanged)?;
    Ok(format!(
        "{action}\n{}",
        ids.lines().collect::<Vec<_>>().join("\n")
    ))
}

// Worktree creation never infers a branch from a user-controlled directory
// name. Only an existing local branch, a pinned detached commit, or a new
// branch from the verified HEAD is accepted. No force or reset options.
fn worktree_source(args: &[String], expected: Option<&str>) -> Option<String> {
    let [verb, action, rest @ ..] = args else {
        return None;
    };
    if verb != "worktree" || action != "add" {
        return None;
    }
    let tip = expected?;
    if !matches!(tip.len(), 40 | 64) || !tip.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let (path, source) = match rest {
        [end, path, name] if end == "--" && branch(name) => (path, format!("refs/heads/{name}")),
        [flag, end, path, oid] if flag == "--detach" && end == "--" && oid == tip => {
            (path, oid.clone())
        }
        [flag, name, end, path, oid]
            if flag == "-b" && branch(name) && end == "--" && oid == tip =>
        {
            (path, "HEAD".to_owned())
        }
        _ => return None,
    };
    if path.len() > 32768 || path.chars().any(char::is_control) {
        return None;
    }
    let path = std::path::Path::new(path);
    if !path.is_absolute()
        || path.file_name().is_none()
        || path.components().any(|part| {
            part == std::path::Component::ParentDir || part.as_os_str().eq_ignore_ascii_case(".git")
        })
    {
        return None;
    }
    Some(source)
}

// Git may create a branch before it discovers that checkout cannot proceed.
// Check the destination again on the worker thread, without deleting anything.
fn check_worktree_destination(args: &[String]) -> Result<(), Failure> {
    let path = std::path::Path::new(&args[args.len() - 2]);
    match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Ok(m)
            if m.is_dir()
                && path
                    .read_dir()
                    .is_ok_and(|mut entries| entries.next().is_none()) =>
        {
            Ok(())
        }
        _ => Err(Failure::WriteChanged),
    }
}

// A checkout must be a branch switch, a new tracking branch or an
// immutable detached commit. Never accept file restoration or force.
fn switch_revision(args: &[String]) -> bool {
    let [op, quiet, ignore, tail @ .., end] = args else {
        return false;
    };
    if op != "checkout" || quiet != "-q" || ignore != "--no-overwrite-ignore" || end != "--" {
        return false;
    }
    match tail {
        [mode, name] if mode == "--no-guess" => branch(name),
        [mode, oid] if mode == "--detach" => {
            matches!(oid.len(), 40 | 64) && oid.bytes().all(|c| c.is_ascii_hexdigit())
        }
        [track, create, name, target] if track == "--track" && create == "-b" => {
            branch(name)
                && target
                    .strip_prefix("refs/remotes/")
                    .and_then(|s| s.split_once('/'))
                    .is_some_and(|(remote, suffix)| branch(remote) && name == suffix)
        }
        _ => false,
    }
}

pub fn execute(request: Invocation, cancelled: &AtomicBool) -> Result<Execution, Failure> {
    execute_checked(request, None, cancelled)
}

pub fn execute_checked(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
) -> Result<Execution, Failure> {
    execute_with_editor(request, expected, cancelled, None)
}

fn operation_write(args: &[String], expected: Option<&str>) -> bool {
    expected.is_some()
        && (args == ["rebase", "--continue"]
            || matches!(args, [op, mode]
                if mode == "--abort" && matches!(op.as_str(), "merge" | "rebase" | "cherry-pick")))
}

fn merge_source<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a str> {
    let [op, edit, ignore, end, source] = args else {
        return None;
    };
    if expected.is_none()
        || op != "merge"
        || edit != "--no-edit"
        || ignore != "--no-overwrite-ignore"
        || end != "--"
    {
        return None;
    }
    ["refs/heads/", "refs/remotes/", "refs/tags/"]
        .iter()
        .any(|prefix| source.strip_prefix(prefix).is_some_and(branch))
        .then_some(source.as_str())
}

fn rebase_source<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a str> {
    let [op, stash, end, source] = args else {
        return None;
    };
    if expected.is_none() || op != "rebase" || stash != "--no-autostash" || end != "--" {
        return None;
    }
    ["refs/heads/", "refs/remotes/"]
        .iter()
        .any(|prefix| source.strip_prefix(prefix).is_some_and(branch))
        .then_some(source.as_str())
}

fn cherry_pick_source<'a>(args: &'a [String], expected: Option<&str>) -> Option<&'a str> {
    let [op, source] = args else {
        return None;
    };
    (op == "cherry-pick"
        && expected.is_some()
        && matches!(source.len(), 40 | 64)
        && source.bytes().any(|b| b != b'0')
        && source
            .bytes()
            .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')))
    .then_some(source.as_str())
}

// Merge, rebase and cherry-pick share the same precondition on both sides of the operation.
// A branch can change without moving HEAD, and a tag object can change
// without moving its peeled commit. Re-read all three identities at dispatch.
fn merge_stamp(
    request: &Invocation,
    source: &str,
    cancelled: &AtomicBool,
) -> Result<String, Failure> {
    let read = |args: &[&str]| {
        execute(
            Invocation {
                executable: request.executable.clone(),
                root: request.root.clone(),
                args: args.iter().copied().map(String::from).collect(),
                timeout_ms: request.timeout_ms.min(5000),
            },
            cancelled,
        )
    };
    let resolve = |name| {
        let result = read(&["rev-parse", "--verify", "--quiet", name])?;
        if result.exit_code != 0 {
            return Err(Failure::WriteChanged);
        }
        Ok(String::from_utf8_lossy(&result.stdout).trim().to_owned())
    };
    if request.args[0] == "cherry-pick"
        && read(&["diff", "--cached", "--quiet", "--no-ext-diff", "--"])?.exit_code != 0
    {
        return Err(Failure::WriteChanged);
    }
    let target = resolve(source)?;
    let head = resolve("HEAD")?;
    let symbolic = read(&["symbolic-ref", "--quiet", "HEAD"])?;
    let name = match symbolic.exit_code {
        0 => std::str::from_utf8(&symbolic.stdout)
            .map_err(|_| Failure::WriteChanged)?
            .trim_end(),
        1 => "HEAD",
        _ => return Err(Failure::WriteChanged),
    };
    if !crate::write_guard::can_start_merge(&request.root) {
        return Err(Failure::WriteChanged);
    }
    Ok(format!("{head}\n{name}\n{target}"))
}

pub fn execute_with_editor(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
    editor: Option<&crate::CommitEditor>,
) -> Result<Execution, Failure> {
    execute_interactive(request, expected, cancelled, editor, None)
}

pub fn execute_interactive(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
    editor: Option<&crate::CommitEditor>,
    askpass: Option<(&crate::Askpass, &std::path::Path)>,
) -> Result<Execution, Failure> {
    execute_with_policy(request, expected, cancelled, editor, askpass, false)
}

pub fn execute_with_policy(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
    editor: Option<&crate::CommitEditor>,
    askpass: Option<(&crate::Askpass, &std::path::Path)>,
    non_interactive: bool,
) -> Result<Execution, Failure> {
    execute_with_progress(
        request,
        expected,
        cancelled,
        editor,
        askpass,
        non_interactive,
        None,
    )
}

pub fn execute_with_progress(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
    editor: Option<&crate::CommitEditor>,
    askpass: Option<(&crate::Askpass, &std::path::Path)>,
    non_interactive: bool,
    progress: Option<Arc<CloneProgress>>,
) -> Result<Execution, Failure> {
    execute_inner(
        request,
        expected,
        cancelled,
        editor,
        askpass,
        Mode::Command {
            non_interactive,
            progress,
        },
    )
}

/// Nested gitlink probes must never fetch missing objects from a promisor.
pub(crate) fn execute_local(
    request: Invocation,
    cancelled: &AtomicBool,
) -> Result<Execution, Failure> {
    execute_inner(request, None, cancelled, None, None, Mode::Local)
}

enum Mode {
    Command {
        non_interactive: bool,
        progress: Option<Arc<CloneProgress>>,
    },
    Local,
    ResolveHttps,
    ResolveSsh,
    ResolveFetch,
    ResolveList,
    InspectRemote,
    SetUpstream,
}

fn execute_inner(
    request: Invocation,
    expected: Option<&str>,
    cancelled: &AtomicBool,
    editor: Option<&crate::CommitEditor>,
    askpass: Option<(&crate::Askpass, &std::path::Path)>,
    mode: Mode,
) -> Result<Execution, Failure> {
    let local_read = matches!(mode, Mode::Local);
    let resolve = matches!(mode, Mode::ResolveHttps | Mode::ResolveSsh);
    let resolve_fetch = matches!(mode, Mode::ResolveFetch | Mode::ResolveList);
    let inspect_remote = matches!(mode, Mode::InspectRemote);
    let set_upstream = matches!(mode, Mode::SetUpstream);
    let non_interactive = !matches!(
        mode,
        Mode::Command {
            non_interactive: false,
            ..
        }
    );
    let args = &request.args;
    let limit = status_limit::parse(args)?;
    let operation = crate::write_guard::scm_args(args);
    if editor.is_some() && (expected.is_some() || !crate::write_guard::editor_commit(operation)) {
        return Err(Failure::Invalid);
    }
    if editor.is_none() && matches!(operation, [op, mode, ..] if op == "commit" && mode == "--edit")
    {
        return Err(Failure::Invalid);
    }
    let name = operation
        .iter()
        .find(|arg| !matches!(arg.as_str(), "--no-optional-locks" | "--literal-pathspecs"))
        .ok_or(Failure::Invalid)?;
    // Only known reads may be interrupted on refresh. New commands must
    // explicitly declare their policy here before they can be dispatched.
    let untracked = crate::write_guard::untracked_path(args);
    let merge_add = crate::write_guard::merge_add_request(&request);
    let operation_write = operation_write(args, expected);
    let merging = merge_source(args, expected)
        .or_else(|| rebase_source(args, expected))
        .or_else(|| cherry_pick_source(args, expected));
    let discard = Discard::parse(args);
    let tag_write = local_tag_write(args);
    let restore = restore_stash(args, expected);
    let deletion = stash_deletion(args, expected);
    let worktree = worktree_source(args, expected);
    let remove = worktree_remove::target(args, expected);
    let deleting = Delete::parse(args);
    let moving = file_move::paths(args);
    let inspect_move = file_move::index_query(args);
    let inspect = args.as_slice() == worktree_remove::STATUS;
    let module_path = update::path(args, expected);
    let pull = pull::Pull::parse(args, expected);
    let push = push::Push::parse(args, expected);
    let delete_ref = delete_ref::DeleteRef::parse(args, expected);
    if delete_ref.is_some_and(|plan| plan.readback.is_some()) && !non_interactive {
        return Err(Failure::Invalid);
    }
    let preference = expected.is_none() && push::preference(args);
    let action = pull
        .map(|p| p.action)
        .or_else(|| push.as_ref().map(|p| p.action))
        .or_else(|| delete_ref.map(|p| p.action))
        .or_else(|| preference.then_some(Action::List))
        .or_else(|| remote::Action::parse(args, expected));
    let catalog = pull
        .map(|p| p.catalog)
        .or_else(|| push.as_ref().map(|p| p.catalog))
        .or_else(|| delete_ref.map(|p| p.catalog))
        .or(expected);
    let cloning = clone::CloneTarget::parse(args);
    let remote = match action {
        _ if cloning.is_some() => cloning.and_then(|plan| https::Remote::for_fetch(plan.source)),
        _ if inspect_remote || set_upstream => None,
        Some(Action::Fetch(_, url, _)) => https::Remote::for_fetch(url),
        _ => https::Remote::parse(args),
    };
    let write = match name.as_str() {
        "clone" if !local_read && expected.is_none() && cloning.is_some() => !resolve,
        "init" if !local_read && expected.is_none() && init::valid(args) => true,
        "config" | "remote" | "fetch" | "pull" | "push" if action.is_some() && !local_read => {
            !resolve_fetch && !inspect_remote && !matches!(action, Some(Action::List))
        }
        "ls-remote" if remote.is_some() && expected.is_none() && !local_read => false,
        "ls-remote" if delete_ref.is_some() && !local_read => false,
        "submodule" if module_path.is_some() => expected.is_some(),
        "rev-list" if local_read => false,
        "ls-files"
            if untracked.is_some()
                || inspect_move
                || matches!(deleting, Some(Delete::Inspect(_))) && expected.is_none()
                || matches!(discard, Some(Discard::Inspect(_))) =>
        {
            false
        }
        "rm" if matches!(deleting, Some(Delete::Remove(_)))
            && expected.is_some_and(|s| s.starts_with("delete:")) =>
        {
            true
        }
        "mv" if moving.is_some() && expected.is_some_and(|s| s.starts_with("file:")) => true,
        "checkout-index" if matches!(discard, Some(Discard::Restore(_))) && expected.is_some() => {
            true
        }
        "rev-parse" | "status" | "log" | "cat-file" | "diff" => false,
        "hash-object" if merge_add.is_some() && expected.is_none() => false,
        "blame" if checked_blame(args) => false,
        "merge-base"
            if args.len() == 3
                && args[0] == "merge-base"
                && args[1..].iter().all(|oid| {
                    matches!(oid.len(), 40 | 64) && oid.bytes().all(|b| b.is_ascii_hexdigit())
                }) =>
        {
            false
        }
        "for-each-ref" if args.as_slice() == GRAPH_REFS => false,
        "for-each-ref"
            if matches!(args.as_slice(), [_, limit, format, contains, prefix]
                if limit == "--count=1025" && format == "--format=%(refname)"
                && prefix == "refs/remotes/"
                && contains.strip_prefix("--contains=").is_some_and(|oid|
                    matches!(oid.len(), 40 | 64) && oid.bytes().all(|b| b.is_ascii_hexdigit()))) =>
        {
            false
        }
        "remote" if args.as_slice() == ["remote"] => false,
        "check-ref-format"
            if matches!(args.as_slice(), [op, mode, branch]
            if op == "check-ref-format" && mode == "--branch" && new_branch_name(branch)) =>
        {
            false
        }
        "worktree" if args.as_slice() == ["worktree", "list", "--porcelain", "-z"] => false,
        "worktree" if worktree.is_some() || remove.is_some() => true,
        "check-ref-format"
            if matches!(args.as_slice(), [op, tag] if op == "check-ref-format" &&
                tag.strip_prefix("refs/tags/").is_some_and(branch)) =>
        {
            false
        }
        "tag" | "update-ref" if tag_write => true,
        "branch" if manage_branch(args) => true,
        "stash" if create_stash(args) || restore.is_some() || deletion.is_some() => true,
        "checkout" if create_branch(args) || switch_revision(args) => true,
        "merge" | "rebase" | "cherry-pick" if merging.is_some() => true,
        "merge" | "rebase" | "cherry-pick" if operation_write => true,
        "update-ref" if crate::write_guard::undo_ref(&request) => true,
        "symbolic-ref" if args.as_slice() == ["symbolic-ref", "--quiet", "HEAD"] => false,
        "symbolic-ref" if args.as_slice() == ["symbolic-ref", "--quiet", "--short", "HEAD"] => {
            false
        }
        "ls-files"
            if args.as_slice() == crate::write_guard::STAGED
                || args.as_slice() == IGNORED_PATHS
                || merge_stages(args)
                || worktree_paths(args) =>
        {
            false
        }
        "config" if args.as_slice() == ["config", "--get", "commit.template"] => false,
        "config"
            if matches!(args.as_slice(), [cmd, get, key]
            if cmd == "config" && get == "--get" &&
                key.strip_prefix("branch.").and_then(|name| name.strip_suffix(".vscode-merge-base"))
                    .is_some_and(|name| !name.is_empty() && name.len() <= 4096 &&
                        !name.chars().any(char::is_control))) =>
        {
            false
        }
        "config" if exact_directory_grant(&request) => true,
        "apply" if checked_patch(args) => true,
        "add" | "reset" | "commit" => true,
        _ => return Err(Failure::Invalid),
    };
    if !request.executable.is_absolute()
        || !request.root.is_absolute()
        || (cfg!(windows)
            && !request
                .executable
                .extension()
                .is_some_and(|s| s.eq_ignore_ascii_case("exe")))
    {
        return Err(Failure::Invalid);
    }
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    let timeout = Duration::from_millis(
        request
            .timeout_ms
            .clamp(1, if write { 120_000 } else { 30_000 }),
    );
    let mut deadline = Instant::now() + timeout;
    let preflight = |mode| {
        execute_inner(
            Invocation {
                executable: request.executable.clone(),
                root: request.root.clone(),
                args: args.clone(),
                timeout_ms: request.timeout_ms.min(5000),
            },
            expected,
            cancelled,
            None,
            None,
            mode,
        )
    };
    if cloning.is_some() && !resolve {
        let checked = preflight(if remote.as_ref().is_some_and(|r| r.ssh) {
            Mode::ResolveSsh
        } else {
            Mode::ResolveHttps
        })?;
        if checked.diagnostic.is_some() {
            return Ok(checked);
        }
    } else if let Some(action) = action {
        if !resolve_fetch && !inspect_remote {
            action.check(&request, catalog, cancelled, delete_ref)?;
            if matches!(action, Action::Fetch(..) | Action::Remove(_)) {
                let refusal = preflight(Mode::InspectRemote)?;
                if refusal.diagnostic.is_some() {
                    return Ok(refusal);
                }
            }
            if matches!(action, Action::Fetch(..)) {
                preflight(Mode::ResolveFetch)?;
                if delete_ref.is_some_and(|p| p.target.is_none()) {
                    preflight(Mode::ResolveList)?;
                }
            }
            if Instant::now() >= deadline {
                return Err(Failure::Timeout);
            }
        }
    } else if let Some(target) = remote.as_ref().filter(|_| !resolve) {
        execute_inner(
            Invocation {
                executable: request.executable.clone(),
                root: request.root.clone(),
                args: args.clone(),
                timeout_ms: request.timeout_ms,
            },
            None,
            cancelled,
            None,
            None,
            if target.ssh {
                Mode::ResolveSsh
            } else {
                Mode::ResolveHttps
            },
        )?;
        if Instant::now() >= deadline {
            return Err(Failure::Timeout);
        }
    }
    let update = if let Some(path) = module_path {
        let (probe, plan) = update::inspect(&request, path, cancelled)?;
        if !write {
            return Ok(probe);
        }
        if expected != probe.retry_stamp.as_deref() {
            return Err(Failure::WriteChanged);
        }
        Some(plan.ok_or(Failure::WriteChanged)?)
    } else {
        None
    };
    let link = gitlink::prepare(&request, cancelled)?;
    let mut command = Command::new(&request.executable);
    let gitlink_diff = name == "diff"
        && args
            .iter()
            .take_while(|arg| *arg != "--")
            .any(|arg| arg == "--submodule=short");
    if local_read || update.is_some() || gitlink_diff {
        update::local_only(&mut command);
    }
    if tag_write
        || link.is_some()
        || merge_add.is_some()
        || operation_write
        || merging.is_some()
        || worktree.is_some()
        || remove.is_some()
        || deleting.is_some()
        || moving.is_some()
        || inspect_move
        || inspect
        || matches!(name.as_str(), "checkout" | "branch" | "stash")
    {
        // If the selected repository disappears, discovery must not walk
        // up to a parent repository and switch its HEAD instead. A linked
        // worktree has a regular gitfile at the same location.
        let marker = request.root.join(".git");
        if !marker
            .symlink_metadata()
            .is_ok_and(|m| m.is_dir() || m.is_file())
            || [
                "GIT_DIR",
                "GIT_COMMON_DIR",
                "GIT_WORK_TREE",
                "GIT_INDEX_FILE",
                "GIT_NAMESPACE",
            ]
            .iter()
            .any(|key| std::env::var_os(key).is_some())
        {
            return Err(Failure::WriteChanged);
        }
        command.args(["--git-dir=.git", "--work-tree=."]);
    }
    if inspect
        || remove.is_some()
        || moving.is_some()
        || inspect_move
        || deleting.is_some()
        || link.is_some()
    {
        command
            .env_remove("GIT_CONFIG_COUNT")
            .env_remove("GIT_CONFIG_PARAMETERS");
    }
    let deleting_stamp = deleting
        .as_ref()
        .map(|action| {
            action
                .receipt(&request, cancelled)
                .ok_or(Failure::WriteChanged)
        })
        .transpose()?;
    let staging = if cloning.is_some() {
        // The only destination Git sees is a fresh private checkout.
        None
    } else if set_upstream {
        push.as_ref()
            .ok_or(Failure::Invalid)?
            .set_upstream(&mut command)?;
        None
    } else if inspect_remote {
        command.args(if delete_ref.is_some() {
            delete_ref::OPTIONS
        } else if push.is_some() {
            push::OPTIONS
        } else {
            remote::OPTIONS
        });
        None
    } else if let Some(Action::Fetch(n, url, fetch)) = action {
        if resolve_fetch {
            if matches!(mode, Mode::ResolveList) {
                command.args(["ls-remote", "--get-url", "--", url]);
            } else if push.is_some() || delete_ref.is_some() {
                command.args(["remote", "get-url", "--push", "--all", "--", n]);
            } else {
                command.args(["ls-remote", "--get-url", "--", n]);
            }
        } else if let Some(plan) = delete_ref {
            plan.configure(&mut command);
        } else if let Some(push) = &push {
            push.configure(&mut command);
        } else if let Some(pull) = pull {
            pull.configure(&mut command);
        } else {
            fetch.configure_fetch(&mut command, n);
        }
        None
    } else if resolve {
        let target = remote.as_ref().ok_or(Failure::Invalid)?;
        command.args(["ls-remote", "--get-url", "--", target.url]);
        None
    } else if let Some(plan) = &update {
        plan.checkout(&mut command);
        None
    } else if let Some(entry) = &link {
        // Never pass a directory to add or reset. No --add: this entry must
        // already exist. The command is internal, not part of the FFI surface.
        command.args(["update-index", "--cacheinfo", &entry.cacheinfo]);
        None
    } else if let Some(action @ Delete::Remove(_)) = &deleting {
        let confirmed = expected.ok_or(Failure::Invalid)?;
        if deleting_stamp.as_deref() != Some(confirmed) {
            return Err(Failure::WriteChanged);
        }
        let temp = action.stage(&request, confirmed, cancelled)?;
        let mut worktree = std::ffi::OsString::from("--work-tree=");
        worktree.push(temp.path());
        command.arg(worktree).arg("--literal-pathspecs").args(args);
        Some(temp)
    } else if let Some(Discard::Restore(path)) = &discard {
        let temp = tempfile::tempdir_in(&request.root).map_err(|_| Failure::Unavailable)?;
        let prefix = temp
            .path()
            .file_name()
            .and_then(|s| s.to_str())
            .ok_or(Failure::Invalid)?;
        command.args([
            "--literal-pathspecs",
            "checkout-index",
            &format!("--prefix={prefix}/"),
            "--",
            path,
        ]);
        Some(temp)
    } else if let (Some(("apply", _)), Some(oid)) = (restore, expected) {
        // Apply can pin the object. Pop must use Git's own conditional
        // removal semantics and therefore needs a reflog selector.
        command.args(["stash", "apply"]);
        if args[2] == "--index" {
            // Restore the source index after a failed worktree migration.
            command.arg("--index");
        }
        command.arg(oid);
        None
    } else if deletion == Some("clear") {
        // Compare-and-delete also protects a new tip arriving after preflight.
        let tip = expected
            .and_then(|s| s.lines().nth(1))
            .ok_or(Failure::Invalid)?;
        command.args(["update-ref", "--no-deref", "-d", "refs/stash", tip]);
        None
    } else {
        if limit.is_some() {
            command.args(&args[..args.len() - 1]);
        } else {
            command.args(args);
        }
        None
    };
    command
        .current_dir(update.as_ref().map_or(&request.root, |plan| &plan.child))
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let clone_dir = if let Some(plan) = cloning {
        match plan.prepare(&request.root, &mut command, resolve)? {
            init::Init::Ready(dir) => Some(clone::CloneStage::from(dir)),
            init::Init::Rejected(result) => return Ok(result),
        }
    } else {
        None
    };
    let initializing = if name == "init" {
        match init::prepare(&request.root, &mut command)? {
            init::Init::Ready(dir) => Some(dir),
            init::Init::Rejected(result) => return Ok(result),
        }
    } else {
        None
    };
    if args.as_slice() == ["rev-parse", "--show-toplevel"] {
        // Keep the ownership diagnostic stable on localized installations.
        command.env("LC_ALL", "C").env("LANGUAGE", "C");
    }
    if !write {
        command.env("GIT_OPTIONAL_LOCKS", "0");
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x08000000);
    }
    let write_scm = matches!(name.as_str(), "add" | "reset" | "commit" | "apply");
    if args.as_slice() == ["rebase", "--continue"] {
        // Continue the recorded commit. Do not launch an interactive editor.
        command.env("GIT_EDITOR", "true");
    }
    if write_scm
        || operation_write
        || merging.is_some()
        || matches!(name.as_str(), "update-ref" | "branch")
    {
        command.env("LC_ALL", "C").env("LANGUAGE", "C");
        if name != "commit" && args.iter().any(|a| a == "--") {
            command.env("GIT_LITERAL_PATHSPECS", "1");
        }
    }
    if let Some(pull) = pull.filter(|_| write) {
        pull.check(&request, cancelled)?;
    }
    if let Some(plan) = delete_ref.filter(|_| write) {
        plan.check(&request, cancelled)?;
    }
    if let Some(push) = push.as_ref().filter(|_| write) {
        let step = if set_upstream {
            push::Step::SetUpstream
        } else {
            push::Step::Send
        };
        if let Some(rejected) = push.check(&request, cancelled, step)? {
            return Ok(rejected);
        }
    }
    let stamp = if let Some(action) = action {
        Some(action.receipt(&request, cancelled)?)
    } else if let Some(plan) = &update {
        Some(plan.receipt.clone())
    } else if let Some(entry) = &link {
        Some(entry.stamp.clone())
    } else if deleting.is_some() {
        deleting_stamp
    } else if let Some((from, to)) = moving {
        file_move::check(&request, from, to, cancelled)?
    } else if let Some(source) = merging {
        Some(merge_stamp(&request, source, cancelled)?)
    } else if operation_write {
        crate::write_guard::operation_head(&request.root, name)
    } else if let Some(target) = remove {
        Some(worktree_remove::recheck(&request, target, cancelled)?)
    } else if let Some(action) = deletion {
        Some(stash_drop_stamp(&request, action, cancelled)?)
    } else if let Some(reference) =
        worktree.or_else(|| restore.map(|(_, selector)| format!("refs/{selector}")))
    {
        let check = execute(
            Invocation {
                executable: request.executable.clone(),
                root: request.root.clone(),
                args: vec![
                    "rev-parse".into(),
                    "--verify".into(),
                    "--quiet".into(),
                    reference,
                ],
                timeout_ms: request.timeout_ms.min(5000),
            },
            cancelled,
        )?;
        if check.exit_code != 0 {
            return Err(Failure::WriteChanged);
        }
        Some(String::from_utf8_lossy(&check.stdout).trim().to_owned())
    } else if let Some(action) = &discard {
        Some(
            action
                .receipt(&request, cancelled)
                .ok_or(Failure::WriteChanged)?,
        )
    } else if let Some(add) = &merge_add {
        Some(crate::write_guard::stamp(add, cancelled).ok_or(Failure::WriteChanged)?)
    } else if untracked.is_some() {
        Some(crate::write_guard::stamp(&request, cancelled).ok_or(Failure::WriteChanged)?)
    } else if write_scm {
        crate::write_guard::stamp(&request, cancelled)
    } else {
        None
    };
    if cancelled.load(Ordering::Acquire) {
        return Err(Failure::Cancelled);
    }
    if catalog.is_some() && catalog != stamp.as_deref() {
        return Err(Failure::WriteChanged);
    }
    if name == "commit" && crate::write_guard::rebase_in_progress(&request.root) {
        return Err(Failure::WriteChanged);
    }
    if name == "worktree" && write && remove.is_none() {
        check_worktree_destination(args)?;
    }
    if let Some(plan) = &update {
        plan.recheck(&request, cancelled)?;
    } else if let Some(entry) = &link {
        if !entry.current(&request, cancelled)? {
            return Err(Failure::WriteChanged);
        }
    } else if matches!(name.as_str(), "add" | "reset") {
        // Both halves of a rename must still denote individual files.
        for path in args.iter().skip_while(|arg| *arg != "--").skip(1) {
            if !crate::write_guard::single_file(&request.root, path) {
                return Err(Failure::WriteChanged);
            }
        }
    }
    let mut interaction = editor
        .map(|session| crate::commit_editor::EditorProcess::prepare(&mut command, session))
        .transpose()?;
    if let Some(action) = action {
        action.prepare(
            &mut command,
            resolve_fetch || inspect_remote || set_upstream,
        );
    }
    if let Some(remote) = &remote {
        remote.prepare(&mut command, non_interactive);
        if resolve || resolve_fetch {
            command.env("GIT_ALLOW_PROTOCOL", "");
        }
    }
    let mut credentials = askpass
        .filter(|_| initializing.is_none())
        .filter(|_| (action.is_none() && cloning.is_none()) || remote.is_some())
        .filter(|_| !(non_interactive && remote.is_some()))
        .map(|(session, helper)| crate::askpass::Endpoint::open(&mut command, session, helper))
        .transpose()?;
    if let (Some(endpoint), Some(remote)) = (&mut credentials, &remote) {
        if remote.ssh {
            endpoint.require_ssh(&remote.host);
        } else {
            endpoint.require_https(&remote.host);
        }
    }
    let label = format!("git {name}");
    let workspace = request.root.to_string_lossy().into_owned();
    let supervisor = ProcessSupervisor::global();
    let mut child = if write {
        supervisor.spawn_git_write(&mut command, &label, workspace)
    } else {
        supervisor.spawn(
            &mut command,
            ProcessMetadata::new(label, ProcessKind::Git, Some(workspace)),
        )
    }
    .map_err(|_| Failure::Unavailable)?;
    if let Some(session) = interaction.as_mut() {
        session.stdin = Some(child.take_stdin().ok_or(Failure::Unavailable)?);
    }
    let failure = |cause| if write { Failure::WriteUnknown } else { cause };
    let io_failed = |_| failure(Failure::Unavailable);
    let overflow = Arc::new(AtomicBool::new(false));
    let output = child
        .take_stdout()
        .ok_or_else(|| failure(Failure::Unavailable))?;
    let error = child
        .take_stderr()
        .ok_or_else(|| failure(Failure::Unavailable))?;
    let flag = overflow.clone();
    let limited = limit
        .filter(|&n| n > 0)
        .map(|n| (n, Arc::new(AtomicBool::new(false))));
    let stream_limit = limited.clone();
    let hit_limit = || {
        limited
            .as_ref()
            .is_some_and(|(_, hit)| hit.load(Ordering::Acquire))
    };
    let stdout = thread::Builder::new()
        .spawn(move || match stream_limit {
            Some((limit, cutoff)) => status_limit::read_status(output, limit, &flag, &cutoff),
            None => drain(output, status_limit::MAX_BYTES, &flag),
        })
        .map_err(io_failed)?;
    let flag = overflow.clone();
    let progress = match &mode {
        Mode::Command { progress, .. } if cloning.is_some() => progress.as_ref(),
        _ => None,
    };
    let report = progress.cloned();
    let stderr = thread::Builder::new()
        .spawn(move || match report {
            Some(p) => p.drain_clone(error, &flag),
            None => drain(error, 256 * 1024, &flag),
        })
        .map_err(io_failed)?;
    let mut status = None;
    let fetching = write
        && pull.is_none()
        && push.is_none()
        && delete_ref.is_none()
        && matches!(action, Some(Action::Fetch(..)));
    loop {
        // A fetch can have updated some references before this signal.
        // Never retry it here. Its owner refreshes the repository on exit.
        // Init is private until its final exclusive directory move.
        if (fetching || initializing.is_some() || cloning.is_some())
            && status.is_none()
            && cancelled.load(Ordering::Acquire)
        {
            child.kill_tree_and_wait().map_err(io_failed)?;
            return Err(Failure::Cancelled);
        }
        if let Some(session) = interaction.as_mut() {
            session.update(cancelled.load(Ordering::Acquire), &mut deadline, timeout)?;
        }
        if let Some(endpoint) = credentials.as_mut() {
            endpoint
                .poll(child.id(), cancelled.load(Ordering::Acquire), deadline)
                .map_err(failure)?;
            if endpoint.declined() && !write {
                return Err(Failure::Cancelled);
            }
        }
        if !write && cancelled.load(Ordering::Acquire) {
            return Err(Failure::Cancelled);
        }
        if Instant::now() >= deadline {
            if status.is_none() {
                child.kill_tree_and_wait().map_err(io_failed)?;
            }
            return Err(failure(Failure::Timeout));
        }
        if !write && overflow.load(Ordering::Acquire) {
            return Err(Failure::OutputLimit);
        }
        if status.is_none() {
            status = if hit_limit() {
                Some(child.kill_tree_and_wait().map_err(io_failed)?)
            } else {
                child.try_wait().map_err(io_failed)?
            };
        }
        if let Some(exit) = status {
            if stdout.is_finished() && stderr.is_finished() {
                let collect = |handle: thread::JoinHandle<io::Result<Vec<u8>>>| {
                    handle
                        .join()
                        .map_err(|_| failure(Failure::Unavailable))?
                        .map_err(io_failed)
                };
                if overflow.load(Ordering::Acquire) {
                    return Err(failure(Failure::OutputLimit));
                }
                let mut result = Execution {
                    diagnostic: None,
                    retry_stamp: None,
                    command: name.clone(),
                    pid: child.id(),
                    // The extra complete record is the host's truncation
                    // signal. The supervised stop or broken pipe is expected.
                    exit_code: if hit_limit() {
                        0
                    } else {
                        exit.code().ok_or_else(|| failure(Failure::Unavailable))?
                    },
                    stdout: collect(stdout)?,
                    stderr: collect(stderr)?,
                };
                // A terminated process can report a numeric exception code
                // on Windows instead of Unix's missing exit code.
                if write && !(0..=255).contains(&result.exit_code) {
                    return Err(Failure::WriteUnknown);
                }
                if let (Some(plan), Some(dir)) = (cloning, clone_dir) {
                    if resolve {
                        return plan.verify_url(result);
                    }
                    if result.exit_code != 0 && credentials.as_ref().is_some_and(|e| e.declined()) {
                        return Err(Failure::Cancelled);
                    }
                    result.stdout.clear();
                    if let Some(remote) = &remote {
                        let rejected = credentials.as_mut().and_then(|e| e.rejected());
                        result = remote.complete(result, non_interactive, rejected)?;
                    }
                    clone_progress::clone_modules(
                        plan,
                        &request,
                        &dir.0,
                        deadline,
                        cancelled,
                        progress.map(Arc::as_ref),
                        &mut result,
                    );
                    return plan.publish(&request.root, dir, result, cancelled);
                }
                if let Some(dir) = initializing {
                    return init::publish(&request, dir, result, cancelled);
                }
                if inspect_remote {
                    if let Some(plan) = delete_ref {
                        plan.inspect_options(&result)?;
                    }
                    if let Some(push) = &push {
                        push.inspect_options(&mut result)?;
                    }
                    let mut checked = action.ok_or(Failure::Invalid)?.inspect_options(result)?;
                    if checked.diagnostic.is_some() {
                        checked.exit_code = 128;
                    }
                    return Ok(checked);
                }
                if preference {
                    return push::preference_output(result);
                }
                if set_upstream {
                    result.stdout.clear();
                    result.stderr.clear();
                    if result.exit_code == 0 {
                        push.as_ref().ok_or(Failure::Invalid)?.check(
                            &request,
                            cancelled,
                            push::Step::Verify,
                        )?;
                    }
                    return Ok(result);
                }
                if resolve_fetch {
                    let Some(Action::Fetch(_, url, _)) = action else {
                        return Err(Failure::Invalid);
                    };
                    let line = result
                        .stdout
                        .strip_suffix(b"\n")
                        .ok_or(Failure::WriteChanged)?;
                    if result.exit_code != 0
                        || line.strip_suffix(b"\r").unwrap_or(line) != url.as_bytes()
                    {
                        return Err(Failure::WriteChanged);
                    }
                    result.stdout.clear();
                    result.stderr.clear();
                    return Ok(result);
                }
                if pull.is_some() || push.is_some() || delete_ref.is_some() {
                    if result.exit_code != 0 && credentials.as_ref().is_some_and(|e| e.declined()) {
                        return Err(Failure::Cancelled);
                    }
                    let transport = remote.as_ref().map(|remote| {
                        (
                            remote,
                            non_interactive,
                            credentials.as_mut().and_then(|e| e.rejected()),
                        )
                    });
                    if let Some(plan) = delete_ref {
                        if plan.readback.is_some()
                            && plan.action.receipt(&request, cancelled)? != plan.catalog
                        {
                            return Err(Failure::WriteChanged);
                        }
                        if plan.target.is_none()
                            && result.exit_code == 0
                            && credentials
                                .as_ref()
                                .is_some_and(|e| e.redact(&mut result.stdout))
                        {
                            return Err(Failure::Unavailable);
                        }
                        return plan.project(result, transport);
                    }
                    if let Some(push) = push {
                        let mut out = push.project(result, transport)?;
                        if push.publish && out.exit_code == 0 {
                            // Re-run the catalog, branch and target checks after
                            // transport. A partial publication must not be retried.
                            let setup = preflight(Mode::SetUpstream);
                            if !setup.is_ok_and(|s| s.exit_code == 0) {
                                out.exit_code = 128;
                                out.diagnostic = Some(crate::Diagnostic::PublicationIncomplete);
                            }
                        }
                        return Ok(out);
                    }
                    return pull
                        .ok_or(Failure::Invalid)?
                        .project(&request, result, cancelled, transport);
                }
                if let Some(action) = action {
                    if remote.is_none() {
                        return action.complete(result, &request, stamp.as_deref(), cancelled);
                    }
                    if result.exit_code != 0 && credentials.as_ref().is_some_and(|e| e.declined()) {
                        return Err(Failure::Cancelled);
                    }
                    result.stdout.clear();
                    if result.exit_code == 0 {
                        result.stderr.clear();
                    }
                }
                if let Some(remote) = &remote {
                    if resolve {
                        return remote.verify_url(result);
                    }
                    let rejected = credentials.as_mut().and_then(|e| e.rejected());
                    if result.exit_code == 0
                        && credentials
                            .as_ref()
                            .is_some_and(|e| e.redact(&mut result.stdout))
                    {
                        return Err(Failure::Unavailable);
                    }
                    let fetch_error = if fetching && result.exit_code != 0 {
                        remote::fetch_diagnostic(&result.stderr)
                    } else {
                        None
                    };
                    let mut result = remote.complete(result, non_interactive, rejected)?;
                    if result.diagnostic == Some(crate::Diagnostic::Other) && fetch_error.is_some()
                    {
                        result.diagnostic = fetch_error;
                    }
                    return Ok(result);
                }
                if let Some(endpoint) = &credentials {
                    if endpoint.declined() && result.exit_code != 0 {
                        return Err(Failure::Cancelled);
                    }
                    let hidden = endpoint.redact(&mut result.stdout);
                    endpoint.redact(&mut result.stderr);
                    if hidden && name == "status" && result.exit_code == 0 {
                        // Withheld output cannot establish a clean worktree.
                        return Err(Failure::Unavailable);
                    }
                }
                if limited.is_some() && result.exit_code == 0 && result.stdout.is_empty() {
                    // Even a clean --branch status has a header.
                    return Err(Failure::Unavailable);
                }
                if result.exit_code != 0 && interaction.as_ref().is_some_and(|s| s.discarded) {
                    return Err(Failure::Cancelled);
                }
                if let Some(plan) = &update {
                    if result.exit_code == 0 {
                        plan.verify(&request).map_err(|_| Failure::WriteUnknown)?;
                    }
                    result.stdout.clear();
                    return Ok(result);
                }
                if let Some(action) = &deleting {
                    if result.exit_code == 0 {
                        if write {
                            action.finish(&request.root, expected.ok_or(Failure::Invalid)?)?;
                        } else if action.regular(&result.stdout)
                            && stamp == action.receipt(&request, cancelled)
                        {
                            result.retry_stamp = stamp;
                        } else {
                            return Err(Failure::WriteChanged);
                        }
                    }
                    return Ok(result);
                }
                if inspect && result.exit_code == 0 && result.stderr.is_empty() {
                    result.retry_stamp =
                        worktree_remove::receipt(&request, &result.stdout, cancelled);
                }
                if let Some(add) = &merge_add {
                    if result.exit_code == 0 {
                        if stamp != crate::write_guard::stamp(add, cancelled) {
                            return Err(Failure::WriteChanged);
                        }
                        result.retry_stamp = stamp;
                    }
                    return Ok(result);
                }
                if let Some(path) = untracked {
                    if result.exit_code != 0
                        || result.stdout.strip_suffix(&[0]) != Some(path.as_bytes())
                        || stamp != crate::write_guard::stamp(&request, cancelled)
                    {
                        return Err(Failure::WriteChanged);
                    }
                    result.retry_stamp = stamp;
                    return Ok(result);
                }
                if let Some(action) = &discard {
                    if result.exit_code == 0 {
                        if let Some(temp) = staging.as_ref() {
                            action.publish(
                                &request,
                                temp,
                                expected.ok_or(Failure::Invalid)?,
                                cancelled,
                            )?;
                        } else if action.regular_entry(&result.stdout)
                            && stamp == action.receipt(&request, cancelled)
                        {
                            result.retry_stamp = stamp;
                        } else {
                            return Err(Failure::WriteChanged);
                        }
                    }
                    return Ok(result);
                }
                if expected.is_none()
                    && stamp.is_some()
                    && result.exit_code != 0
                    && matches!(
                        crate::diagnose(&result.stderr, result.exit_code),
                        Some(
                            crate::Diagnostic::IndexLocked
                                | crate::Diagnostic::RefLocked
                                | crate::Diagnostic::Permission
                                | crate::Diagnostic::DiskFull
                                | crate::Diagnostic::WriteFailed
                        )
                    )
                    && match &link {
                        Some(entry) => entry.current(&request, cancelled).unwrap_or(false),
                        None => stamp == crate::write_guard::stamp(&request, cancelled),
                    }
                {
                    result.retry_stamp = stamp;
                }
                return Ok(result);
            }
        }
        thread::sleep(Duration::from_millis(10));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tags_require_one_literal_name_and_an_immutable_object() {
        let id = "a".repeat(40);
        let check = |args: &[&str]| {
            local_tag_write(&args.iter().copied().map(String::from).collect::<Vec<_>>())
        };
        assert!(check(&["tag", "--no-sign", "--", "release/中文", &id]));
        assert!(check(&[
            "tag",
            "--no-sign",
            "-a",
            "-m",
            "发布 👩‍💻\r\n",
            "--",
            "release/v2",
            &"a".repeat(64)
        ]));
        assert!(check(&[
            "update-ref",
            "--no-deref",
            "-d",
            "refs/tags/v2",
            &id
        ]));
        for name in ["", "-f", "@{-1}", "x/../y", "x/.lock", "a:b", "bad\nname"] {
            assert!(!check(&["tag", "--no-sign", "--", name, &id]));
            assert!(!check(&[
                "update-ref",
                "--no-deref",
                "-d",
                &format!("refs/tags/{name}"),
                &id
            ]));
        }
        for bad in ["HEAD", "abcdef", &"0".repeat(40), &"g".repeat(40)] {
            assert!(!check(&["tag", "--no-sign", "--", "v1", bad]));
            assert!(!check(&[
                "update-ref",
                "--no-deref",
                "-d",
                "refs/tags/v2",
                bad
            ]));
        }
        for target in ["refs/heads/main", "refs/remotes/origin/v2", "HEAD"] {
            assert!(!check(&["update-ref", "--no-deref", "-d", target, &id]));
        }
        assert!(!check(&["tag", "-f", "--", "existing", &id]));
        assert!(!check(&["tag", "-d", "v2"]));
        assert!(!check(&[
            "tag",
            "--no-sign",
            "-a",
            "-F",
            "file",
            "--",
            "v1",
            &id
        ]));
        assert!(!check(&[
            "tag",
            "--no-sign",
            "-a",
            "-m",
            &"x".repeat(8193),
            "--",
            "v1",
            &id
        ]));
        assert!(!check(&["update-ref", "-d", "refs/tags/v2", &id]));
    }

    #[test]
    fn stash_creation_only_accepts_one_mode_and_an_optional_literal_message() {
        let tmp = tempfile::tempdir().unwrap();
        let check = |args: &[&str]| {
            execute(
                Invocation {
                    executable: tmp.path().join("unused.exe"),
                    root: tmp.path().into(),
                    args: args.iter().copied().map(String::from).collect(),
                    timeout_ms: 1000,
                },
                &AtomicBool::new(false),
            )
            .err()
        };
        for args in [
            &["stash", "push"][..],
            &["stash", "push", "-S", "-m", "中文 😀"],
            &["stash", "push", "-u"],
            &["stash", "push", "-m", "--all"],
        ] {
            assert_eq!(check(args), Some(Failure::WriteChanged));
        }
        for args in [
            &["stash", "clear"][..],
            &["stash", "pop"],
            &["stash", "push", "-a"],
            &["stash", "push", "-u", "-S"],
            &["stash", "push", "-m", ""],
            &["stash", "push", "-m", "a\0b"],
            &["stash", "push", "-m", &"x".repeat(8193)],
            &["stash", "push", "-m", "a", "--", "file"],
        ] {
            assert_eq!(check(args), Some(Failure::Invalid));
        }
    }

    #[test]
    fn stash_restore_requires_bounded_canonical_selector_and_complete_identity() {
        let id = "a".repeat(40);
        let check = |args: &[&str], stamp: Option<&str>| {
            let args = args.iter().copied().map(String::from).collect::<Vec<_>>();
            restore_stash(&args, stamp).is_some()
        };
        for verb in ["apply", "pop"] {
            let args = ["stash", verb, "stash@{0}"];
            assert!(check(&args, Some(&id)));
            assert!(check(
                &["stash", verb, "stash@{511}"],
                Some(&"1".repeat(64))
            ));
            for invalid in [
                None,
                Some("HEAD"),
                Some(&"0".repeat(40)),
                Some(&"z".repeat(64)),
            ] {
                assert!(!check(&args, invalid));
            }
            for selector in [
                "HEAD",
                &id,
                "--index",
                "stash@{+0}",
                "stash@{01}",
                "stash@{512}",
                "stash@{1}^",
            ] {
                assert!(!check(&["stash", verb, selector], Some(&id)));
            }
            let recovery = ["stash", verb, "--index", "stash@{0}"];
            assert_eq!(check(&recovery, Some(&id)), verb == "apply");
            assert!(!check(&recovery, None));
            assert!(!check(&["stash", verb, "--index", "HEAD"], Some(&id)));
            assert!(!check(&["stash", verb, "--quiet", "stash@{0}"], Some(&id)));
        }
        assert!(!check(&["stash", "drop", "stash@{0}"], Some(&id)));
    }

    #[test]
    fn cherry_pick_requires_one_full_object() {
        let mut args = ["cherry-pick".to_string(), "a".repeat(40)];
        for valid in ["a".repeat(40), "123abcdf".repeat(8)] {
            args[1].clone_from(&valid);
            assert_eq!(
                cherry_pick_source(&args, Some("stamp")),
                Some(valid.as_str())
            );
            assert!(cherry_pick_source(&args, None).is_none());
        }
        let mut extra = args.to_vec();
        extra.push("b".repeat(40));
        assert!(cherry_pick_source(&extra, Some("stamp")).is_none());
        for invalid in [
            "HEAD",
            "--abort",
            "--continue",
            "--no-commit",
            "-m",
            "a1234",
            "a..b",
            &"0".repeat(40),
            &"A".repeat(40),
            &"a".repeat(41),
            &"g".repeat(64),
        ] {
            args[1] = invalid.into();
            assert!(cherry_pick_source(&args, Some("stamp")).is_none());
        }
    }

    #[test]
    fn rebase_only_accepts_one_local_or_remote_branch() {
        let mut args = ["rebase", "--no-autostash", "--", ""].map(String::from);
        for valid in ["refs/heads/变基", "refs/remotes/team/stable"] {
            args[3] = valid.into();
            assert_eq!(rebase_source(&args, Some("stamp")), Some(valid));
            assert!(rebase_source(&args, None).is_none());
        }
        for invalid in [
            "refs/tags/v1",
            "refs/heads/..",
            "refs/heads/x~",
            "refs/stash",
            "topic",
            "--continue",
        ] {
            args[3] = invalid.into();
            assert!(rebase_source(&args, Some("stamp")).is_none());
        }
        args[3] = "refs/heads/main".into();
        for flag in [
            "--autostash",
            "--onto",
            "--interactive",
            "--rebase-merges",
            "--exec",
        ] {
            let mut bad = args.clone();
            bad[1] = flag.into();
            assert!(rebase_source(&bad, Some("stamp")).is_none());
        }
        let mut extra = args.to_vec();
        extra.push("other".into());
        assert!(rebase_source(&extra, Some("stamp")).is_none());
    }

    #[test]
    fn merge_only_accepts_a_single_catalog_reference() {
        let mut args = ["merge", "--no-edit", "--no-overwrite-ignore", "--", ""].map(String::from);
        for valid in ["refs/heads/a/中", "refs/remotes/origin/a", "refs/tags/v1"] {
            args[4] = valid.into();
            assert_eq!(merge_source(&args, Some("stamp")), Some(valid));
            assert!(merge_source(&args, None).is_none());
        }
        for invalid in [
            "HEAD",
            "main",
            "refs/stash",
            "refs/heads/../b",
            "refs/tags/a^",
            "--abort",
        ] {
            args[4] = invalid.into();
            assert!(merge_source(&args, Some("stamp")).is_none());
        }
        args[4] = "refs/heads/topic".into();
        for (index, option) in [(1, "--squash"), (2, "--overwrite-ignore"), (3, "--no-ff")] {
            let mut bad = args.clone();
            bad[index] = option.into();
            assert!(merge_source(&bad, Some("stamp")).is_none());
        }
        let mut extra = args.to_vec();
        extra.push("refs/heads/other".into());
        assert!(merge_source(&extra, Some("stamp")).is_none());
    }

    #[test]
    fn operation_write_requires_exact_command_and_live_per_worktree_head() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let oid = "a".repeat(40);
        let permitted = |args: &[&str], head| {
            operation_write(
                &args.iter().copied().map(String::from).collect::<Vec<_>>(),
                head,
            )
        };
        for op in ["merge", "rebase", "cherry-pick"] {
            assert!(permitted(&[op, "--abort"], Some(&oid)));
            assert!(!permitted(&[op, "--abort"], None));
            assert!(!permitted(&[op, "--abort", "extra"], Some(&oid)));
            assert!(!permitted(&[op, "--skip"], Some(&oid)));
            assert_eq!(permitted(&[op, "--continue"], Some(&oid)), op == "rebase");
        }
        let state = |name| crate::write_guard::operation_head(root, name);
        assert_eq!(state("merge"), None);
        std::fs::write(root.join(".git"), "gitdir: private\n").unwrap();
        let git = root.join("private");
        std::fs::create_dir(&git).unwrap();
        for (op, file) in [("merge", "MERGE_HEAD"), ("cherry-pick", "CHERRY_PICK_HEAD")] {
            std::fs::write(git.join(file), format!("{oid}\n")).unwrap();
            assert_eq!(state(op).as_ref(), Some(&oid));
            std::fs::write(git.join(file), format!("{oid}\n{oid}\n")).unwrap();
            assert_eq!(state(op), None);
        }
        std::fs::write(git.join("REBASE_HEAD"), &oid).unwrap();
        assert_eq!(state("rebase"), None);
        std::fs::create_dir(git.join("rebase-merge")).unwrap();
        assert_eq!(state("rebase").as_ref(), Some(&oid));
        std::fs::remove_file(git.join("REBASE_HEAD")).unwrap();
        assert_eq!(state("rebase"), None);
    }

    #[test]
    fn merge_hash_binds_the_next_literal_add_to_the_index_and_file() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let git = root.join(".git");
        std::fs::create_dir(&git).unwrap();
        std::fs::write(git.join("HEAD"), "ref: refs/heads/main\n").unwrap();
        std::fs::write(git.join("index"), "before").unwrap();
        let path = "a [x] 😀";
        std::fs::write(root.join(path), "saved\r\n").unwrap();
        let request = |args: &[&str]| Invocation {
            root: root.to_owned(),
            executable: root.join("git"),
            args: args.iter().copied().map(String::from).collect(),
            timeout_ms: 5000,
        };
        let add =
            crate::write_guard::merge_add_request(&request(&["hash-object", "--", path])).unwrap();
        assert_eq!(add.args, ["--literal-pathspecs", "add", "--", path]);
        let receipt = || crate::write_guard::stamp(&add, &AtomicBool::new(false)).unwrap();
        let original = receipt();
        std::fs::write(root.join(path), "edited\r\n").unwrap();
        assert_ne!(original, receipt());
        std::fs::write(root.join(path), "saved\r\n").unwrap();
        assert_eq!(original, receipt());
        std::fs::write(git.join("index"), "external").unwrap();
        assert_ne!(original, receipt());
        for args in [
            vec!["hash-object", "-w", path],
            vec!["hash-object", "--", ".git/HEAD"],
            vec!["hash-object", "--", "../outside"],
            vec!["hash-object", "--", "missing"],
            vec!["hash-object", "--", path, path],
        ] {
            assert!(crate::write_guard::merge_add_request(&request(&args)).is_none());
        }
    }

    #[test]
    fn merge_stages_requires_one_literal_unmerged_path() {
        let query = |name: &str| {
            ["--literal-pathspecs", "ls-files", "-u", "-z", "--", name].map(String::from)
        };
        assert!(merge_stages(&query("dir/名 😀 [a].txt")));
        for name in ["", ".", "/", "a/", "a/../b", ".git/config", "a\0b"] {
            assert!(!merge_stages(&query(name)));
        }
        let mut args = query("file").to_vec();
        assert!(!merge_stages(&args[1..]));
        args[2] = "--others".into();
        assert!(!merge_stages(&args));
        args[2] = "-u".into();
        args.push("second".into());
        assert!(!merge_stages(&args));
    }

    #[test]
    fn worktree_file_matching_only_accepts_bounded_inline_excludes() {
        let check = |options: &[&str]| {
            let mut args = vec!["ls-files", "--others", "--ignored", "-z"];
            args.extend_from_slice(options);
            worktree_paths(&args.into_iter().map(String::from).collect::<Vec<_>>())
        };
        assert!(worktree_paths(&["ls-files".into(), "-z".into()]));
        assert!(!worktree_paths(&[]));
        assert!(check(&["--directory", "--exclude-standard"]));
        assert!(check(&["--exclude=*.txt", "--exclude=!私有 😀.txt"]));
        assert!(!check(&[]));
        assert!(!check(&["--exclude-standard", "--exclude=*"]));
        assert!(!check(&["--exclude-from=/tmp/other"]));
        assert!(!check(&["--exclude=x\ny"]));
        assert!(!check(&["--exclude=foo", "--", "path"]));
        assert!(!check(&["--exclude=dir/"; 129]));
    }

    #[test]
    fn deleting_stashes_requires_an_exact_action_position_and_bounded_list() {
        let check = |args: &[&str], stamp: Option<&str>| {
            let args = args.iter().copied().map(String::from).collect::<Vec<_>>();
            stash_deletion(&args, stamp).is_some()
        };
        let id = "a".repeat(40);
        let clear = ["stash", "clear"];
        let drop = ["stash", "drop", "stash@{1}"];
        let one = format!("clear\n{id}");
        let two = format!("stash@{{1}}\n{id}\n{}", "b".repeat(40));
        assert!(check(&clear, Some(&one)));
        assert!(check(&drop, Some(&two)));
        assert!(!check(&clear, Some(&two)));
        assert!(!check(&drop, Some(&one)));
        assert!(!check(&drop, Some(&format!("stash@{{1}}\n{id}"))));
        assert!(!check(&["stash", "drop", "stash@{0}"], Some(&two)));
        assert!(!check(&["stash", "drop", "stash@{1}", "-q"], Some(&two)));
        assert!(!check(
            &["stash", "drop", "HEAD"],
            Some(&format!("HEAD\n{id}"))
        ));
        assert!(!check(&clear, None));
        assert!(!check(&clear, Some("clear\n")));
        assert!(!check(&clear, Some(&format!("clear\n{id}\nHEAD"))));
        assert!(!check(
            &clear,
            Some(&format!(
                "clear{}",
                format!("\n{id}").repeat(STASH_DROP_LIMIT + 1)
            ))
        ));
    }

    #[test]
    fn worktree_creation_needs_an_absolute_destination_and_explicit_guarded_start() {
        let tmp = tempfile::tempdir().unwrap();
        let folder = tmp.path().join("树 1");
        let path = folder.to_str().unwrap();
        let id = "a".repeat(40);
        let args = |v: &[&str]| v.iter().copied().map(String::from).collect::<Vec<_>>();
        let source = |v: &[&str]| worktree_source(&args(v), Some(&id));
        let local = ["worktree", "add", "--", path, "topic"];
        assert_eq!(source(&local).as_deref(), Some("refs/heads/topic"));
        assert!(worktree_source(&args(&local), None).is_none());
        assert_eq!(
            source(&["worktree", "add", "-b", "feature/x", "--", path, &id]).as_deref(),
            Some("HEAD")
        );
        assert_eq!(
            source(&["worktree", "add", "--detach", "--", path, &id]).as_ref(),
            Some(&id)
        );
        for invalid in [
            &["worktree", "add", "--", "relative", "topic"][..],
            &["worktree", "add", "--", path, "-x"],
            &["worktree", "add", "--", path, "HEAD"],
            &["worktree", "add", "--force", "--", path, "topic"],
            &["worktree", "add", "-B", "topic", "--", path, &id],
            &["worktree", "add", "--detach", "--", path, "HEAD"],
            &[
                "worktree",
                "add",
                "-b",
                "topic",
                "--",
                path,
                &"b".repeat(40),
            ],
            &["worktree", "remove", "--", path],
        ] {
            assert!(source(invalid).is_none());
        }
        check_worktree_destination(&args(&local)).unwrap();
        std::fs::create_dir(&folder).unwrap();
        check_worktree_destination(&args(&local)).unwrap();
        std::fs::write(folder.join(".keep"), "keep").unwrap();
        assert_eq!(
            check_worktree_destination(&args(&local)),
            Err(Failure::WriteChanged)
        );
    }

    #[test]
    fn local_branch_writes_are_single_and_bound_to_the_worktree() {
        let tmp = tempfile::tempdir().unwrap();
        let check = |args: &[&str]| {
            let request = Invocation {
                executable: tmp.path().join("unused.exe"),
                root: tmp.path().into(),
                args: args.iter().copied().map(String::from).collect(),
                timeout_ms: 1000,
            };
            execute(request, &AtomicBool::new(false)).err()
        };
        for args in [
            &["branch", "-m", "--", "old", "新/😀"][..],
            &["branch", "-d", "--", "feature"],
            &["branch", "-D", "--", "topic/x"],
        ] {
            assert_eq!(check(args), Some(Failure::WriteChanged));
        }
        for args in [
            &["branch", "-M", "--", "old", "main"][..],
            &["branch", "-m", "--", "new"],
            &["branch", "-m", "--", "main", "main"],
            &["branch", "-d", "-r", "origin/feature"],
            &["branch", "-D", "--", "a", "b"],
            &["branch", "-d", "--", "HEAD"],
            &["branch", "-d", "--", "@{-1}"],
            &["branch", "-D", "--", "-r"],
            &["branch", "-D", "--", "main:feature"],
        ] {
            assert_eq!(check(args), Some(Failure::Invalid));
        }
    }

    #[test]
    fn checkout_requires_a_marker_at_the_selected_root() {
        let parent = tempfile::tempdir().unwrap();
        std::fs::create_dir(parent.path().join(".git")).unwrap();
        let root = parent.path().join("nested");
        std::fs::create_dir(&root).unwrap();
        let request = Invocation {
            executable: parent.path().join("unused.exe"),
            root,
            args: [
                "checkout",
                "-q",
                "--no-overwrite-ignore",
                "--no-guess",
                "main",
                "--",
            ]
            .map(String::from)
            .to_vec(),
            timeout_ms: 1000,
        };
        assert_eq!(
            execute(request, &AtomicBool::new(false)).err(),
            Some(Failure::WriteChanged)
        );
    }

    #[test]
    fn switch_never_forces_a_worktree_or_restores_a_path() {
        let check = |tail: &[&str]| {
            let mut args = vec!["checkout", "-q", "--no-overwrite-ignore"];
            args.extend_from_slice(tail);
            args.push("--");
            switch_revision(&args.into_iter().map(String::from).collect::<Vec<_>>())
        };
        assert!(check(&["--no-guess", "dev/one"]));
        assert!(check(&["--detach", &"f".repeat(40)]));
        assert!(check(&[
            "--track",
            "-b",
            "dev/one",
            "refs/remotes/origin/dev/one"
        ]));
        for bad in ["--force", "@{-1}", "HEAD^", "", "a..b", "a/.b", "name:path"] {
            assert!(!check(&["--no-guess", bad]));
        }
        assert!(!check(&["--detach", "HEAD"]));
        assert!(!check(&["--ignore-other-worktrees", "dev/one"]));
        assert!(!check(&["--no-guess", "dev", "--", "path"]));
        assert!(!check(&["--track", "-B", "one", "refs/remotes/origin/one"]));
        assert!(!check(&[
            "--track",
            "-b",
            "other",
            "refs/remotes/origin/one"
        ]));
    }

    #[test]
    fn branch_creation_only_accepts_a_new_name_at_a_pinned_commit() {
        let tmp = tempfile::tempdir().unwrap();
        let check = |args| {
            let request = Invocation {
                executable: tmp.path().join("unused.exe"),
                root: tmp.path().into(),
                args,
                timeout_ms: 1000,
            };
            execute(request, &AtomicBool::new(true)).err()
        };
        let mut args = [
            "checkout",
            "-q",
            "-b",
            "dev/分支",
            "--no-track",
            "--no-overwrite-ignore",
            "",
            "--",
        ]
        .map(String::from)
        .to_vec();
        for length in [40, 64] {
            args[6] = "1".repeat(length);
            assert_eq!(check(args.clone()), Some(Failure::Cancelled));
        }
        for (i, value) in [
            (1, "-f"),
            (2, "-B"),
            (3, "--force"),
            (3, "@{-1}"),
            (3, ""),
            (4, "--track"),
            (5, "--overwrite-ignore"),
            (6, "HEAD"),
            (7, "file"),
        ] {
            let mut invalid = args.clone();
            invalid[i] = value.into();
            assert_eq!(check(invalid), Some(Failure::Invalid));
        }
        args.push("path".into());
        assert_eq!(check(args), Some(Failure::Invalid));
        let validate = |name| {
            check(
                ["check-ref-format", "--branch", name]
                    .map(String::from)
                    .to_vec(),
            )
        };
        assert_eq!(validate("feature/one"), Some(Failure::Cancelled));
        assert_eq!(validate("--help"), Some(Failure::Invalid));
    }

    #[test]
    fn apply_is_index_only_and_requires_one_bounded_patch() {
        let dir = tempfile::tempdir().unwrap();
        let patch = dir.path().join("change.patch");
        let command = |args: &[&str]| {
            let mut args = args.iter().map(|s| s.to_string()).collect::<Vec<_>>();
            args.push(patch.to_string_lossy().into_owned());
            checked_patch(&args)
        };
        let forward = ["apply", "--cached", "--whitespace=nowarn", "--"];
        assert!(!command(&forward));
        std::fs::write(&patch, "test").unwrap();
        assert!(command(&forward));
        assert!(command(&[
            "apply",
            "--cached",
            "--whitespace=nowarn",
            "--reverse",
            "--"
        ]));
        assert!(!command(&["apply", "--"]));
        assert!(!command(&["apply", "--index", "--whitespace=nowarn", "--"]));
        assert!(!command(&["apply", "--cached", "--unsafe-paths", "--"]));
        std::fs::File::create(&patch)
            .unwrap()
            .set_len(8_000_001)
            .unwrap();
        assert!(!command(&forward));
    }

    #[test]
    fn blame_only_reads_one_literal_path_at_a_fixed_commit() {
        let temp = tempfile::tempdir().unwrap();
        let run = |args| {
            let request = Invocation {
                executable: temp.path().join("unused.exe"),
                root: temp.path().into(),
                args,
                timeout_ms: 1000,
            };
            execute(request, &AtomicBool::new(true)).err()
        };
        let mut args = [
            "blame",
            "--root",
            "--incremental",
            "--encoding=UTF-8",
            "-w",
            &"a".repeat(40),
            "--",
            "dir/中文 😀.txt",
        ]
        .map(str::to_owned)
        .to_vec();
        assert_eq!(run(args.clone()), Some(Failure::Cancelled));
        for (index, value) in [
            (1, "--reverse"),
            (2, "--porcelain"),
            (3, "--contents"),
            (4, "-M"),
            (5, "HEAD"),
            (6, "--other"),
            (7, ""),
            (7, "../x"),
            (7, "/x"),
            (7, ".git/config"),
        ] {
            let mut invalid = args.clone();
            invalid[index] = value.into();
            assert_eq!(run(invalid), Some(Failure::Invalid));
        }
        args.remove(4);
        args[4] = "b".repeat(64);
        args[6] = "-file".into();
        assert_eq!(run(args.clone()), Some(Failure::Cancelled));
        args.push("other".into());
        assert_eq!(run(args), Some(Failure::Invalid));
    }

    #[test]
    fn graph_refs_requires_a_bounded_read_only_projection() {
        let temp = tempfile::tempdir().unwrap();
        let run = |args| {
            let request = Invocation {
                executable: temp.path().join("unused.exe"),
                root: temp.path().into(),
                args,
                timeout_ms: 1000,
            };
            execute(request, &AtomicBool::new(true)).err()
        };
        let config = |mode: &str, key: &str| run(vec!["config".into(), mode.into(), key.into()]);
        let key = "branch.feature/topic.vscode-merge-base";
        assert_eq!(config("--get", key), Some(Failure::Cancelled));
        assert_eq!(config("--unset", key), Some(Failure::Invalid));
        assert_eq!(
            config("--get", "branch.feature.remote"),
            Some(Failure::Invalid)
        );
        assert_eq!(
            config("--get", "branch..vscode-merge-base"),
            Some(Failure::Invalid)
        );
        let mut pair = vec!["merge-base".into(), "a".repeat(40), "b".repeat(40)];
        assert_eq!(run(pair.clone()), Some(Failure::Cancelled));
        pair[1] = "--all".into();
        assert_eq!(run(pair), Some(Failure::Invalid));
        for length in [40, 64] {
            let query = vec![
                "for-each-ref".into(),
                "--count=1025".into(),
                "--format=%(refname)".into(),
                format!("--contains={}", "a".repeat(length)),
                "refs/remotes/".into(),
            ];
            assert_eq!(run(query.clone()), Some(Failure::Cancelled));
            for (index, arg) in [
                (1, "--count=0"),
                (2, "--format=%(contents)"),
                (3, "--contains=HEAD"),
                (4, "refs/"),
            ] {
                let mut bad = query.clone();
                bad[index] = arg.into();
                assert_eq!(run(bad), Some(Failure::Invalid));
            }
            let mut extra = query;
            extra.push("--shell".into());
            assert_eq!(run(extra), Some(Failure::Invalid));
        }
        let mut args = GRAPH_REFS.map(String::from).to_vec();
        assert_eq!(run(args.clone()), Some(Failure::Cancelled));
        for (i, value) in [(1, "--count=0"), (2, "--format=%(contents)"), (3, "refs")] {
            let mut changed = args.clone();
            changed[i] = value.into();
            assert_eq!(run(changed), Some(Failure::Invalid));
        }
        args.push("--shell".into());
        assert_eq!(run(args), Some(Failure::Invalid));
    }

    #[test]
    fn ignored_path_query_is_exact_and_cancellable() {
        let tmp = tempfile::tempdir().unwrap();
        let stopped = AtomicBool::new(true);
        let request = |args| Invocation {
            executable: tmp.path().join("unused.exe"),
            root: tmp.path().into(),
            args,
            timeout_ms: 1000,
        };
        assert_eq!(
            execute(request(vec!["remote".into()]), &stopped).err(),
            Some(Failure::Cancelled)
        );
        for option in ["-v", "add", "remove", "update"] {
            assert_eq!(
                execute(request(vec!["remote".into(), option.into()]), &stopped).err(),
                Some(Failure::Invalid)
            );
        }
        let mut args = IGNORED_PATHS.map(String::from).to_vec();
        assert_eq!(
            execute(request(args.clone()), &stopped).err(),
            Some(Failure::Cancelled)
        );
        args.push("--stage".into());
        assert_eq!(
            execute(request(args), &stopped).err(),
            Some(Failure::Invalid)
        );
    }

    #[test]
    fn undo_targets_only_the_selected_ref_and_one_parent() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path().join(".git");
        std::fs::create_dir(&dir).unwrap();
        let head = dir.join("HEAD");
        let id = "5".repeat(40);
        let parent = format!("{id}^1");
        let branch = "refs/heads/main";
        let valid = |args: &[&str]| {
            crate::write_guard::undo_ref(&Invocation {
                executable: tmp.path().join("unused.exe"),
                root: tmp.path().into(),
                args: args.iter().map(|s| s.to_string()).collect(),
                timeout_ms: 1000,
            })
        };
        let update = |target: &str, new: &str| {
            valid(&[
                "update-ref",
                "-m",
                "reset: moving to HEAD~",
                target,
                new,
                &id,
            ])
        };
        std::fs::write(&head, "ref: refs/heads/main\n").unwrap();
        assert!(update(branch, &parent));
        assert!(valid(&["update-ref", "-d", branch, &id]));
        assert!(!valid(&["update-ref", "-d", "HEAD", &id]));
        assert!(!valid(&["update-ref", "-d", branch, "HEAD"]));
        assert!(!update("refs/heads/other", &parent));
        assert!(!update(branch, "HEAD~2"));
        assert!(!update(branch, &format!("{id}^2")));
        std::fs::write(&head, &id).unwrap();
        assert!(update("HEAD", &parent));
        assert!(!update(branch, &parent));
        assert!(!valid(&["update-ref", "-d", "HEAD", &id]));
    }

    #[test]
    fn identity_policy_only_prefixes_an_index_commit() {
        let tmp = tempfile::tempdir().unwrap();
        let run = |args: &[&str]| {
            execute(
                Invocation {
                    executable: tmp.path().join("unused.exe"),
                    root: tmp.path().into(),
                    args: args.iter().map(|s| s.to_string()).collect(),
                    timeout_ms: 1000,
                },
                &AtomicBool::new(true),
            )
            .err()
        };
        let policy = "user.useConfigOnly=true";
        let editor = |flags: &[&str]| {
            let mut args = vec!["commit", "--edit", "--quiet"];
            args.extend_from_slice(flags);
            crate::write_guard::editor_commit(
                &args.into_iter().map(String::from).collect::<Vec<_>>(),
            )
        };
        assert!(editor(&["--allow-empty"]));
        assert!(editor(&["--amend"]));
        assert!(editor(&[
            "--verbose",
            "--signoff",
            "-S",
            "--amend",
            "--no-verify"
        ]));
        assert!(!editor(&["--amend", "--no-edit"]));
        assert!(!editor(&["--amend", "--allow-empty"]));
        assert!(editor(&[
            "--verbose",
            "--signoff",
            "-S",
            "--allow-empty",
            "--no-verify"
        ]));
        assert!(!editor(&["--allow-empty-message"]));
        assert!(!editor(&["--allow-empty", "--allow-empty"]));
        assert_eq!(
            run(&["-c", policy, "commit", "-m", "message"]),
            Some(Failure::Cancelled)
        );
        assert_eq!(
            run(&["-c", policy, "commit", "--signoff", "-m", "message"]),
            Some(Failure::Cancelled)
        );
        for flags in [
            vec!["-S"],
            vec!["-S", "--signoff"],
            vec!["--no-verify"],
            vec!["--allow-empty"],
            vec!["--amend"],
            vec!["-S", "--signoff", "--amend", "--no-verify"],
            vec!["-S", "--signoff", "--allow-empty", "--no-verify"],
            vec!["-S", "--signoff", "--no-verify"],
        ] {
            let mut argv = vec!["-c", policy, "commit"];
            argv.extend(flags);
            argv.extend(["-m", "message"]);
            assert_eq!(run(&argv), Some(Failure::Cancelled));
        }
        for flags in [
            vec!["--amend"],
            vec!["-S", "--signoff", "--amend", "--no-verify"],
        ] {
            let mut argv = vec!["-c", policy, "commit"];
            argv.extend(flags);
            argv.push("--no-edit");
            assert_eq!(run(&argv), Some(Failure::Cancelled));
        }
        for args in [
            &["-c", policy, "commit", "--signoff", "-S", "-m", "message"][..],
            &["-c", policy, "commit", "--no-edit"],
            &[
                "-c",
                policy,
                "commit",
                "--amend",
                "--reset-author",
                "--no-edit",
            ],
            &[
                "-c",
                policy,
                "commit",
                "--allow-empty",
                "--amend",
                "-m",
                "message",
            ],
            &[
                "-c", policy, "commit", "--amend", "--amend", "-m", "message",
            ],
            &[
                "-c",
                policy,
                "commit",
                "--no-verify",
                "--no-verify",
                "-m",
                "message",
            ],
            &["-c", policy, "commit", "--no-verify", "-am", "message"],
            &[
                "-c",
                policy,
                "commit",
                "--allow-empty-message",
                "-m",
                "message",
            ],
            &[
                "-c",
                policy,
                "commit",
                "--allow-empty",
                "--allow-empty",
                "-m",
                "message",
            ],
            &[
                "-c",
                policy,
                "commit",
                "--no-verify",
                "--allow-empty",
                "-m",
                "message",
            ],
            &["-c", policy, "commit", "-Sother", "-m", "message"],
            &["-c", policy, "commit", "-S", "-S", "-m", "message"],
            &[
                "-c",
                policy,
                "commit",
                "--signoff",
                "--signoff",
                "-m",
                "message",
            ],
            &["-c", policy, "commit", "--edit", "--quiet", "--signoff"],
            &["-c", "user.name=other", "commit", "-m", "message"][..],
            &["-c", policy, "commit", "-am", "message"],
            &["-c", policy, "commit", "-m", "message", "--", "file"],
            &["-c", policy, "add", "."],
        ] {
            assert_eq!(run(args), Some(Failure::Invalid));
        }
    }

    #[test]
    fn template_query_is_exact_and_cancellable() {
        let tmp = tempfile::tempdir().unwrap();
        let stopped = AtomicBool::new(true);
        let run = |args: &[&str]| {
            execute(
                Invocation {
                    executable: tmp.path().join("unused.exe"),
                    root: tmp.path().into(),
                    args: args.iter().map(|s| s.to_string()).collect(),
                    timeout_ms: 1000,
                },
                &stopped,
            )
            .err()
        };
        assert_eq!(
            run(&["config", "--get", "commit.template"]),
            Some(Failure::Cancelled)
        );
        for args in [
            &["config", "--get", "user.email"][..],
            &["config", "commit.template", "other"],
            &["config", "--get", "commit.template", "other"],
            &["config", "--global", "--get", "commit.template"],
        ] {
            assert_eq!(run(args), Some(Failure::Invalid));
        }
    }

    #[test]
    fn config_is_limited_to_the_selected_physical_worktree() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("parent 😀");
        std::fs::create_dir_all(root.join(".git")).unwrap();
        let root = crate::scan::physical(&root).unwrap();
        let path = root.to_str().unwrap().replace('\\', "/");
        let mut req = Invocation {
            executable: root.join("unused.exe"),
            root,
            timeout_ms: 1000,
            args: ["config", "--global", "--add", "safe.directory", &path]
                .map(String::from)
                .to_vec(),
        };
        assert!(exact_directory_grant(&req));
        for value in [
            "*",
            "",
            &format!("{path}/*"),
            &format!("{path}/.."),
            &format!("{path}/other"),
        ] {
            req.args[4] = value.to_owned();
            assert!(!exact_directory_grant(&req));
        }
        req.args[4] = path;
        req.args[3] = "core.hooksPath".into();
        assert!(!exact_directory_grant(&req));
        req.args[3] = "safe.directory".into();
        req.args.push("--system".into());
        assert!(!exact_directory_grant(&req));
    }
}
