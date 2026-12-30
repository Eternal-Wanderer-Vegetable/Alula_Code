use editor_terminal::{
    vt::{Color, Modes, MouseEncoding, MouseTracking, Terminal},
    GridSize,
};
use serde_json::{json, Value};

fn size(cols: u16, rows: u16) -> GridSize {
    GridSize::new(cols, rows).unwrap()
}

fn modes(m: Modes) -> Value {
    json!({
        "applicationCursorKeysMode":m.application_cursor,
        "applicationKeypadMode":m.application_keypad,
        "bracketedPasteMode":m.bracketed_paste,
        "insertMode":m.insert,
        "mouseTrackingMode":match m.mouse {
            MouseTracking::Off=>"none",
            MouseTracking::X10=>"x10",
            MouseTracking::Vt200=>"vt200",
            MouseTracking::Drag=>"drag",
            MouseTracking::Any=>"any",
        },
        "originMode":m.origin,
        "reverseWraparoundMode":m.reverse_wrap,
        "sendFocusMode":m.focus,
        "showCursor":m.cursor_visible,
        "wraparoundMode":m.wrap,
    })
}

#[test]
fn compare_each_transition_to_pinned_xterm() {
    let fixtures: Vec<Value> =
        serde_json::from_str(include_str!("fixtures/parity-ter-02-modes.json")).unwrap();
    assert_eq!(
        fixtures
            .iter()
            .map(|v| v["frames"].as_array().unwrap().len())
            .sum::<usize>(),
        60
    );
    for case in fixtures {
        let name = case["name"].as_str().unwrap();
        for step in [1, 3, 7, 1024 * 1024] {
            let mut terminal = Terminal::new(size(
                case["cols"].as_u64().unwrap() as u16,
                case["rows"].as_u64().unwrap() as u16,
            ))
            .unwrap();
            for (n, frame) in case["frames"].as_array().unwrap().iter().enumerate() {
                let action = &frame["action"];
                if let Some(input) = action.as_str() {
                    for chunk in input.as_bytes().chunks(step) {
                        terminal.feed(chunk);
                    }
                } else {
                    terminal
                        .resize(size(
                            action[0].as_u64().unwrap() as u16,
                            action[1].as_u64().unwrap() as u16,
                        ))
                        .unwrap();
                }
                let screen = terminal.screen();
                assert_eq!(
                    json!(screen.cursor()),
                    frame["cursor"],
                    "{name} step {step} frame {n}"
                );
                assert_eq!(
                    screen.alternate(),
                    frame["type"] == "alternate",
                    "{name} frame {n}"
                );
                for (key, value) in modes(screen.modes()).as_object().unwrap() {
                    assert_eq!(*value, frame["modes"][key], "{name} frame {n}: {key}");
                }
                assert_eq!(screen.rows(), frame["lines"].as_array().unwrap().len());
                for row in 0..screen.rows() {
                    let line = screen.line(row).unwrap();
                    let cells: String = line
                        .cells()
                        .iter()
                        .map(|c| c.character.unwrap_or('\0'))
                        .collect();
                    assert_eq!(
                        json!([line.wrapped(), cells]),
                        frame["lines"][row],
                        "{name} frame {n} row {row}"
                    );
                }
            }
        }
        eprintln!("matched {name}");
    }
}

#[test]
fn interrupted_fullscreen_restores_primary_and_discards_modes() {
    let mut term = Terminal::new(size(8, 4)).unwrap();
    term.feed(b"main\x1b[2;3r\x1b[2;2H\x1b[?1049h\x1b[Halt\x1b[?1049h\x1b[?1;1003;1006;1004;2004h\x1b=\x1b[4h");
    assert!(term.screen().alternate());
    assert_eq!(term.screen().modes().mouse_encoding, MouseEncoding::Sgr);
    term.feed(b"\x1b[?1016h");
    assert_eq!(
        term.screen().modes().mouse_encoding,
        MouseEncoding::SgrPixels
    );
    term.feed(b"\x1b[?1016l");
    assert_eq!(term.screen().modes().mouse_encoding, MouseEncoding::Default);
    assert!(term.resize(size(65535, 65535)).is_err());
    assert_eq!(term.screen().cursor(), (3, 0));
    term.feed(b"\x1b[?104");
    term.finish();
    assert!(!term.screen().alternate());
    assert_eq!(term.screen().cursor(), (1, 1));
    assert_eq!(term.screen().margins(), (0, 3));
    assert_eq!(term.screen().modes(), Modes::default());
    assert_eq!(
        term.screen().line(0).unwrap().cells()[0].character,
        Some('m')
    );
    term.feed(b"Z");
    assert_eq!(
        term.screen().line(1).unwrap().cells()[1].character,
        Some('Z')
    );
}

#[test]
fn saved_rendition_and_bounded_repeated_switches() {
    let mut term = Terminal::new(size(128, 128)).unwrap();
    term.feed(b"\x1b[1;32mA");
    for _ in 0..1000 {
        term.feed(b"\x1b[?1049h\x1b[H\x1b[31malternate\x1b[?1049l");
        assert_eq!(term.screen().cursor(), (1, 0));
        assert!(!term.screen().alternate());
    }
    term.feed(b"B");
    let style = term.screen().line(0).unwrap().cells()[1].style;
    assert!(style.bold);
    assert_eq!(style.foreground, Color::Indexed(2));
    term.resize(size(1, 1)).unwrap();
    term.feed(b"\x1b[?1049h\x1b[999S\x1b[999T\x1b[999M\x1b[999L\x1b[?1049l");
    assert_eq!(term.screen().cursor(), (0, 0));
}
