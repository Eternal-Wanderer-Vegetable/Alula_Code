use editor_terminal::{
    vt::{Terminal, MAX_CELLS, MAX_SCROLLBACK},
    GridSize,
};
use serde_json::{json, Value};

fn new(cols: u16, rows: u16) -> Terminal {
    Terminal::new(GridSize::new(cols, rows).unwrap()).unwrap()
}

#[test]
fn compare_scroll_and_reflow() {
    let cases: Vec<Value> =
        serde_json::from_str(include_str!("fixtures/parity-ter-10-scrollback.json")).unwrap();
    for case in cases {
        let name = &case["name"];
        let mut term = new(8, 3);
        assert_eq!(term.screen().scrollback().capacity, 1000);
        term.set_scrollback(case["limit"].as_u64().unwrap() as usize);
        for frame in case["frames"].as_array().unwrap() {
            let action = &frame["action"];
            if let Some(data) = action.as_str() {
                for chunk in data.as_bytes().chunks(3) {
                    term.feed(chunk);
                }
            } else if let Some(limit) = action["limit"].as_u64() {
                term.set_scrollback(limit as usize);
            } else if let Some(count) = action["page"].as_i64() {
                term.scroll_pages(count as isize);
            } else if let Some(size) = action["size"].as_array() {
                term.resize(
                    GridSize::new(
                        size[0].as_u64().unwrap() as u16,
                        size[1].as_u64().unwrap() as u16,
                    )
                    .unwrap(),
                )
                .unwrap();
            } else if action["bottom"] == true {
                term.scroll_to_bottom();
            } else if action["clear"] == true {
                term.clear_buffer();
            } else {
                panic!("unknown action {action}");
            }
            let s = term.screen();
            let lines: Vec<_> = (0..s.base() + s.rows())
                .map(|i| {
                    let line = s.buffer_line(i).unwrap();
                    let map = line.text_map();
                    json!([line.wrapped(), map.text().trim_end()])
                })
                .collect();
            assert_eq!(json!(lines), frame["lines"], "{name} {action}");
            assert_eq!(json!(s.cursor()), frame["cursor"], "{name} {action}");
            assert_eq!(s.base(), frame["base"], "{name} {action}");
            assert_eq!(s.viewport(), frame["view"], "{name} {action}");
            assert_eq!(s.visible_line(0), s.buffer_line(s.viewport()));
            assert!(s.visible_line(s.rows()).is_none());
        }
        eprintln!("matched {name}");
    }
}

#[test]
fn markers_follow_content_or_expire() {
    let mut t = new(8, 3);
    t.set_scrollback(4);
    t.feed(b"0\r\n1\r\n2");
    let old = t.mark(0).unwrap();
    let kept = t.mark(2).unwrap();
    assert!(t.mark(3).is_none());
    assert!(new(8, 3).screen().resolve(&old).is_none());
    t.feed(b"\r\n3\r\n4\r\n5\r\n6");
    assert!(t.reveal(&kept));
    assert_eq!(t.screen().viewport(), 2);
    t.feed(b"\r\n7");
    assert_eq!(t.screen().viewport(), 1);
    assert!(!t.reveal(&old));
    assert_eq!(t.screen().resolve(&kept), Some(1));
    t.feed(b"\x1b[?1049h");
    t.clear_buffer();
    assert!(!t.reveal(&kept));
    t.feed(b"\x1b[?1049l");
    assert!(t.reveal(&kept));
    t.set_scrollback(3);
    assert_eq!(t.screen().resolve(&kept), Some(0));
    t.set_scrollback(2);
    assert!(!t.reveal(&kept));
    let last = t.mark(1).unwrap();
    t.feed(b"\x1b[2J");
    assert!(t.reveal(&last));
    t.feed(b"\x1b[3J");
    assert!(!t.reveal(&last));
    assert_eq!(t.screen().scrollback().cleared, 2);
    assert_eq!(t.screen().scrollback().evicted, 3);
}

#[test]
fn numbered_wide_lines_keep_anchor_and_style() {
    let mut t = new(16, 4);
    t.set_scrollback(1024);
    for i in 0..100 {
        t.feed(format!("\x1b[32m{i:04} {}\x1b[0m\r\n", "中e\u{301}界".repeat(12)).as_bytes());
    }
    let tag = t.mark(200).unwrap();
    assert!(t.reveal(&tag));
    let first = t.screen().visible_line(0).unwrap().text_map().text()[..4].to_owned();
    assert_eq!(first, "0040");
    for cols in [11, 27, 16] {
        t.resize(GridSize::new(cols, 4).unwrap()).unwrap();
        let s = t.screen();
        assert_eq!(s.resolve(&tag), Some(s.viewport()));
        let line = s.visible_line(0).unwrap();
        assert!(line.text_map().text().starts_with("0040"));
        assert_eq!(
            line.cells()[0].style.foreground,
            editor_terminal::vt::Color::Indexed(2)
        );
        let mut data = String::new();
        for row in 0..s.base() + s.rows() {
            let l = s.buffer_line(row).unwrap();
            for cell in l.cells() {
                data.extend(cell.chars());
            }
        }
        let expected: String = (0..100)
            .map(|i| format!("{i:04} {}", "中e\u{301}界".repeat(12)))
            .collect();
        assert_eq!(data, expected);
    }
    t.scroll_lines(isize::MIN);
    assert_eq!(t.screen().viewport(), 0);
    t.scroll_pages(isize::MAX);
    assert_eq!(t.screen().viewport(), t.screen().base());
}

#[test]
fn two_independent_history_budgets() {
    let mut t = new(128, 2);
    t.set_scrollback(usize::MAX);
    for i in 0..10000 {
        t.feed(format!("{i:05}\r\n").as_bytes());
    }
    let full = t.screen().scrollback();
    eprintln!("full {full:?}");
    assert_eq!(full.cells, MAX_CELLS);
    assert_eq!(full.retained, 4096);
    assert_eq!(full.evicted, 5903);
    assert!(t
        .screen()
        .buffer_line(0)
        .unwrap()
        .text_map()
        .text()
        .starts_with("05903"));
    t.set_scrollback(0);
    assert_eq!(t.screen().scrollback().evicted, 9999);
    let mut thin = new(1, 1);
    thin.set_scrollback(usize::MAX);
    for _ in 0..MAX_SCROLLBACK + 3 {
        thin.feed(b"x\r\n");
    }
    let capped = thin.screen().scrollback();
    eprintln!("thin {capped:?}");
    assert_eq!(capped.retained, MAX_SCROLLBACK);
    assert_eq!(capped.evicted, 3);
    thin.resize(GridSize::new(4096, 1).unwrap()).unwrap();
    let resized = thin.screen().scrollback();
    eprintln!("resized {resized:?}");
    assert_eq!(resized.cells, MAX_CELLS);
    assert_eq!(resized.evicted, 99875);
    assert_eq!(
        thin.screen().visible_line(0).unwrap().cells()[0].character,
        None
    );
    assert_eq!(
        thin.screen().buffer_line(0).unwrap().cells()[0].character,
        Some('x')
    );
}
