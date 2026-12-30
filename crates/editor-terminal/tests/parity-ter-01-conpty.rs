#![cfg(windows)]

use editor_terminal::conpty::{ConPty, Launch, Output};
use editor_terminal::{Exit, GridSize, Session, SessionKey};
use std::ffi::OsStr;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
use windows_sys::Win32::System::Threading::{GetCurrentProcess, GetProcessHandleCount};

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

fn launch<'a>(exe: &'a Path, args: &'a str, cwd: &'a Path) -> Launch<'a> {
    Launch {
        executable: exe,
        environment: None,
        command_tail: OsStr::new(args),
        cwd,
    }
}

fn handles() -> u32 {
    let mut count = 0;
    // SAFETY: the current-process pseudo handle is valid and count is writable.
    assert_ne!(
        unsafe { GetProcessHandleCount(GetCurrentProcess(), &mut count) },
        0
    );
    count
}

fn until(pty: &mut ConPty, marker: Option<&str>) -> (String, Option<Exit>) {
    let deadline = Instant::now() + Duration::from_secs(20);
    let mut bytes = Vec::new();
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        assert!(
            !left.is_zero() && bytes.len() < 1024 * 1024,
            "PTY output bound exceeded"
        );
        match pty.recv(left).unwrap() {
            Some(Output::Bytes(chunk)) => {
                bytes.extend(chunk);
                if marker.is_some_and(|s| bytes.windows(s.len()).any(|w| w == s.as_bytes())) {
                    return (String::from_utf8_lossy(&bytes).into_owned(), None);
                }
            }
            Some(Output::Exited(status)) => {
                assert!(
                    marker.is_none(),
                    "exited {status:?} waiting for {marker:?}: {:?}",
                    String::from_utf8_lossy(&bytes)
                );
                return (String::from_utf8_lossy(&bytes).into_owned(), Some(status));
            }
            None => panic!(
                "timeout waiting for {marker:?}: {:?}",
                String::from_utf8_lossy(&bytes)
            ),
        }
    }
}

fn exercise(launch: &Launch<'_>) {
    let mut pty = ConPty::spawn(session(), launch, || false).unwrap();
    let (start, _) = until(&mut pty, Some("cols=100 rows=28"));
    eprintln!("{:?} pid={} {start:?}", launch.executable, pty.pid());
    assert!(start.contains("tty stdin=true stdout=true stderr=true"));
    assert!(start.contains("终端 827"));
    assert!(start.contains("sentinel=alula827"));
    assert_eq!(
        pty.resize(GridSize::new(32768, 20).unwrap())
            .unwrap_err()
            .kind(),
        ErrorKind::InvalidInput
    );
    pty.resize(GridSize::new(112, 31).unwrap()).unwrap();
    pty.write(b":size\r").unwrap();
    let (size, _) = until(&mut pty, Some("cols=112 rows=31"));
    assert!(size.contains("cols=112 rows=31"));
    pty.write("测试 827\r".as_bytes()).unwrap();
    let (echo, _) = until(&mut pty, Some("echo=测试 827"));
    eprintln!("{echo:?}");
    pty.write(b":exit 37\r").unwrap();
    let (tail, status) = until(&mut pty, None);
    eprintln!("{tail:?} {status:?}");
    assert!(tail.contains("exit=37"));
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
fn windows_conpty_lifecycle() {
    assert!(ConPty::supported());
    let dir = tempfile::Builder::new()
        .prefix("终端 827 ")
        .tempdir()
        .unwrap();
    let cwd = dir.path();
    std::fs::copy(
        env!("CARGO_BIN_EXE_parity-ter-01-contract"),
        cwd.join("probe.exe"),
    )
    .unwrap();
    let system = PathBuf::from(std::env::var_os("SystemRoot").unwrap()).join("System32");
    let cmd = system.join("cmd.exe");
    let ps = system.join(r"WindowsPowerShell\v1.0\powershell.exe");
    let cmd_launch = launch(
        &cmd,
        r"/d /q /c set ALULA_TER_SENTINEL=alula827&& .\probe.exe",
        cwd,
    );
    exercise(&cmd_launch);
    exercise(&launch(
        &ps,
        r#"-NoLogo -NoProfile -NonInteractive -Command "$env:ALULA_TER_SENTINEL='alula827'; & .\probe.exe; exit $LASTEXITCODE""#,
        cwd,
    ));

    let mut shell = ConPty::spawn(
        session(),
        &launch(&cmd, r"/d /q /k .\probe.exe", cwd),
        || false,
    )
    .unwrap();
    until(&mut shell, Some("rows=28"));
    shell.write(b"CHECK_BEFORE\r").unwrap();
    until(&mut shell, Some("echo=CHECK_BEFORE"));
    shell.write(b"\x03").unwrap();
    until(&mut shell, Some(">"));
    shell.write(b"echo ALULA_%OS%\r").unwrap();
    until(&mut shell, Some("ALULA_Windows_NT"));
    shell.write(b"exit 9\r").unwrap();
    assert_eq!(until(&mut shell, None).1, Some(Exit::Code(9)));
    drop(shell);

    let mut ps_shell = ConPty::spawn(session(), &launch(&ps,
        r#"-NoLogo -NoProfile -NoExit -Command "function prompt { 'ALULA_READY>' }; & .\probe.exe""#,cwd), ||false).unwrap();
    until(&mut ps_shell, Some("rows=28"));
    ps_shell.write(b"\x03").unwrap();
    until(&mut ps_shell, Some("ALULA_READY>"));
    ps_shell.write(b"exit 17\r").unwrap();
    assert_eq!(until(&mut ps_shell, None).1, Some(Exit::Code(17)));
    drop(ps_shell);

    let missing = cwd.join("missing.exe");
    eprintln!("pre-control {}", handles());
    assert!(std::process::Command::new(&missing).spawn().is_err());
    eprintln!("post-control {}", handles());
    // Use a non-PTY missing-program control above. Some Windows hosts
    // allocate persistent handles on the first failed process creation.
    let before = handles();

    for stop in 1..=4 {
        let mut n = 0;
        let err = ConPty::spawn(session(), &cmd_launch, || {
            n += 1;
            n == stop
        })
        .err()
        .unwrap();
        assert_eq!(err.kind(), ErrorKind::Interrupted);
    }
    for _ in 0..3 {
        for bad in [
            launch(&missing, "", cwd),
            launch(&cmd, "", &missing),
            launch(&cmd, "bad\0tail", cwd),
        ] {
            assert!(ConPty::spawn(session(), &bad, || false).is_err());
        }
    }
    for _ in 0..12 {
        let mut pty = ConPty::spawn(session(), &launch(&cmd, "/d /c echo tail827", cwd), || {
            false
        })
        .unwrap();
        std::thread::sleep(Duration::from_millis(75));
        let (text, status) = until(&mut pty, None);
        assert!(text.contains("tail827"), "{text:?}");
        assert_eq!(status, Some(Exit::Code(0)));
        drop(pty);
    }

    let busy = ConPty::spawn(
        session(),
        &launch(
            &cmd,
            r"/d /q /c for /L %i in (1,1,50000) do @echo lots-of-output-%i",
            cwd,
        ),
        || false,
    )
    .unwrap();
    std::thread::sleep(Duration::from_millis(400));
    drop(busy);
    let after = handles();
    eprintln!("handles before={before} after={after}");
    assert!(after <= before, "handle growth {before} -> {after}");
}
