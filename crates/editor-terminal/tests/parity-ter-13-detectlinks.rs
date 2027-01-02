use editor_terminal::{vt::Terminal, GridSize};
use serde_json::json;

fn term() -> Terminal {
    Terminal::new(GridSize::new(8, 3).unwrap()).unwrap()
}

#[test]
fn parity_ter_13_detectlinks_utf16_wrap_reflow_and_erase() {
    let mut t = term();
    let data = "abcd\x1b]8;id=a;https://example.org/x;y\x1b\\中🦊e\u{301}Z\x1b]8;;\x07!";
    for b in data.as_bytes() {
        t.feed(&[*b]);
    }
    let page = t.screen().visible_hyperlinks().unwrap();
    assert_eq!(page["runs"], json!([[0, 4, 8, 1], [1, 0, 2, 1]]));
    assert_eq!(page["targets"]["1"], "https://example.org/x;y");
    let map = t.screen().line(1).unwrap().text_map();
    assert_eq!(map.hits()[0].utf16, 0..2);
    // The shell owns the current logical line across a width change.
    t.resize(GridSize::new(16, 3).unwrap()).unwrap();
    assert_eq!(t.screen().visible_hyperlinks().unwrap(), page);
    // Once committed, the same text reflows into the wider grid.
    let mut t = term();
    t.feed(data.as_bytes());
    t.feed(b"\r\n");
    t.resize(GridSize::new(16, 3).unwrap()).unwrap();
    assert_eq!(
        t.screen().visible_hyperlinks().unwrap()["runs"],
        json!([[0, 4, 10, 1]])
    );
    t.feed(b"\x1b[?1049h");
    assert!(t.screen().visible_hyperlinks().is_none());
    t.feed(b"\x1b[?1049l");
    assert!(t.screen().visible_hyperlinks().is_some());
    t.feed(b"\x1b[2J");
    assert!(t.screen().visible_hyperlinks().is_none());
}

#[test]
fn parity_ter_13_detectlinks_eviction_abort_and_reset() {
    let mut t = term();
    t.feed(b"\x1b]8;;https://old\x07x");
    for i in 0..256 {
        t.feed(format!("\x1b]8;;https://new/{i}\x07").as_bytes());
    }
    assert!(t.screen().visible_hyperlinks().is_none());
    t.feed(b"Y\x1b]8;;evil\x18Z");
    let view = t.screen().visible_hyperlinks().unwrap();
    assert_eq!(view["runs"], json!([[0, 1, 2, 257]]));
    assert_eq!(view["targets"]["257"], "https://new/255");
    t.feed(b"\x1bc");
    t.feed(format!("\x1b]8;;https://{}\x07a", "q".repeat(2048)).as_bytes());
    t.feed(b"\x1b]8;;a\x01b\x07x");
    assert!(t.screen().visible_hyperlinks().is_none());
}

#[test]
fn parity_ter_13_detectlinks_scroll_and_budget() {
    let mut t = term();
    t.feed(b"\x1b]8;;https://old\x07x\x1b]8;;\x07\r\n1\r\n2\r\n3");
    assert!(t.screen().visible_hyperlinks().is_none());
    t.scroll_lines(-1);
    assert!(t.screen().visible_hyperlinks().is_some());
    for _ in 0..40 {
        t.feed(format!("\x1b]8;;https://{}\x07", "a".repeat(2000)).as_bytes());
    }
    assert!(t.screen().visible_hyperlinks().is_none());
}
