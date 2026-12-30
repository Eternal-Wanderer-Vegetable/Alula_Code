use editor_process::ProcessKind;
use editor_terminal::{Effect, Event, Exit, GridSize, Session, SessionKey};
use std::io::{ErrorKind, Write};
use std::process::{Command, Output, Stdio};

const KEY: SessionKey = SessionKey {
    window: 1,
    terminal: 2,
    generation: 3,
    request: 4,
};

fn launch() -> Session {
    Session::new(
        KEY,
        Some("root 中文".into()),
        GridSize::new(80, 24).unwrap(),
    )
}

fn running() -> Session {
    let mut s = launch();
    assert_eq!(s.dispatch(KEY, Event::Ready(42)), Effect::Ready(42));
    s
}

#[test]
fn owner_grid_and_uninterpreted_bytes() {
    let mut s = running();
    assert_eq!(s.metadata().kind, ProcessKind::Terminal);
    assert_eq!(s.metadata().workspace.as_deref(), Some("root 中文"));
    assert_eq!(s.initial_size(), GridSize::new(80, 24).unwrap());
    assert_eq!(GridSize::new(0, 1), Err(ErrorKind::InvalidInput));
    assert_eq!(GridSize::new(1, 0), Err(ErrorKind::InvalidInput));
    let size = GridSize::new(1, u16::MAX).unwrap();
    assert_eq!(s.dispatch(KEY, Event::Resize(size)), Effect::Resize(size));
    for block in ["\u{feff}👩🏽‍💻e\u{301}\r\n".as_bytes(), b"\0\x03\xff"] {
        for bytes in block.chunks(2) {
            assert_eq!(s.dispatch(KEY, Event::Input(bytes)), Effect::Write(bytes));
            assert_eq!(
                s.dispatch(KEY, Event::Output(bytes)),
                Effect::Deliver(bytes)
            );
        }
    }
}

#[test]
fn cancel_while_starting_or_fail_once() {
    for (event, effect) in [
        (Event::Close, Effect::CancelStart),
        (
            Event::StartFailed(ErrorKind::TimedOut),
            Effect::Failed(ErrorKind::TimedOut),
        ),
        (
            Event::StartFailed(ErrorKind::NotFound),
            Effect::Failed(ErrorKind::NotFound),
        ),
    ] {
        let mut s = launch();
        assert_eq!(s.dispatch(KEY, Event::Ready(0)), Effect::Ignored);
        assert_eq!(s.dispatch(KEY, event), effect);
        assert!(s.is_closed());
        assert_eq!(s.dispatch(KEY, Event::Ready(42)), Effect::Ignored);
        assert_eq!(s.dispatch(KEY, Event::Close), Effect::Ignored);
    }
}

#[test]
fn stale_key_cannot_publish_or_stop_the_current_launch() {
    let mut s = running();
    for key in [
        SessionKey { window: 9, ..KEY },
        SessionKey { terminal: 9, ..KEY },
        SessionKey {
            generation: 2,
            ..KEY
        },
        SessionKey { request: 9, ..KEY },
    ] {
        for e in [
            Event::Close,
            Event::Output(b"old"),
            Event::OutputClosed,
            Event::Exited(Exit::Code(1)),
        ] {
            assert_eq!(s.dispatch(key, e), Effect::Stale);
        }
    }
    assert_eq!(s.dispatch(KEY, Event::Input(b"ok")), Effect::Write(b"ok"));
}

#[test]
fn exit_before_final_output_preserves_tail_and_first_status() {
    let mut s = running();
    let status = Exit::Code(0xc000013a);
    assert_eq!(s.dispatch(KEY, Event::Exited(status)), Effect::Pending);
    assert_eq!(
        s.dispatch(KEY, Event::Exited(Exit::Code(0))),
        Effect::Ignored
    );
    assert_eq!(s.dispatch(KEY, Event::Input(b"late")), Effect::Ignored);
    assert_eq!(
        s.dispatch(KEY, Event::Output(b"tail")),
        Effect::Deliver(b"tail")
    );
    assert_eq!(
        s.dispatch(KEY, Event::OutputClosed),
        Effect::Finished(status)
    );
    assert!(s.is_closed());
    assert_eq!(s.dispatch(KEY, Event::OutputClosed), Effect::Ignored);
}

#[test]
fn shutdown_once_eof_before_signal() {
    let mut s = running();
    assert_eq!(s.dispatch(KEY, Event::Close), Effect::Shutdown);
    assert_eq!(s.dispatch(KEY, Event::Close), Effect::Ignored);
    assert_eq!(s.dispatch(KEY, Event::Input(b"late")), Effect::Ignored);
    assert_eq!(
        s.dispatch(KEY, Event::Output(b"tail")),
        Effect::Deliver(b"tail")
    );
    assert_eq!(s.dispatch(KEY, Event::OutputClosed), Effect::Pending);
    assert_eq!(s.dispatch(KEY, Event::Output(b"late")), Effect::Ignored);
    let status = Exit::Signal(15);
    assert_eq!(
        s.dispatch(KEY, Event::Exited(status)),
        Effect::Finished(status)
    );
    assert_eq!(s.dispatch(KEY, Event::Close), Effect::Ignored);
    assert!(s.is_closed());
}

fn fixture(input: &[u8]) -> Output {
    let mut child = Command::new(env!("CARGO_BIN_EXE_parity-ter-01-contract"))
        .env("ALULA_TER_SENTINEL", "test 中文")
        .env("ALULA_UNRELATED", "must-not-print")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(input).unwrap();
    child.wait_with_output().unwrap()
}

#[test]
fn redirected_fixture_reports_actual_handles_and_exit() {
    let result = fixture("你好👩‍💻\r\n:size\n:exit 256\n:exit 37\n".as_bytes());
    assert_eq!(result.status.code(), Some(37));
    let cwd = std::env::current_dir().unwrap();
    assert_eq!(String::from_utf8(result.stdout).unwrap(),format!("tty stdin=false stdout=false stderr=false\ncwd={}\nsentinel=test 中文\nsize=unavailable\necho=你好👩‍💻\nsize=unavailable\nerror=exit-code\nexit=37\n",cwd.display()));
    assert!(result.stderr.is_empty());
}

#[test]
fn fixture_handles_eof_and_caps_a_line() {
    assert!(fixture(b"").status.success());
    let result = fixture(&[b'x'; 8193]);
    assert_eq!(result.status.code(), Some(2));
    assert!(result.stdout.ends_with(b"error=line-too-long\nexit=2\n"));
}
