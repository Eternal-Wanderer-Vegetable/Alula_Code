use editor_terminal::{vt::Terminal, GridSize};

fn terminal(cols: u16, rows: u16) -> Terminal {
    Terminal::new(GridSize::new(cols, rows).unwrap()).unwrap()
}

#[test]
fn wrapped_across_viewport_and_scrolled_below() {
    let mut t = terminal(4, 2);
    t.feed(b"abcdefghijkl\r\nx");
    assert_eq!(t.screen().viewport(), 2);
    assert_eq!(t.longest_viewport_line(), 12);
    t.feed(b"\r\ny");
    assert_eq!(t.longest_viewport_line(), 1);
    t.scroll_lines(-1);
    assert_eq!(t.longest_viewport_line(), 12);
    // While scrolled up, newly arriving lines below the viewport count too.
    let mark = t.mark(2).unwrap();
    t.feed(b"\r\nabcdefghijklmnopq");
    assert_eq!(t.screen().viewport(), 2);
    let cursor = t.screen().cursor();
    let history = t.screen().scrollback();
    assert_eq!(t.longest_viewport_line(), 17);
    assert_eq!(t.longest_viewport_line(), 17);
    assert_eq!(t.screen().viewport(), 2);
    assert_eq!(t.screen().cursor(), cursor);
    assert_eq!(t.screen().scrollback(), history);
    assert_eq!(t.screen().resolve(&mark), Some(2));
    assert_eq!(
        t.screen().visible_line(0).unwrap().text_map().text(),
        "ijkl"
    );
}

#[test]
fn counts_columns_and_printed_spaces() {
    let mut t = terminal(8, 2);
    assert_eq!(t.longest_viewport_line(), 0);
    t.feed("e\u{301}界🐙".as_bytes());
    assert_eq!(t.longest_viewport_line(), 5);
    t.feed(b"  \x1b[42m\x1b[K");
    assert_eq!(t.longest_viewport_line(), 7);
    t.feed(" 界".as_bytes());
    assert_eq!(t.longest_viewport_line(), 10);
}

#[test]
fn alternate_and_primary_are_independent() {
    let mut t = terminal(4, 2);
    t.feed(b"abcdefghijk\r\nz");
    t.scroll_lines(-1);
    let top = t.screen().viewport();
    assert_eq!(t.longest_viewport_line(), 11);
    t.feed(b"\x1b[?1049h\x1b[H");
    assert_eq!(t.longest_viewport_line(), 0);
    t.feed(b"abcde");
    assert_eq!(t.longest_viewport_line(), 5);
    t.feed(b"\x1b[?1049l");
    assert_eq!(t.screen().viewport(), top);
    assert_eq!(t.longest_viewport_line(), 11);
}

#[test]
fn bounded_by_retained_rows() {
    let mut t = terminal(4, 2);
    t.set_scrollback(1);
    t.feed(&[b'x'; 4097]);
    assert!(t.screen().buffer_line(0).unwrap().wrapped());
    assert_eq!(t.longest_viewport_line(), 9);
    t.set_scrollback(0);
    assert_eq!(t.longest_viewport_line(), 5);
}
