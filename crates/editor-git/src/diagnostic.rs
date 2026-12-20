//! Public Git diagnostics are a projection, never an edited copy of a command,
//! a credential-bearing URL, a hook message, or file contents.
use serde::Serialize;

#[derive(Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Diagnostic {
    IndexLocked,
    IdentityMissing,
    NotRepository,
    UnsafeRepository,
    Authentication,
    Permission,
    CannotConnect,
    UnknownRevision,
    Pathspec,
    Conflict,
    NothingToCommit,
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
    for (pattern, kind) in [
        ("index.lock", Diagnostic::IndexLocked),
        ("author identity unknown", Diagnostic::IdentityMissing),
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
    fn hook_payload_paths_and_binary_blobs_stay_private() {
        let status = "R  token=CANARY\0旧名 👩‍💻\0?? 秘密.txt\0";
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
