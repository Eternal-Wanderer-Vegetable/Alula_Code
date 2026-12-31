#![cfg(unix)]

use editor_terminal::unix::{Launch, Output, UnixPty};
use editor_terminal::{Exit, GridSize, Session, SessionKey};
use std::ffi::OsString;
use std::fs;
use std::io::{self, ErrorKind};
use std::os::unix::ffi::OsStringExt;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

static SERIAL: Mutex<()> = Mutex::new(());

fn lock() -> std::sync::MutexGuard<'static, ()> {
    SERIAL
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn session() -> Session {
    Session::new(
        SessionKey {
            window: 7,
            terminal: 2,
            request: 4,
            generation: 1,
        },
        Some("fixture".into()),
        GridSize::new(100, 28).unwrap(),
    )
}

fn temp_dir(prefix: &str) -> (tempfile::TempDir, PathBuf) {
    let dir = tempfile::Builder::new().prefix(prefix).tempdir().unwrap();
    let cwd = dir.path().canonicalize().unwrap();
    (dir, cwd)
}

fn copy_fixture(cwd: &Path) -> PathBuf {
    let path = cwd.join("probe");
    fs::copy(env!("CARGO_BIN_EXE_parity-ter-01-contract"), &path).unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    path
}

fn args(values: &[&str]) -> Vec<OsString> {
    values.iter().map(OsString::from).collect()
}

fn env(pairs: &[(&str, &str)]) -> Vec<(OsString, OsString)> {
    pairs
        .iter()
        .map(|(key, value)| (OsString::from(key), OsString::from(value)))
        .collect()
}

fn until(pty: &mut UnixPty, marker: Option<&[u8]>) -> (Vec<u8>, Option<Exit>) {
    let deadline = Instant::now() + Duration::from_secs(20);
    let mut bytes = Vec::new();
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        assert!(
            !left.is_zero() && bytes.len() < 2 * 1024 * 1024,
            "PTY output bound exceeded waiting for {:?}: {:?}",
            marker.map(|m| String::from_utf8_lossy(m).into_owned()),
            String::from_utf8_lossy(&bytes)
        );
        match pty.recv(left).unwrap() {
            Some(Output::Bytes(chunk)) => {
                bytes.extend_from_slice(&chunk);
                if marker.is_some_and(|needle| {
                    !needle.is_empty() && bytes.windows(needle.len()).any(|window| window == needle)
                }) {
                    return (bytes, None);
                }
            }
            Some(Output::Exited(status)) => {
                assert!(
                    marker.is_none(),
                    "exited {status:?} waiting for {:?}: {:?}",
                    marker.map(|m| String::from_utf8_lossy(m).into_owned()),
                    String::from_utf8_lossy(&bytes)
                );
                return (bytes, Some(status));
            }
            None => panic!(
                "timeout waiting for {:?}: {:?}",
                marker.map(|m| String::from_utf8_lossy(m).into_owned()),
                String::from_utf8_lossy(&bytes)
            ),
        }
    }
}

fn collect(pty: &mut UnixPty, duration: Duration) -> (Vec<u8>, Option<Exit>) {
    let deadline = Instant::now() + duration;
    let mut bytes = Vec::new();
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return (bytes, None);
        }
        match pty.recv(left).unwrap() {
            Some(Output::Bytes(chunk)) => bytes.extend_from_slice(&chunk),
            Some(Output::Exited(status)) => return (bytes, Some(status)),
            None => return (bytes, None),
        }
    }
}

fn open_fds() -> usize {
    fs::read_dir("/dev/fd").unwrap().count()
}

fn assert_gone(pid: u32) {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        // SAFETY: signal 0 only probes whether this pid still exists.
        let result = unsafe { libc::kill(pid as libc::pid_t, 0) };
        if result != 0 {
            let error = io::Error::last_os_error();
            if error.raw_os_error() == Some(libc::ESRCH) {
                return;
            }
            panic!("unexpected kill(0) result for {pid}: {error}");
        }
        assert!(Instant::now() < deadline, "process {pid} is still alive");
        thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn parity_ter_01_unix_fixture_lifecycle() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 ");
    let probe = copy_fixture(&cwd);
    let env_list = env(&[
        ("ALULA_TER_SENTINEL", "alula826 中文"),
        ("TERM", "xterm-256color"),
    ]);
    let args_list: Vec<OsString> = Vec::new();
    let launch = Launch {
        executable: &probe,
        args: &args_list,
        env: &env_list,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (start, _) = until(&mut pty, Some(b"cols=100 rows=28"));
    let start = String::from_utf8_lossy(&start);
    eprintln!("start: {start:?}");
    assert!(
        start.contains("tty stdin=true stdout=true stderr=true"),
        "{start:?}"
    );
    assert!(
        start.contains(&format!("cwd={}", cwd.display())),
        "{start:?}"
    );
    assert!(start.contains("sentinel=alula826 中文"), "{start:?}");

    pty.resize(GridSize::new(112, 31).unwrap()).unwrap();
    pty.write(b":size\n").unwrap();
    let (size, _) = until(&mut pty, Some(b"cols=112 rows=31"));
    assert!(String::from_utf8_lossy(&size).contains("cols=112 rows=31"));

    pty.resize(GridSize::new(1, 1).unwrap()).unwrap();
    pty.write(b":size\n").unwrap();
    let (size, _) = until(&mut pty, Some(b"cols=1 rows=1"));
    assert!(String::from_utf8_lossy(&size).contains("cols=1 rows=1"));

    pty.resize(GridSize::new(u16::MAX, u16::MAX).unwrap())
        .unwrap();
    pty.write(b":size\n").unwrap();
    let (size, _) = until(&mut pty, Some(b"cols=65535 rows=65535"));
    assert!(String::from_utf8_lossy(&size).contains("cols=65535 rows=65535"));

    let text = "测试 826 中文";
    let bytes = text.as_bytes();
    pty.write(&bytes[..2]).unwrap();
    pty.write(&bytes[2..5]).unwrap();
    pty.write(&bytes[5..]).unwrap();
    pty.write(b"\n").unwrap();
    let marker = format!("echo={text}");
    let (echo, _) = until(&mut pty, Some(marker.as_bytes()));
    assert!(
        String::from_utf8_lossy(&echo).contains(&marker),
        "{:?}",
        String::from_utf8_lossy(&echo)
    );

    pty.write(b":exit 37\n").unwrap();
    let (tail, status) = until(&mut pty, None);
    let tail = String::from_utf8_lossy(&tail);
    eprintln!("tail: {tail:?} {status:?}");
    assert!(tail.contains("exit=37"), "{tail:?}");
    assert_eq!(status, Some(Exit::Code(37)));
    assert!(pty.session().is_closed());
    assert_eq!(
        pty.write(b"late").unwrap_err().kind(),
        ErrorKind::BrokenPipe
    );
    assert_eq!(
        pty.resize(GridSize::new(80, 24).unwrap())
            .unwrap_err()
            .kind(),
        ErrorKind::BrokenPipe
    );
    pty.shutdown().unwrap();
    pty.shutdown().unwrap();
}

#[test]
fn parity_ter_01_unix_arguments_and_environment() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 env ");
    let script = r#"printf 'ENV%s|%s|%s|%s|%s|%s\n' _ "$ALULA_TER_SENTINEL" "${ALULA_UNRELATED-unset}" "${HOME-unset}" "$0" "$1""#;
    let args_list = args(&["-c", script, "arg one 中文", "arg2"]);
    let env_list = env(&[("ALULA_TER_SENTINEL", "alula826 中文")]);
    let launch = Launch {
        executable: Path::new("/bin/sh"),
        args: &args_list,
        env: &env_list,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (output, status) = until(&mut pty, None);
    let text = String::from_utf8_lossy(&output);
    assert_eq!(
        text.trim_end_matches(['\r', '\n']),
        "ENV_|alula826 中文|unset|unset|arg one 中文|arg2"
    );
    assert_eq!(status, Some(Exit::Code(0)));

    let env_args: Vec<OsString> = Vec::new();
    let exact_env = env(&[
        ("ALULA_TER_SENTINEL", "alula826 中文"),
        ("ONLY_KEY", "value"),
    ]);
    let launch = Launch {
        executable: Path::new("/usr/bin/env"),
        args: &env_args,
        env: &exact_env,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (output, status) = until(&mut pty, None);
    let text = String::from_utf8_lossy(&output);
    let mut lines: Vec<&str> = text.lines().collect();
    lines.sort();
    assert_eq!(
        lines,
        ["ALULA_TER_SENTINEL=alula826 中文", "ONLY_KEY=value"]
    );
    assert_eq!(status, Some(Exit::Code(0)));
}

#[test]
fn parity_ter_01_unix_canonical_and_raw_modes() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 mode ");
    let base_env = env(&[
        ("PATH", "/usr/bin:/bin:/usr/sbin:/sbin"),
        ("HOME", cwd.to_str().unwrap()),
        ("TERM", "xterm-256color"),
    ]);

    let canonical_script =
        r#"printf 'CANON%s\n' _; dd bs=1 count=1 >/dev/null 2>&1; printf 'DONE%s\n' _"#;
    let canonical_args = args(&["-c", canonical_script]);
    let launch = Launch {
        executable: Path::new("/bin/sh"),
        args: &canonical_args,
        env: &base_env,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (_ready, _) = until(&mut pty, Some(b"CANON_"));
    pty.write(b"X").unwrap();
    let (echoed, status) = collect(&mut pty, Duration::from_millis(400));
    assert!(
        status.is_none(),
        "canonical program exited early: {status:?}"
    );
    assert!(
        echoed.windows(1).any(|w| w == b"X"),
        "canonical mode should echo without a newline: {:?}",
        String::from_utf8_lossy(&echoed)
    );
    assert!(
        !echoed.windows(5).any(|w| w == b"DONE_"),
        "canonical mode delivered input before the newline: {:?}",
        String::from_utf8_lossy(&echoed)
    );
    pty.write(b"\n").unwrap();
    let (done, status) = until(&mut pty, None);
    assert!(String::from_utf8_lossy(&done).contains("DONE_"));
    assert_eq!(status, Some(Exit::Code(0)));

    let raw_script = r#"stty -icanon -echo; printf 'RAW%s\n' _; dd bs=1 count=1 >/dev/null 2>&1; printf 'GOT%s\n' _"#;
    let raw_args = args(&["-c", raw_script]);
    let launch = Launch {
        executable: Path::new("/bin/sh"),
        args: &raw_args,
        env: &base_env,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (_ready, _) = until(&mut pty, Some(b"RAW_"));
    pty.write(b"Z").unwrap();
    let (tail, status) = until(&mut pty, None);
    let text = String::from_utf8_lossy(&tail);
    assert!(text.contains("GOT_"), "{text:?}");
    assert!(
        !tail.contains(&b'Z'),
        "raw -echo mode echoed input: {text:?}"
    );
    assert_eq!(status, Some(Exit::Code(0)));
}

#[test]
fn parity_ter_01_unix_interrupt_keeps_shell_interactive() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 shell ");
    let env_list = env(&[
        ("PATH", "/usr/bin:/bin:/usr/sbin:/sbin"),
        ("HOME", cwd.to_str().unwrap()),
        ("TERM", "xterm-256color"),
        ("PS1", "ALULA> "),
    ]);
    let args_list = args(&["-i"]);
    let launch = Launch {
        executable: Path::new("/bin/sh"),
        args: &args_list,
        env: &env_list,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    pty.write(b"printf 'READY%s\\n' _\n").unwrap();
    let (ready, _) = until(&mut pty, Some(b"READY_"));
    eprintln!("ready: {:?}", String::from_utf8_lossy(&ready));
    pty.write(b"sh -c 'printf \"START%s\" _; exec sleep 30'\n")
        .unwrap();
    let (started, _) = until(&mut pty, Some(b"START_"));
    eprintln!("started: {:?}", String::from_utf8_lossy(&started));
    pty.write(b"\x03").unwrap();
    pty.write(b"printf 'ALIVE%s\\n' _\n").unwrap();
    let (alive, _) = until(&mut pty, Some(b"ALIVE_"));
    eprintln!("alive: {:?}", String::from_utf8_lossy(&alive));
    pty.write(b"exit 23\n").unwrap();
    let (tail, status) = until(&mut pty, None);
    assert_eq!(
        status,
        Some(Exit::Code(23)),
        "tail={:?}",
        String::from_utf8_lossy(&tail)
    );
}

#[test]
fn parity_ter_01_unix_shutdown_signals_and_reaps() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 shutdown ");
    let env_list = env(&[("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")]);
    let args_list = args(&["-c", "printf 'RUN%s\\n' _; sleep 30"]);
    let launch = Launch {
        executable: Path::new("/bin/sh"),
        args: &args_list,
        env: &env_list,
        cwd: &cwd,
    };
    let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
    let (_running, _) = until(&mut pty, Some(b"RUN_"));
    pty.shutdown().unwrap();
    let (tail, status) = until(&mut pty, None);
    assert_eq!(
        status,
        Some(Exit::Signal(libc::SIGHUP)),
        "tail={:?}",
        String::from_utf8_lossy(&tail)
    );
    assert!(pty.session().is_closed());
    assert_eq!(
        pty.write(b"late").unwrap_err().kind(),
        ErrorKind::BrokenPipe
    );
    assert_eq!(
        pty.resize(GridSize::new(80, 24).unwrap())
            .unwrap_err()
            .kind(),
        ErrorKind::BrokenPipe
    );
    pty.shutdown().unwrap();
}

#[test]
fn parity_ter_01_unix_failures_cancel_and_fds() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 failure ");
    let sh = Path::new("/bin/sh");
    let good_env = env(&[("PATH", "/usr/bin:/bin")]);
    let true_args = args(&["-c", "exit 0"]);
    let true_args = true_args.as_slice();
    {
        let launch = Launch {
            executable: sh,
            args: true_args,
            env: &good_env,
            cwd: &cwd,
        };
        let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        let (_output, status) = until(&mut pty, None);
        assert_eq!(status, Some(Exit::Code(0)));
    }
    let before = open_fds();

    let missing = cwd.join("missing-program");
    let missing_cwd = cwd.join("missing-dir");
    let not_exec = cwd.join("plain.txt");
    fs::write(&not_exec, b"plain").unwrap();
    let empty_args: &[OsString] = &[];
    let bad_arg: &[OsString] = &[OsString::from_vec(b"bad\0arg".to_vec())];
    let bad_key: &[(OsString, OsString)] = &[(OsString::from("BAD=KEY"), OsString::from("value"))];
    let bad_value: &[(OsString, OsString)] = &[(
        OsString::from("KEY"),
        OsString::from_vec(b"bad\0value".to_vec()),
    )];
    let good_env = good_env.as_slice();

    for _ in 0..3 {
        for (executable, args_list, env_list, launch_cwd, expected) in [
            (
                missing.as_path(),
                empty_args,
                good_env,
                cwd.as_path(),
                ErrorKind::NotFound,
            ),
            (
                sh,
                true_args,
                good_env,
                missing_cwd.as_path(),
                ErrorKind::NotFound,
            ),
            (
                not_exec.as_path(),
                empty_args,
                good_env,
                cwd.as_path(),
                ErrorKind::PermissionDenied,
            ),
            (
                Path::new("sh"),
                true_args,
                good_env,
                cwd.as_path(),
                ErrorKind::InvalidInput,
            ),
            (
                sh,
                true_args,
                good_env,
                Path::new("relative"),
                ErrorKind::InvalidInput,
            ),
            (
                sh,
                bad_arg,
                good_env,
                cwd.as_path(),
                ErrorKind::InvalidInput,
            ),
            (
                sh,
                true_args,
                bad_key,
                cwd.as_path(),
                ErrorKind::InvalidInput,
            ),
            (
                sh,
                true_args,
                bad_value,
                cwd.as_path(),
                ErrorKind::InvalidInput,
            ),
        ] {
            let launch = Launch {
                executable,
                args: args_list,
                env: env_list,
                cwd: launch_cwd,
            };
            let error = UnixPty::spawn(session(), &launch, || false)
                .err()
                .unwrap_or_else(|| panic!("unexpected launch for {}", executable.display()));
            assert_eq!(
                error.kind(),
                expected,
                "program={} cwd={}",
                executable.display(),
                launch_cwd.display()
            );
        }

        for stop in 1..=4 {
            let mut checks = 0;
            let launch = Launch {
                executable: sh,
                args: true_args,
                env: good_env,
                cwd: &cwd,
            };
            let error = UnixPty::spawn(session(), &launch, || {
                checks += 1;
                checks == stop
            })
            .err()
            .unwrap_or_else(|| panic!("cancel checkpoint {stop} did not stop launch"));
            assert_eq!(error.kind(), ErrorKind::Interrupted);
            assert_eq!(checks, stop);
        }
    }
    let after = open_fds();
    assert_eq!(after, before, "fd leak after failures and cancellations");
}

#[test]
fn parity_ter_01_unix_exit_tail_race() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 tail ");
    let env_list = env(&[("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")]);
    let args_list = args(&["-c", "printf 'tail%s\\n' 826"]);
    for _ in 0..8 {
        let launch = Launch {
            executable: Path::new("/bin/sh"),
            args: &args_list,
            env: &env_list,
            cwd: &cwd,
        };
        let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        thread::sleep(Duration::from_millis(25));
        let (tail, status) = until(&mut pty, None);
        let tail = String::from_utf8_lossy(&tail);
        assert!(tail.contains("tail826"), "{tail:?}");
        assert_eq!(status, Some(Exit::Code(0)));
    }
}

#[test]
fn parity_ter_01_unix_drop_reclaims_fds_and_children() {
    let _guard = lock();
    let (_dir, cwd) = temp_dir("终端 826 drop ");
    let sh = Path::new("/bin/sh");
    let base_env = env(&[
        ("PATH", "/usr/bin:/bin:/usr/sbin:/sbin"),
        ("HOME", cwd.to_str().unwrap()),
        ("TERM", "xterm-256color"),
        ("PS1", "ALULA> "),
    ]);
    let control_args = args(&["-c", "exit 0"]);
    {
        let launch = Launch {
            executable: sh,
            args: &control_args,
            env: &base_env,
            cwd: &cwd,
        };
        let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        let (_output, _) = until(&mut pty, None);
    }
    let before = open_fds();

    let sleep_args = args(&["-c", "sleep 30"]);
    for _ in 0..4 {
        let launch = Launch {
            executable: sh,
            args: &sleep_args,
            env: &base_env,
            cwd: &cwd,
        };
        let pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        let pid = pty.pid();
        drop(pty);
        assert_gone(pid);
    }

    let busy_args = args(&["-c", "while :; do printf 'lots-of-output-826\\n'; done"]);
    for _ in 0..2 {
        let launch = Launch {
            executable: sh,
            args: &busy_args,
            env: &base_env,
            cwd: &cwd,
        };
        let pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        let pid = pty.pid();
        thread::sleep(Duration::from_millis(150));
        drop(pty);
        assert_gone(pid);
    }

    let interactive_args = args(&["-i"]);
    for _ in 0..2 {
        let launch = Launch {
            executable: sh,
            args: &interactive_args,
            env: &base_env,
            cwd: &cwd,
        };
        let mut pty = UnixPty::spawn(session(), &launch, || false).unwrap();
        let root_pid = pty.pid();
        pty.write(b"printf 'READY%s\\n' _\n").unwrap();
        let (_ready, _) = until(&mut pty, Some(b"READY_"));
        pty.write(
            b"sh -c 'printf \"%s\\n\" \"$$\" > fg.pid; printf \"FG%s\\n\" _; exec sleep 30'\n",
        )
        .unwrap();
        let (_started, _) = until(&mut pty, Some(b"FG_"));
        let pid_file = cwd.join("fg.pid");
        let deadline = Instant::now() + Duration::from_secs(5);
        let foreground_pid = loop {
            if let Ok(text) = fs::read_to_string(&pid_file) {
                if let Ok(pid) = text.trim().parse::<u32>() {
                    break pid;
                }
            }
            assert!(
                Instant::now() < deadline,
                "foreground pid file was not written"
            );
            thread::sleep(Duration::from_millis(10));
        };
        drop(pty);
        assert_gone(root_pid);
        assert_gone(foreground_pid);
        let _ = fs::remove_file(&pid_file);
    }

    let after = open_fds();
    assert_eq!(after, before, "fd leak after dropping PTY sessions");
}
