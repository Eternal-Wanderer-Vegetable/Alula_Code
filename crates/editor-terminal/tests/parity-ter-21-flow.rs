#![cfg(windows)]

use editor_terminal::conpty::{
    supervisor::{Limits, TerminalSupervisor},
    BatchOutput, Launch, Output,
};
use editor_terminal::flow::{BATCH_BYTES, HIGH_WATER};
use editor_terminal::{Exit, GridSize, Session, SessionKey};
use std::ffi::OsStr;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

const WAIT: Duration = Duration::from_secs(20);
const FLOOD: SessionKey = SessionKey {
    window: 1,
    terminal: 1,
    generation: 1,
    request: 1,
};
const OTHER: SessionKey = SessionKey { window: 2, ..FLOOD };

fn launch(owner: &mut TerminalSupervisor, key: SessionKey, cwd: &Path, exe: &Path, cmd: &str) {
    let session = Session::new(
        key,
        Some(format!("workspace-{}", key.window)),
        GridSize::new(100, 28).unwrap(),
    );
    owner
        .begin(
            session,
            &Launch {
                executable: exe,
                environment: None,
                command_tail: OsStr::new(cmd),
                cwd,
            },
        )
        .unwrap();
    owner.wait_ready(key).unwrap();
}

fn flood(owner: &mut TerminalSupervisor, key: SessionKey, cwd: &Path) {
    let exe = PathBuf::from(std::env::var_os("SystemRoot").unwrap())
        .join("System32")
        .join("cmd.exe");
    launch(
        owner,
        key,
        cwd,
        &exe,
        "/d /q /c for /L %i in (1,1,12000) do @echo ROW-%i-abcdefghijklmnopqrstuvwxyz",
    );
    let start = Instant::now();
    loop {
        let stats = owner.flow_status(key).unwrap().output;
        if stats.closed {
            let mut text = Vec::new();
            while let Some(Output::Bytes(b)) = owner.recv(key, WAIT).unwrap() {
                text.extend(b);
            }
            panic!(
                "short stream {stats:?} {:?}",
                String::from_utf8_lossy(&text[..text.len().min(350)])
            );
        }
        if stats.paused {
            assert_eq!(stats.backlog(), HIGH_WATER);
            break;
        }
        assert!(start.elapsed() < WAIT, "{stats:?}");
        std::thread::sleep(Duration::from_millis(10));
    }
}

fn echo(owner: &mut TerminalSupervisor, word: &str) {
    owner.write(OTHER, format!("{word}\r").as_bytes()).unwrap();
    let start = Instant::now();
    let mut text = Vec::new();
    while start.elapsed() < WAIT {
        let Some(Output::Bytes(bytes)) = owner.recv(OTHER, WAIT).unwrap() else {
            panic!("echo unavailable")
        };
        text.extend(bytes);
        if String::from_utf8_lossy(&text).contains(&format!("echo={word}")) {
            return;
        }
    }
    panic!("other session stalled");
}

#[test]
fn windows_flow_control() {
    let cwd = tempfile::tempdir().unwrap();
    let mut owner = TerminalSupervisor::new(Limits::default());
    launch(
        &mut owner,
        OTHER,
        cwd.path(),
        Path::new(env!("CARGO_BIN_EXE_parity-ter-01-contract")),
        "",
    );
    flood(&mut owner, FLOOD, cwd.path());
    echo(&mut owner, "alive");
    let Some(BatchOutput::Bytes(first)) = owner.recv_batch(FLOOD, WAIT).unwrap() else {
        panic!()
    };
    assert_eq!(
        owner.flow_status(FLOOD).unwrap().output.backlog(),
        HIGH_WATER
    );
    assert!(owner.acknowledge(FLOOD, first.end + 1).is_err());
    assert!(owner
        .acknowledge(
            SessionKey {
                generation: 2,
                ..FLOOD
            },
            first.end
        )
        .is_err());
    owner.acknowledge(FLOOD, first.end).unwrap();
    let mut raw = first.bytes;
    let final_stats = loop {
        match owner
            .recv_batch(FLOOD, WAIT)
            .unwrap()
            .expect("output timeout")
        {
            BatchOutput::Bytes(batch) => {
                assert!(batch.bytes.len() <= BATCH_BYTES);
                raw.extend(batch.bytes);
                assert!(raw.len() < 2_000_000);
                assert_eq!(batch.end, raw.len() as u64);
                std::thread::sleep(Duration::from_millis(4));
                owner.acknowledge(FLOOD, batch.end).unwrap();
            }
            BatchOutput::Exited(exit, stats) => {
                assert_eq!(exit, Exit::Code(0));
                break stats.output;
            }
        }
    };
    eprintln!("output={final_stats:?}");
    assert_eq!(final_stats.peak, HIGH_WATER);
    assert!(final_stats.pauses > 0);
    assert_eq!(final_stats.pauses, final_stats.resumes);
    assert_eq!(final_stats.acknowledged, raw.len() as u64);
    let text = std::str::from_utf8(&raw).unwrap();
    let mut rows = text.split("ROW-").skip(1);
    for i in 1..=12000 {
        let row = rows.next().expect("missing row");
        assert!(
            row.starts_with(&format!("{i}-abcdefghijklmnopqrstuvwxyz")),
            "expected {i}, got {row:?}"
        );
    }
    assert!(rows.next().is_none());

    for generation in [2, 3] {
        let key = SessionKey {
            generation,
            request: generation,
            ..FLOOD
        };
        flood(&mut owner, key, cwd.path());
        let before = Instant::now();
        let data = [b'x'; BATCH_BYTES];
        let mut accepted = 0;
        loop {
            match owner.write(key, &data) {
                Ok(()) => accepted += data.len(),
                Err(e) => {
                    assert_eq!(e.kind(), ErrorKind::WouldBlock);
                    break;
                }
            }
            assert!(accepted <= 4 * HIGH_WATER);
        }
        let input = owner.flow_status(key).unwrap().input;
        assert!(input.backlog() <= HIGH_WATER);
        assert_eq!(input.accepted, accepted as u64);
        eprintln!("saturated input={input:?}");
        echo(&mut owner, &format!("interactive{generation}"));
        if generation == 2 {
            owner.cancel(key);
        } else {
            owner.close_workspace(1, "workspace-1");
        }
        eprintln!("control {generation} elapsed {:?}", before.elapsed());
        assert!(before.elapsed() < WAIT);
        assert_eq!(owner.occupied(), 1);
    }
    owner.close_window(2);
    assert_eq!(owner.occupied(), 0);
}
