use editor_terminal::{
    vt::{ShellProtocol, Terminal},
    GridSize,
};

fn session_token() -> String {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).unwrap();
    format!("{:032x}", u128::from_le_bytes(bytes))
}

fn term(nonce: Option<&str>) -> Terminal {
    let mut t = Terminal::new(GridSize::new(40, 4).unwrap()).unwrap();
    if let Some(value) = nonce {
        t.set_shell_nonce(value.into());
    }
    t
}

fn osc(t: &mut Terminal, s: &str) {
    t.feed(format!("\x1b]{s}\x07").as_bytes());
}

#[test]
fn split_every_byte_two_sessions_and_restart() {
    let first = session_token();
    let second = session_token();
    let mut a = term(Some(&first));
    let mut b = term(Some(&second));
    let stream = format!(
        "\u{feff}👩🏾‍💻e\u{301}\r\n\x1b]133;A\x07\x1b]633;A\x1b\\\x1b]633;B\x07\
         \x1b]633;P;Cwd=/中\\x3b🦊;{first}\x07\x1b]633;E;echo\\x20中;{second}\x1b\\"
    );
    for byte in stream.as_bytes().chunks(1) {
        a.feed(byte);
        b.feed(byte);
    }
    let mut whole = term(Some(&first));
    whole.feed(stream.as_bytes());
    assert_eq!(whole.shell_capabilities(), a.shell_capabilities());
    assert_eq!(a.shell_capabilities().protocol, ShellProtocol::VsCode);
    assert!(a.shell_capabilities().commands);
    assert_eq!(a.shell_capabilities().cwd, Some(true));
    assert_eq!(b.shell_capabilities().cwd, Some(false));
    assert_eq!(a.shell_capabilities().command_line, Some(false));
    assert_eq!(b.shell_capabilities().command_line, Some(true));
    for t in [&mut a, &mut b] {
        assert_eq!(t.recovery().faults, 0);
        assert!(t.take_replies().is_empty());
        let debug = format!("{:?}", t.osc());
        assert!(!debug.contains(&first) && !debug.contains(&second) && !debug.contains("echo"));
        assert_eq!(t.screen().cursor(), (0, 1));
    }
    let mut restarted = term(Some(&second));
    assert_eq!(restarted.shell_capabilities(), Default::default());
    osc(&mut restarted, &format!("633;P;Cwd=/;{first}"));
    assert_eq!(restarted.shell_capabilities().cwd, Some(false));
}

#[test]
fn compatible_manual_and_duplicate_handshake() {
    for code in [133, 633] {
        for marker in ["A", "B", "C", "D;0"] {
            let mut isolated = term(None);
            osc(&mut isolated, &format!("{code};{marker}"));
            assert!(isolated.shell_capabilities().commands);
        }
    }
    let mut mixed = term(Some(&session_token()));
    osc(&mut mixed, "633;P;IsWindows=True");
    assert!(!mixed.shell_capabilities().commands);
    osc(&mut mixed, "133;B");
    assert!(mixed.shell_capabilities().commands);
    assert_eq!(mixed.shell_capabilities().protocol, ShellProtocol::VsCode);
    osc(&mut mixed, "633;E;echo");
    assert_eq!(mixed.shell_capabilities().command_line, Some(false));
    let mut t = term(None);
    for input in [
        "633;Unknown",
        "633;P",
        "7;https://host/p",
        "133;Q",
        "633;EnvJson;[]",
        "633;EnvSingleEnd",
    ] {
        osc(&mut t, input);
        assert_eq!(t.shell_capabilities(), Default::default());
    }
    osc(&mut t, "133;B");
    assert_eq!(t.shell_capabilities().protocol, ShellProtocol::FinalTerm);
    osc(&mut t, "633;P;HasRichCommandDetection=True");
    let rich = t.shell_capabilities();
    assert!(rich.rich && rich.commands);
    osc(&mut t, "633;P;HasRichCommandDetection=True");
    osc(&mut t, "133;D;0");
    assert_eq!(t.shell_capabilities(), rich);
    osc(&mut t, "633;P;HasRichCommandDetection=False");
    assert!(!t.shell_capabilities().rich);
    osc(&mut t, "633;E;echo;");
    assert_eq!(t.shell_capabilities().command_line, Some(false));
    osc(&mut t, "633;A");
    assert_eq!(t.shell_capabilities().command_line, None);
    osc(&mut t, "1337;SetMark");
    assert!(t.shell_capabilities().marks);
}

#[test]
fn downgrade_only_the_field_received() {
    for path in [
        "7;file://host/x",
        "1337;CurrentDir=/x",
        "9;9;C:\\x",
        "633;P;Cwd=/x",
        "633;P;Cwd=/x;bad",
    ] {
        let valid = session_token();
        let mut t = term(Some(&valid));
        osc(&mut t, &format!("633;E;x;{valid}"));
        osc(&mut t, &format!("633;P;Cwd=/y;{valid}"));
        osc(&mut t, path);
        assert_eq!(t.shell_capabilities().cwd, Some(false));
        assert_eq!(t.shell_capabilities().command_line, Some(true));
        osc(&mut t, &format!("633;E;x;{valid};extra"));
        assert_eq!(t.shell_capabilities().command_line, Some(false));
    }
}

#[test]
fn environment_batches_require_continuous_authentication() {
    let valid = session_token();
    let other = session_token();
    let mut t = term(Some(&valid));
    osc(
        &mut t,
        &format!(r#"633;EnvJson;{{"PATH":"a\x3bb"}};{valid}"#),
    );
    assert_eq!(t.shell_capabilities().environment, Some(true));
    for (clear, token, expected) in [(1, &other, false), (0, &valid, false), (1, &valid, true)] {
        osc(&mut t, &format!("633;EnvSingleStart;{clear};{valid};"));
        osc(&mut t, &format!("633;EnvSingleEntry;PATH;a;{token}"));
        osc(&mut t, "633;P;IsWindows=True");
        osc(&mut t, &format!("633;EnvSingleDelete;HOME;;{valid}"));
        osc(&mut t, &format!("633;EnvSingleEnd;{valid};"));
        assert_eq!(t.shell_capabilities().environment, Some(expected));
    }
    osc(&mut t, &format!("633;EnvJson;{{}};{other}"));
    assert_eq!(t.shell_capabilities().environment, Some(false));
    osc(&mut t, &format!("633;EnvSingleStart;1;{valid}"));
    osc(
        &mut t,
        &format!("633;EnvSingleEntry;PATH;{};{valid}", "x".repeat(4096)),
    );
    osc(&mut t, &format!("633;EnvSingleEnd;{valid}"));
    assert_eq!(t.shell_capabilities().environment, Some(false));
    assert_eq!(t.recovery().faults, 1);
}
