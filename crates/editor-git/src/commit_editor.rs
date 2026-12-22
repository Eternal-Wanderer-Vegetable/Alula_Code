//! One editor rendezvous per command ticket. Git owns COMMIT_EDITMSG and
//! performs template preparation, cleanup, hooks and the eventual ref update.
use crate::Failure;
use std::{
    fs::{self, File},
    io::{Read, Write},
    process::{ChildStdin, Command, Stdio},
    sync::Mutex,
    time::{Duration, Instant},
};

const LIMIT: usize = 4 * 1024 * 1024;
// Git appends the message path as a positional argument. Neither a path
// nor user input is interpolated into shell source. EOF means discard.
const EDITOR: &str = r#"sh -c 'set -e; dir="$ALULA_EDIT_DIR"; test ! -L "$1"; head -c 4194305 < "$1" > "$dir/input"; : > "$dir/ready"; IFS= read -r action; test "$action" = accept; test ! -L "$1"; cmp -s "$dir/input" "$1"; cat "$dir/reply" > "$1"' alula"#;

#[derive(Default)]
enum State {
    #[default]
    Starting,
    Offered(String),
    Editing,
    Replied(Option<String>),
    Finished,
}

#[derive(Default)]
pub struct CommitEditor(Mutex<State>);

impl CommitEditor {
    pub fn take_text(&self) -> Option<String> {
        let mut state = self.0.lock().ok()?;
        if let State::Offered(text) = &mut *state {
            let text = std::mem::take(text);
            *state = State::Editing;
            Some(text)
        } else {
            None
        }
    }

    pub fn finish(&self, text: Option<String>) -> bool {
        let Ok(mut state) = self.0.lock() else {
            return false;
        };
        if !matches!(*state, State::Editing)
            || text
                .as_ref()
                .is_some_and(|s| s.len() > LIMIT || s.contains('\0'))
        {
            return false;
        }
        *state = State::Replied(text);
        true
    }
}

pub(crate) struct EditorProcess<'a> {
    editor: &'a CommitEditor,
    dir: tempfile::TempDir,
    pub stdin: Option<ChildStdin>,
    pub discarded: bool,
    waiting: bool,
}

impl<'a> EditorProcess<'a> {
    pub fn prepare(command: &mut Command, editor: &'a CommitEditor) -> Result<Self, Failure> {
        let dir = tempfile::Builder::new()
            .prefix("alula-git-editor-")
            .tempdir()
            .map_err(|_| Failure::Unavailable)?;
        let path = dir.path().to_str().ok_or(Failure::Invalid)?;
        let path = if cfg!(windows) {
            path.replace('\\', "/")
        } else {
            path.to_owned()
        };
        command
            .env("GIT_EDITOR", EDITOR)
            .env("ALULA_EDIT_DIR", path)
            .stdin(Stdio::piped());
        Ok(Self {
            editor,
            dir,
            stdin: None,
            discarded: false,
            waiting: false,
        })
    }

    // Called by the existing supervised child loop. Only the explicit edit
    // interval has a longer deadline. Writes retain their normal timeout.
    pub fn update(
        &mut self,
        cancelled: bool,
        deadline: &mut Instant,
        timeout: Duration,
    ) -> Result<(), Failure> {
        if self.stdin.is_none() {
            return Ok(());
        }
        if cancelled {
            self.discarded = true;
            self.stdin.take();
            *deadline = Instant::now() + timeout;
            return Ok(());
        }
        if !self.waiting {
            if !self.dir.path().join("ready").exists() {
                return Ok(());
            }
            let path = self.dir.path().join("input");
            if !path
                .symlink_metadata()
                .is_ok_and(|m| m.is_file() && m.len() <= LIMIT as u64)
            {
                return Err(Failure::OutputLimit);
            }
            let mut text = String::new();
            File::open(path)
                .map_err(|_| Failure::Unavailable)?
                .take((LIMIT + 1) as u64)
                .read_to_string(&mut text)
                .map_err(|_| Failure::Invalid)?;
            if text.len() > LIMIT || text.contains('\0') {
                return Err(Failure::Invalid);
            }
            *self.editor.0.lock().map_err(|_| Failure::Unavailable)? = State::Offered(text);
            self.waiting = true;
            *deadline = Instant::now() + Duration::from_secs(3600);
        }
        let response = {
            let mut state = self.editor.0.lock().map_err(|_| Failure::Unavailable)?;
            let State::Replied(text) = &mut *state else {
                return Ok(());
            };
            let response = text.take();
            *state = State::Finished;
            response
        };
        let mut stdin = self.stdin.take().ok_or(Failure::Unavailable)?;
        if let Some(text) = response {
            let mut file = fs::OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(self.dir.path().join("reply"))
                .map_err(|_| Failure::Unavailable)?;
            file.write_all(text.as_bytes())
                .map_err(|_| Failure::Unavailable)?;
            drop(file);
            stdin
                .write_all(b"accept\n")
                .map_err(|_| Failure::WriteUnknown)?;
        } else {
            self.discarded = true;
        }
        *deadline = Instant::now() + timeout;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn editing_requires_a_dedicated_command_and_ticket() {
        let editor = CommitEditor::default();
        for (args, session) in [
            (vec!["commit", "--edit", "--quiet"], None),
            (
                vec!["commit", "--edit", "--quiet", "--amend"],
                Some(&editor),
            ),
            (vec!["commit", "-m", "message"], Some(&editor)),
            (vec!["status"], Some(&editor)),
        ] {
            let request = crate::Invocation {
                args: args.into_iter().map(String::from).collect(),
                root: ".".into(),
                executable: "missing".into(),
                timeout_ms: 100,
            };
            assert!(matches!(
                crate::execute_with_editor(request, None, &false.into(), session),
                Err(Failure::Invalid)
            ));
        }
    }

    #[test]
    fn only_one_accepted_reply_per_editor() {
        let editor = CommitEditor::default();
        assert!(editor.take_text().is_none());
        assert!(!editor.finish(None));
        *editor.0.lock().unwrap() = State::Offered("主题 😀\r\n# note\n".into());
        assert_eq!(editor.take_text().as_deref(), Some("主题 😀\r\n# note\n"));
        assert!(editor.take_text().is_none());
        assert!(!editor.finish(Some("bad\0".into())));
        assert!(!editor.finish(Some("x".repeat(LIMIT + 1))));
        assert!(editor.finish(Some("改动 😀".into())));
        assert!(!editor.finish(None));
    }
}
