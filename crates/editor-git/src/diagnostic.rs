//! Public Git diagnostics are a projection, never an edited copy of a command,
//! a credential-bearing URL, a hook message, or file contents.
use serde::Serialize;

#[derive(Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Diagnostic {
    IndexLocked,
    RefLocked,
    RefChanged,
    BranchNotFullyMerged,
    DiskFull,
    WriteFailed,
    IdentityMissing,
    SigningFailed,
    NotRepository,
    CloneDestination,
    CloneFailed,
    CloneModulesFailed,
    CloneModulesCancelled,
    ExistingRepository,
    ParentRepository,
    UnsafeRepository,
    Authentication,
    Certificate,
    InteractionRequired,
    HostKeyRejected,
    HostKeyMismatch,
    Permission,
    CannotConnect,
    TagConflict,
    NonFastForward,
    LeaseRejected,
    IncludesRejected,
    AtomicPushUnsupported,
    HookRejected,
    PushRejected,
    UnsupportedPushTarget,
    PublicationIncomplete,
    UnknownRevision,
    DirtyWorkTree,
    Pathspec,
    Conflict,
    CherryPickEmpty,
    NothingToCommit,
    MessageUnchanged,
    Warning,
    Other,
}

pub fn diagnose(stderr: &[u8], code: i32) -> Option<Diagnostic> {
    if stderr.is_empty() {
        return None;
    }
    let text = String::from_utf8_lossy(stderr).to_ascii_lowercase();
    // A file name or hook message containing these words is not an
    // ownership refusal. Only Git's fatal diagnostic may offer a grant.
    if code == 128
        && text
            .lines()
            .any(|line| line.starts_with("fatal: detected dubious ownership in repository at "))
    {
        return Some(Diagnostic::UnsafeRepository);
    }
    // A permission or storage failure can name the very same .lock file.
    // Never turn a failed compare-and-swap into a retryable lock conflict.
    if code != 0 {
        // Signers may report a key path, a user identity, or an agent error.
        // Do not replay those failures as filesystem or index failures.
        if text.contains("failed to sign the data")
            || text.contains("signing failed:")
            || text.contains("user.signingkey needs to be set")
            || (text.contains("failed to write commit object")
                && [
                    "cannot spawn ",
                    "couldn't load public key",
                    "load key ",
                    "no private key",
                    "agent refused operation",
                    "ssh-keygen failed",
                ]
                .iter()
                .any(|s| text.contains(s)))
        {
            return Some(Diagnostic::SigningFailed);
        }
        if [
            "no space left on device",
            "disk quota exceeded",
            "not enough space on the disk",
            "disk is full",
        ]
        .iter()
        .any(|s| text.contains(s))
        {
            return Some(Diagnostic::DiskFull);
        }
        if [
            "permission denied",
            "access is denied",
            "read-only file system",
            "insufficient permission for adding an object",
            "operation not permitted",
        ]
        .iter()
        .any(|s| text.contains(s))
            && !text.contains("authentication failed")
        {
            return Some(Diagnostic::Permission);
        }
        if text.contains("cannot lock ref")
            && (text.contains("but expected") || text.contains("reference already exists"))
        {
            return Some(Diagnostic::RefChanged);
        }
        if text.contains("index.lock")
            && (text.contains("unable to create") || text.contains("file exists"))
        {
            return Some(Diagnostic::IndexLocked);
        }
        if text.contains("cannot lock ref")
            || text.contains("unable to lock ref")
            || (text.contains("file exists")
                && (text.contains("head.lock") || text.contains("packed-refs.lock")))
        {
            return Some(Diagnostic::RefLocked);
        }
        if [
            "unable to write",
            "error writing",
            "failed to write",
            "could not write",
            "input/output error",
        ]
        .iter()
        .any(|s| text.contains(s))
        {
            return Some(Diagnostic::WriteFailed);
        }
    }
    // This diagnostic can authorize cleaning up an otherwise unchanged
    // cherry-pick. Do not infer it from a generic empty commit or conflict.
    if code == 1
        && text.lines().next()
            == Some("the previous cherry-pick is now empty, possibly due to conflict resolution.")
    {
        return Some(Diagnostic::CherryPickEmpty);
    }
    // Only a normal branch deletion refused by Git can offer a force
    // confirmation. A nonzero exit or a worktree conflict is insufficient.
    if code == 1
        && text.lines().any(|line| {
            line.strip_prefix("error: the branch '")
                .is_some_and(|tail| {
                    tail.trim_end_matches('.')
                        .ends_with("' is not fully merged")
                })
        })
    {
        return Some(Diagnostic::BranchNotFullyMerged);
    }
    for (pattern, kind) in [
        ("author identity unknown", Diagnostic::IdentityMissing),
        ("committer identity unknown", Diagnostic::IdentityMissing),
        ("empty ident name", Diagnostic::IdentityMissing),
        ("auto-detection is disabled", Diagnostic::IdentityMissing),
        ("auto-detect email", Diagnostic::IdentityMissing),
        ("not a git repository", Diagnostic::NotRepository),
        ("authentication failed", Diagnostic::Authentication),
        ("could not read username", Diagnostic::Authentication),
        ("permission denied", Diagnostic::Permission),
        ("could not resolve host", Diagnostic::CannotConnect),
        ("failed to connect", Diagnostic::CannotConnect),
        ("unknown revision", Diagnostic::UnknownRevision),
        ("bad revision", Diagnostic::UnknownRevision),
        ("pathspec", Diagnostic::Pathspec),
        ("conflict", Diagnostic::Conflict),
        ("nothing to commit", Diagnostic::NothingToCommit),
        (
            "aborting commit; you did not edit the message",
            Diagnostic::MessageUnchanged,
        ),
        (
            "aborting commit due to empty commit message",
            Diagnostic::MessageUnchanged,
        ),
    ] {
        if text.contains(pattern) {
            return Some(kind);
        }
    }
    Some(if code == 0 {
        Diagnostic::Warning
    } else {
        Diagnostic::Other
    })
}

/// Only expose recognized structure. In particular, do not treat arbitrary
/// stdout from an executable named "git" as trusted text.
pub fn stdout_preview(command: &str, bytes: &[u8]) -> Option<String> {
    if bytes.is_empty() {
        return None;
    }
    let hidden = || format!("[{} bytes]", bytes.len());
    let value = match command {
        "status" => {
            let mut fields = bytes.split(|&byte| byte == 0);
            let mut statuses = Vec::new();
            while let Some(field) = fields.next() {
                if field.is_empty() {
                    break;
                }
                // Porcelain -b emits the branch and upstream before paths.
                // Neither belongs in diagnostics.
                if statuses.is_empty() && field.starts_with(b"## ") {
                    continue;
                }
                if field.len() < 4
                    || field[2] != b' '
                    || !field[..2].iter().all(|c| b" MADRCUT?!".contains(c))
                {
                    return Some(hidden());
                }
                if statuses.len() == 12 {
                    statuses.push("…".into());
                    break;
                }
                statuses.push(format!("{}{} [path]", field[0] as char, field[1] as char));
                if field[..2].iter().any(|c| matches!(c, b'R' | b'C')) {
                    fields.next();
                }
            }
            if statuses.is_empty() {
                hidden()
            } else {
                statuses.join(" | ")
            }
        }
        "rev-parse" => {
            let trimmed = bytes.trim_ascii();
            if matches!(trimmed, b"true" | b"false" | b"HEAD") {
                String::from_utf8_lossy(trimmed).into_owned()
            } else if matches!(trimmed.len(), 40 | 64) && trimmed.iter().all(u8::is_ascii_hexdigit)
            {
                format!("{}…", String::from_utf8_lossy(&trimmed[..8]))
            } else {
                hidden()
            }
        }
        _ => hidden(),
    };
    Some(value)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn untrusted_messages_only_select_categories() {
        let input=b"fatal: Authentication failed for https://user:CANARY@example.invalid/x?token=PRIVATE\nAuthorization: Bearer SECRET";
        assert_eq!(diagnose(input, 128), Some(Diagnostic::Authentication));
        assert_eq!(
            diagnose(b"private stderr CANARY", 1),
            Some(Diagnostic::Other)
        );
        assert_eq!(
            diagnose(b"unable to create C:/CANARY/index.lock", 128),
            Some(Diagnostic::IndexLocked)
        );
        assert_eq!(
            diagnose(
                b"fatal: detected dubious ownership in repository at '/index.lock'",
                128
            ),
            Some(Diagnostic::UnsafeRepository)
        );
        assert_eq!(
            diagnose(b"fatal: bad path 'dubious ownership'", 128),
            Some(Diagnostic::Other)
        );
        assert_eq!(diagnose(b"", 0), None);
    }

    #[test]
    fn branch_refusal_is_distinct_from_worktree_and_generic_errors() {
        for message in [
            "error: the branch 'topic' is not fully merged\nhint: other text",
            "error: The branch 'fix/😀' is not fully merged.\r\n",
        ] {
            assert_eq!(
                diagnose(message.as_bytes(), 1),
                Some(Diagnostic::BranchNotFullyMerged)
            );
            assert_ne!(
                diagnose(message.as_bytes(), 128),
                Some(Diagnostic::BranchNotFullyMerged)
            );
        }
        for message in [
            "error: cannot delete branch 'topic' used by worktree at 'CANARY'",
            "hint: the branch 'topic' is not fully merged",
            "fatal: not fully merged",
        ] {
            assert_ne!(
                diagnose(message.as_bytes(), 1),
                Some(Diagnostic::BranchNotFullyMerged)
            );
        }
    }

    #[test]
    fn signer_errors_hide_paths_and_never_offer_lock_retry() {
        for input in [
            "error: gpg failed to sign the data",
            "gpg: signing failed: Operation cancelled",
            "error: cannot spawn /SECRET: Permission denied\nfatal: failed to write commit object",
            "error: Couldn't load public key SECRET\nfatal: failed to write commit object",
            "error: Load key SECRET: incorrect passphrase\nfatal: failed to write commit object",
            "fatal: user.signingkey needs to be set for ssh signing",
        ] {
            assert_eq!(
                diagnose(input.as_bytes(), 128),
                Some(Diagnostic::SigningFailed)
            );
        }
        assert_eq!(
            diagnose(b"fatal: failed to write commit object", 128),
            Some(Diagnostic::WriteFailed)
        );
    }

    #[test]
    fn cherry_pick_empty_is_an_exact_failure() {
        let line = "The previous cherry-pick is now empty, possibly due to conflict resolution.";
        assert_eq!(
            diagnose(format!("{line}\r\nOther advice").as_bytes(), 1),
            Some(Diagnostic::CherryPickEmpty)
        );
        for (msg, code) in [
            (line.to_string(), 128),
            (line.to_string(), 0),
            (format!("hook: {line}"), 1),
            (format!("rejected\n{line}"), 1),
            ("nothing to commit".into(), 1),
        ] {
            assert_ne!(
                diagnose(msg.as_bytes(), code),
                Some(Diagnostic::CherryPickEmpty)
            );
        }
        assert_eq!(
            diagnose(format!("{line}\nerror: permission denied").as_bytes(), 1),
            Some(Diagnostic::Permission)
        );
    }

    #[test]
    fn lock_names_do_not_hide_the_failure_cause() {
        for (message, kind) in [
            (
                "fatal: Unable to create '仓库 👨‍💻/.git/index.lock': File exists.",
                Diagnostic::IndexLocked,
            ),
            (
                "fatal: Unable to create 'foo/index.lock': Permission denied",
                Diagnostic::Permission,
            ),
            (
                "fatal: Unable to create 'foo/index.lock': Read-only file system",
                Diagnostic::Permission,
            ),
            (
                "fatal: cannot lock ref 'HEAD': Unable to create 'main.lock': File exists",
                Diagnostic::RefLocked,
            ),
            (
                "fatal: cannot lock ref 'HEAD': is at abc but expected def",
                Diagnostic::RefChanged,
            ),
            (
                "fatal: cannot lock ref 'HEAD': Permission denied",
                Diagnostic::Permission,
            ),
            (
                "fatal: unable to write new index file: No space left on device",
                Diagnostic::DiskFull,
            ),
            ("error: unable to write index", Diagnostic::WriteFailed),
            ("fatal: bad path 'index.lock'", Diagnostic::Other),
        ] {
            assert_eq!(diagnose(message.as_bytes(), 128), Some(kind));
        }
    }

    #[test]
    fn hook_payload_paths_and_binary_blobs_stay_private() {
        let status = "## CANARY...private/ref [ahead 1]\0R  token=CANARY\0旧名 👩‍💻\0?? 秘密.txt\0";
        assert_eq!(
            stdout_preview("status", status.as_bytes()).unwrap(),
            "R  [path] | ?? [path]"
        );
        assert_eq!(stdout_preview("rev-parse", b"true\r\n").unwrap(), "true");
        for command in ["status", "commit", "log", "rev-parse", "cat-file", "diff"] {
            let value =
                stdout_preview(command, "\u{feff}👩‍💻 e\u{301}\r\nCANARY\0".as_bytes()).unwrap();
            assert!(!value.contains("CANARY"));
        }
        assert!(
            stdout_preview("status", "?? x\0".repeat(1000).as_bytes())
                .unwrap()
                .len()
                < 256
        );
    }
}
