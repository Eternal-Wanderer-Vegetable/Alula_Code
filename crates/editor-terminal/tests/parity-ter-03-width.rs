use editor_terminal::{
    vt::{Cell, Fault, Line, Terminal, MAX_SUFFIX_BYTES},
    GridSize,
};
use serde_json::{json, Value};

fn check(line: &Line) {
    let cells = line.cells();
    let map = line.text_map();
    let utf16: Vec<_> = map.text().encode_utf16().collect();
    for (x, c) in cells.iter().enumerate() {
        match c.width() {
            0 => {
                assert!(x > 0);
                assert_eq!(cells[x - 1].width(), 2);
                assert_eq!(c.chars().count(), 0);
            }
            2 => assert_eq!(cells[x + 1].width(), 0),
            1 => {}
            _ => panic!("invalid width"),
        }
        let hit = map.at_column(x).unwrap();
        assert!(hit.columns.contains(&x));
        assert_eq!(map.at_utf16(hit.utf16.start), Some(hit));
    }
    for i in 0..utf16.len() {
        let hit = map.at_utf16(i).unwrap();
        assert!(hit.utf16.contains(&i));
        assert_eq!(map.at_column(hit.columns.start), Some(hit));
    }
    for hit in map.hits() {
        let decoded = String::from_utf16(&utf16[hit.utf16.clone()]).unwrap();
        assert_eq!(decoded, map.text()[hit.bytes.clone()]);
    }
    assert_eq!(map.at_utf16(utf16.len()), None);
    assert_eq!(map.at_column(cells.len()), None);
}

#[test]
fn replay_unicode11() {
    let cases: Vec<Value> =
        serde_json::from_str(include_str!("fixtures/parity-ter-03-width.json")).unwrap();
    for case in cases {
        for step in [1, 2, 3, 5, 8192] {
            let mut term = Terminal::new(GridSize::new(8, 3).unwrap()).unwrap();
            for frame in case["frames"].as_array().unwrap() {
                let action = &frame["action"];
                if let Some(hex) = action.as_str() {
                    let bytes: Vec<_> = (0..hex.len())
                        .step_by(2)
                        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
                        .collect();
                    for chunk in bytes.chunks(step) {
                        term.feed(chunk);
                    }
                } else {
                    term.resize(
                        GridSize::new(
                            action[0].as_u64().unwrap() as u16,
                            action[1].as_u64().unwrap() as u16,
                        )
                        .unwrap(),
                    )
                    .unwrap();
                }
                let s = term.screen();
                let name = &case["name"];
                assert_eq!(json!(s.cursor()), frame["cursor"], "{name} chunk {step}");
                assert_eq!(s.rows(), frame["lines"].as_array().unwrap().len());
                for y in 0..s.rows() {
                    let line = s.line(y).unwrap();
                    let cells: Vec<_> = line
                        .cells()
                        .iter()
                        .map(|c| json!([c.chars().collect::<String>(), c.width()]))
                        .collect();
                    assert_eq!(
                        json!([line.wrapped(), cells]),
                        frame["lines"][y],
                        "{name} row {y} chunk {step}"
                    );
                    check(line);
                }
            }
        }
        eprintln!("matched {}", case["name"]);
    }
}

#[test]
fn utf16_hit_never_splits_a_cluster() {
    let mut term = Terminal::new(GridSize::new(20, 2).unwrap()).unwrap();
    let text = "a中e\u{301}👩🏾‍💻✈️!";
    term.feed(text.as_bytes());
    let map = term.screen().line(0).unwrap().text_map();
    assert_eq!(term.recovery().consumed, text.len() as u64);
    assert!(map.text().starts_with(text));
    let hits = map.hits();
    for (i, (col, offset)) in [
        (0..1, 0..1),
        (1..3, 1..2),
        (3..4, 2..4),
        (4..10, 4..11),
        (10..11, 11..13),
        (11..12, 13..14),
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(hits[i].columns, col);
        assert_eq!(hits[i].utf16, offset);
    }
    assert_eq!(map.at_utf16(5), map.at_column(9));
    assert_eq!(&map.text()[hits[3].bytes.clone()], "👩🏾‍💻");
}

#[test]
fn bounded_suffix_and_orphan_prevention() {
    let mut term = Terminal::new(GridSize::new(5, 2).unwrap()).unwrap();
    term.feed(b"e");
    for _ in 0..(MAX_SUFFIX_BYTES / 2 + 1) {
        term.feed("\u{301}".as_bytes());
    }
    assert_eq!(
        term.recovery().last,
        Some((3 + MAX_SUFFIX_BYTES as u64, Fault::OverlongCell))
    );
    term.feed("界".as_bytes());
    term.resize(GridSize::new(2, 2).unwrap()).unwrap();
    check(term.screen().line(0).unwrap());
    assert_eq!(term.screen().line(0).unwrap().cells()[1].character, None);
    term.resize(GridSize::new(4, 2).unwrap()).unwrap();
    term.feed("\r界\x08\x1b[@".as_bytes());
    check(term.screen().line(0).unwrap());
    term.feed("\x1b[2K\rZ".as_bytes());
    assert_eq!(term.screen().line(0).unwrap().text_map().text(), "Z   ");
    eprintln!("cell size {}", std::mem::size_of::<Cell>());
}

#[test]
fn randomized_grid_edits_keep_complete_cells() {
    let mut term = Terminal::new(GridSize::new(12, 3).unwrap()).unwrap();
    let ops = [
        "A",
        "界",
        "🇨🇳",
        "👋🏻",
        "e\u{301}",
        "\x08",
        "\r",
        "\n",
        "\x1b[2D",
        "\x1b[2C",
        "\x1b[@",
        "\x1b[P",
        "\x1b[2X",
        "\x1b[1J",
        "\x1b[K",
        "\x1b[?1049h",
        "\x1b[?1049l",
        "\x1b[4h",
        "\x1b[4l",
        "\x1b[?7h",
        "\x1b[?7l",
        "\x1b[2'}",
        "\x1b[2'~",
    ];
    let mut state = 833u32;
    for _ in 0..32000 {
        state = state.wrapping_mul(1664525).wrapping_add(1013904223);
        if state.is_multiple_of(31) {
            term.resize(
                GridSize::new(
                    1 + ((state >> 8) % 16) as u16,
                    1 + ((state >> 16) % 4) as u16,
                )
                .unwrap(),
            )
            .unwrap();
        } else {
            term.feed(ops[(state >> 8) as usize % ops.len()].as_bytes());
        }
        for y in 0..term.screen().rows() {
            check(term.screen().line(y).unwrap());
        }
    }
}
