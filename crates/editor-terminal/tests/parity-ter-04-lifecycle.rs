#![cfg(windows)]

use editor_terminal::conpty::{ConPty, Launch};
use editor_terminal::{GridSize, Session, SessionKey};
use std::ffi::OsStr;
use std::path::PathBuf;
use std::time::{Duration, Instant};

#[test]
fn idle_child_and_idle_again_are_scoped_to_one_job() {
    let root = PathBuf::from(std::env::var_os("SystemRoot").unwrap()).join("System32");
    let exe = root.join("cmd.exe");
    let start = |id| {
        ConPty::spawn(
            Session::new(
                SessionKey {
                    window: 841,
                    terminal: id,
                    request: id,
                    generation: 1,
                },
                Some("fixture".into()),
                GridSize::new(80, 20).unwrap(),
            ),
            &Launch {
                executable: &exe,
                cwd: &root,
                command_tail: OsStr::new("/d /q /k"),
                environment: None,
            },
            || false,
        )
        .unwrap()
    };
    let mut shell = start(1);
    let other = start(2);
    let wait = |shell: &ConPty, expected| {
        let deadline = Instant::now() + Duration::from_secs(10);
        while shell.has_child_processes().unwrap() != expected {
            assert!(
                Instant::now() < deadline,
                "child state did not become {expected}"
            );
            std::thread::sleep(Duration::from_millis(20));
        }
        assert!(!other.has_child_processes().unwrap());
    };
    wait(&shell, false);
    shell.write(b"cmd.exe /d /q /k\r").unwrap();
    wait(&shell, true);
    let deadline = Instant::now() + Duration::from_secs(5);
    while shell.single_child_name().is_none() {
        assert!(Instant::now() < deadline);
        std::thread::sleep(Duration::from_millis(20));
    }
    assert!(shell
        .single_child_name()
        .unwrap()
        .eq_ignore_ascii_case("cmd"));
    assert_eq!(other.single_child_name(), None);
    shell.write(b"exit 0\r").unwrap();
    wait(&shell, false);
}
