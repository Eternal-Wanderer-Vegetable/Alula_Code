use editor_terminal::{
    vt::{Fault, Terminal, MAX_CELLS, MAX_CSI_BYTES, MAX_ROWS},
    GridSize,
};
use serde_json::{json, Value};

fn replay(size: GridSize, bytes: &[u8], seed: u32) -> Terminal {
    let mut terminal = Terminal::new(size).unwrap();
    let mut state = seed;
    let mut offset = 0;
    while offset < bytes.len() {
        state = state.wrapping_mul(1664525).wrapping_add(1013904223);
        let len = match seed {
            0 => bytes.len(),
            1 => 1,
            _ => 1 + ((state >> 16) % 11) as usize,
        };
        let end = (offset + len).min(bytes.len());
        terminal.feed(&bytes[offset..end]);
        offset = end;
    }
    terminal.finish();
    assert_eq!(terminal.recovery().consumed, bytes.len() as u64);
    terminal
}

#[test]
fn recorded_headless_screens() {
    let cases: Vec<Value> =
        serde_json::from_str(include_str!("fixtures/parity-ter-02-vt.json")).unwrap();
    assert!(cases.iter().any(|c| c["name"] == "conpty"));
    for case in cases {
        let hex = case["hex"].as_str().unwrap();
        let bytes: Vec<_> = (0..hex.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
            .collect();
        let cols = case["cols"].as_u64().unwrap() as u16;
        let rows = case["rows"].as_u64().unwrap() as u16;
        let size = GridSize::new(cols, rows).unwrap();
        let full = replay(size, &bytes, 0);
        let screen = full.screen();
        assert_eq!(screen.cols(), cols as usize);
        assert_eq!(screen.rows(), rows as usize);
        assert_eq!(json!(screen.cursor()), case["cursor"], "{case}");
        for row in 0..screen.rows() {
            let line = screen.line(row).unwrap();
            let text: String = line
                .cells()
                .iter()
                .map(|cell| cell.character.unwrap_or('\0'))
                .collect();
            assert_eq!(
                json!([line.wrapped(), text]),
                case["lines"][row],
                "{case}, row {row}"
            );
        }
        for seed in 1..=65 {
            let split = replay(size, &bytes, seed);
            assert_eq!(split.screen(), screen, "{case}, seed {seed}");
            assert_eq!(split.recovery(), full.recovery(), "{case}, seed {seed}");
        }
        eprintln!(
            "{} {} bytes {:?}",
            case["name"],
            bytes.len(),
            full.recovery()
        );
    }
}

#[test]
fn interrupted_and_invalid_sequences_resynchronize() {
    let size = GridSize::new(4, 2).unwrap();
    for (input, offset, fault) in [
        (&b"a\x1b[12"[..], 5, Fault::Incomplete),
        (b"a\xf0\x9f", 3, Fault::Incomplete),
        (b"a\x1b]0;unterminated", 17, Fault::Incomplete),
        (b"a\x1b[4\x1a", 5, Fault::Interrupted),
        (b"a\xff", 2, Fault::InvalidUtf8),
        (b"a\xc2\x1b[1G\x1b[C", 2, Fault::InvalidUtf8),
    ] {
        for seed in 0..12 {
            let mut terminal = replay(size, input, seed);
            terminal.finish();
            assert_eq!(terminal.recovery().last, Some((offset, fault)));
            assert_eq!(terminal.recovery().faults, 1);
            terminal.feed(b"b");
            assert_eq!(
                terminal.screen().line(0).unwrap().cells()[1].character,
                Some('b')
            );
        }
    }
}

#[test]
fn bounded_parameters_and_grid() {
    assert!(Terminal::new(GridSize::new(65535, 65535).unwrap()).is_err());
    assert!(Terminal::new(GridSize::new(1, MAX_ROWS as u16 + 1).unwrap()).is_err());
    let mut terminal =
        Terminal::new(GridSize::new(128, (MAX_CELLS / 128) as u16).unwrap()).unwrap();
    terminal.feed(b"x\x1b[");
    // 16 MiB with no final byte. The parser only keeps a discard state.
    for _ in 0..2048 {
        terminal.feed(&[b'9'; 8192]);
    }
    terminal.feed(b"D!");
    assert_eq!(
        terminal.recovery().last,
        Some((4 + MAX_CSI_BYTES as u64, Fault::OverlongCsi))
    );
    assert_eq!(terminal.recovery().faults, 1);
    assert_eq!(
        terminal.screen().line(0).unwrap().cells()[1].character,
        Some('!')
    );
    terminal.feed(b"\x1b[");
    terminal.feed(&[b'9'; MAX_CSI_BYTES]);
    terminal.feed(b"H?");
    assert_eq!(terminal.screen().cursor(), (1, MAX_ROWS - 1));
    terminal.feed(b"\x1bcOK");
    assert_eq!(terminal.screen().cursor(), (2, 0));
    assert_eq!(
        terminal.screen().line(MAX_ROWS - 1).unwrap().cells()[0].character,
        None
    );
    let tiny = replay(GridSize::new(1, 1).unwrap(), b"abc\x1bMZ", 1);
    assert_eq!(
        tiny.screen().line(0).unwrap().cells()[0].character,
        Some('Z')
    );
}
