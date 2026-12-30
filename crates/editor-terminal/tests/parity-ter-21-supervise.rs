#![cfg(windows)]

use editor_process::{ProcessKind, ProcessSupervisor};
use editor_terminal::conpty::{
    supervisor::{Limits, TerminalSupervisor},
    Launch, Output,
};
use editor_terminal::{Exit, GridSize, Session, SessionKey};
use std::ffi::OsStr;
use std::io::ErrorKind;
use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::path::Path;
use std::time::{Duration, Instant};
use windows_sys::Win32::{
    Foundation::WAIT_OBJECT_0,
    System::Threading::{
        GetCurrentProcess, GetProcessHandleCount, OpenProcess, WaitForSingleObject,
        PROCESS_SYNCHRONIZE,
    },
};

fn key(window: u64, terminal: u64) -> SessionKey {
    SessionKey {
        window,
        terminal,
        request: 1,
        generation: 1,
    }
}

fn session(key: SessionKey, scope: &str) -> Session {
    Session::new(key, Some(scope.into()), GridSize::new(100, 28).unwrap())
}

fn handles() -> u32 {
    let mut count = 0;
    // SAFETY: writable count, valid current process pseudo-handle.
    assert_ne!(
        unsafe { GetProcessHandleCount(GetCurrentProcess(), &mut count) },
        0
    );
    count
}

fn receive(owner: &mut TerminalSupervisor, key: SessionKey, marker: Option<&str>) -> Option<Exit> {
    let until = Instant::now() + Duration::from_secs(15);
    let mut data = Vec::new();
    loop {
        let left = until.saturating_duration_since(Instant::now());
        assert!(!left.is_zero() && data.len() < 65536);
        match owner.recv(key, left).unwrap().expect("PTY timeout") {
            Output::Bytes(chunk) => {
                data.extend(chunk);
                if marker.is_some_and(|m| data.windows(m.len()).any(|w| w == m.as_bytes())) {
                    return None;
                }
            }
            Output::Exited(status) => {
                assert!(marker.is_none(), "early exit {status:?}");
                return Some(status);
            }
        }
    }
}

fn tree(pid: u32, workspace: &str) -> Vec<OwnedHandle> {
    let snapshot = ProcessSupervisor::global().snapshot().unwrap();
    let rows: Vec<_> = snapshot.iter().filter(|row| row.root_pid == pid).collect();
    eprintln!("workspace={workspace} tree={rows:?}");
    let branch = rows.iter().find(|p| p.parent_pid == Some(pid)).unwrap().pid;
    assert!(rows.iter().any(|p| p.parent_pid == Some(branch)));
    assert_eq!(rows.len(), 3);
    rows.iter()
        .map(|row| {
            assert_eq!(row.kind, ProcessKind::Terminal);
            assert_eq!(row.workspace.as_deref(), Some(workspace));
            // SAFETY: keep a wait-only handle to each exact process. A missing
            // registry entry or reused PID alone is not proof of termination.
            unsafe {
                let handle = OpenProcess(PROCESS_SYNCHRONIZE, 0, row.pid);
                assert!(!handle.is_null());
                OwnedHandle::from_raw_handle(handle)
            }
        })
        .collect()
}

fn stopped(tree: &[OwnedHandle]) {
    for handle in tree {
        // SAFETY: the process handles remain live during each wait.
        assert_eq!(
            unsafe { WaitForSingleObject(handle.as_raw_handle(), 3000) },
            WAIT_OBJECT_0
        );
    }
}

fn settled(owner: &mut TerminalSupervisor) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while owner.occupied() != 0 {
        assert!(Instant::now() < deadline);
        std::thread::sleep(Duration::from_millis(10));
    }
    assert!(ProcessSupervisor::global().snapshot().unwrap().is_empty());
}

#[test]
fn windows_supervise() {
    let dir = tempfile::tempdir().unwrap();
    let launch = Launch {
        executable: Path::new(env!("CARGO_BIN_EXE_parity-ter-21-supervise")),
        cwd: dir.path(),
        environment: None,
        command_tail: OsStr::new(""),
    };
    let a = key(1, 1);
    let b = key(2, 1);
    let limits = Limits {
        per_workspace: 1,
        per_window: 2,
        total: 3,
        ..Limits::default()
    };
    let mut owner = TerminalSupervisor::new(limits);
    let mut timeout = TerminalSupervisor::new(Limits {
        startup: Duration::ZERO,
        ..limits
    });
    timeout.begin(session(a, "left"), &launch).unwrap();
    assert_eq!(
        timeout.wait_ready(a).unwrap_err().kind(),
        ErrorKind::TimedOut
    );
    settled(&mut timeout);
    let missing = dir.path().join("missing.exe");
    owner
        .begin(
            session(a, "left"),
            &Launch {
                executable: &missing,
                ..launch
            },
        )
        .unwrap();
    assert_eq!(owner.wait_ready(a).unwrap_err().kind(), ErrorKind::NotFound);
    settled(&mut owner);

    // Warm system enumeration and the native loader before measuring handles.
    owner.begin(session(a, "left"), &launch).unwrap();
    let pid = owner.wait_ready(a).unwrap();
    receive(&mut owner, a, Some("leaf-ready"));
    let warm = tree(pid, "left");
    owner.write(a, b"quit\r").unwrap();
    assert_eq!(receive(&mut owner, a, None), Some(Exit::Code(0)));
    stopped(&warm);
    drop(warm);
    settled(&mut owner);
    let before = handles();

    for _ in 0..4 {
        owner.begin(session(a, "left"), &launch).unwrap();
        owner.close_workspace(1, "left");
        settled(&mut owner);
    }
    owner.begin(session(a, "left"), &launch).unwrap();
    let error = owner
        .begin(session(key(1, 2), "left"), &launch)
        .unwrap_err();
    assert_eq!(error.kind(), ErrorKind::QuotaExceeded);
    assert!(error.to_string().contains("workspace"));
    assert_eq!(
        owner
            .begin(session(a, "other"), &launch)
            .unwrap_err()
            .kind(),
        ErrorKind::AlreadyExists
    );
    let extra = key(1, 2);
    owner.begin(session(extra, "other"), &launch).unwrap();
    assert!(owner
        .begin(session(key(1, 3), "third"), &launch)
        .unwrap_err()
        .to_string()
        .contains("window"));
    owner.begin(session(b, "right"), &launch).unwrap();
    assert!(owner
        .begin(session(key(3, 1), "third"), &launch)
        .unwrap_err()
        .to_string()
        .contains("host"));
    owner.cancel(extra);

    let left_pid = owner.wait_ready(a).unwrap();
    let right_pid = owner.wait_ready(b).unwrap();
    receive(&mut owner, a, Some("leaf-ready"));
    receive(&mut owner, b, Some("leaf-ready"));
    let left = tree(left_pid, "left");
    let right = tree(right_pid, "right");
    owner.write(a, b"refuse\r").unwrap();
    receive(&mut owner, a, Some("ignoring-input"));
    let now = Instant::now();
    owner.close_workspace(1, "left");
    stopped(&left);
    eprintln!("refusal closed in {:?}", now.elapsed());
    owner.write(b, b"alive\r").unwrap();
    receive(&mut owner, b, Some("reply=alive"));

    let next = SessionKey {
        generation: 2,
        request: 2,
        ..a
    };
    owner.begin(session(next, "left"), &launch).unwrap();
    let pid = owner.wait_ready(next).unwrap();
    owner.cancel(a);
    receive(&mut owner, next, Some("leaf-ready"));
    let crashed = tree(pid, "left");
    owner.write(next, b"crash\r").unwrap();
    assert_eq!(receive(&mut owner, next, None), Some(Exit::Code(23)));
    stopped(&crashed);
    owner.close_window(2);
    stopped(&right);
    settled(&mut owner);
    let closed = Instant::now();
    std::thread::sleep(Duration::from_secs(30));
    for processes in [&left, &crashed, &right] {
        stopped(processes);
    }
    drop((left, crashed, right));
    settled(&mut owner);
    let after = handles();
    eprintln!(
        "after {:?} no terminal processes, handles {before} -> {after}",
        closed.elapsed()
    );
    assert!(after <= before);
}
