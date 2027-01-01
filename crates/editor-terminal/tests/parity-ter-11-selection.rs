use editor_terminal::{
    vt::{SelectionUnit::*, Terminal},
    GridSize,
};

fn terminal(cols: u16, rows: u16) -> Terminal {
    Terminal::new(GridSize::new(cols, rows).unwrap()).unwrap()
}

#[test]
fn word_and_line_across_invisible_wrapped_rows() {
    let mut t = terminal(5, 2);
    t.feed(b"a foo.bar  \r\npost");
    let s = t.screen();
    assert!(s.base() > 0);
    let word = s.selection([1, 1], [1, 1], Word, " ").unwrap();
    assert_eq!((word.start, word.end), ([2, 0], [3, 1]));
    assert_eq!(s.selection_text(word, "\r\n").unwrap(), "foo.bar");
    let bar = s.selection([1, 1], [1, 1], Word, " .").unwrap();
    assert_eq!(s.selection_text(bar, "\n").unwrap(), "bar");
    let line = s.selection([3, 1], [3, 1], Line, "").unwrap();
    assert_eq!(s.selection_text(line, "\n").unwrap(), "a foo.bar  ");
    let all = s.selection([0, 0], [0, 0], All, "").unwrap();
    assert_eq!(
        s.selection_text(all, "\r\n").unwrap(),
        "a foo.bar  \r\npost"
    );
    t.scroll_lines(-1);
    assert_eq!(
        t.screen().selection_text(all, "\n").unwrap(),
        "a foo.bar  \npost"
    );
}

#[test]
fn whole_graphemes_reversed_rectangle_and_explicit_spaces() {
    let mut t = terminal(24, 3);
    t.feed("A中🦊e\u{301}  \r\nB🦊中\u{a0}  \r\n\u{feff}X👩‍💻".as_bytes());
    let s = t.screen();
    let range = s.selection([5, 0], [2, 0], Character, "").unwrap();
    assert_eq!(s.selection_text(range, "\n").unwrap(), "中🦊e\u{301}");
    let column = s.selection([3, 1], [2, 0], Column, "").unwrap();
    assert_eq!(s.selection_text(column, "\r\n").unwrap(), "中🦊\r\n🦊中");
    let all = s.selection([0, 0], [0, 0], All, "").unwrap();
    let text = s.selection_text(all, "\n").unwrap();
    assert!(text.starts_with("A中🦊e\u{301}  \nB🦊中   \n"), "{text:?}");
    assert!(text.ends_with("X👩‍💻"));
    let emoji = s.selection([2, 2], [2, 2], Character, "").unwrap();
    assert_eq!(s.selection_text(emoji, "\n").unwrap(), "👩‍💻");
    assert_eq!(s.selection([24, 0], [0, 0], Character, ""), None);
    assert_eq!(s.selection([0, 0], [0, usize::MAX], Column, ""), None);
    assert_eq!(s.selection([1, 0], [1, 0], Word, &"x".repeat(4097)), None);
}

#[test]
fn history_eviction_and_alternate_buffer_own_their_ranges() {
    let mut t = terminal(8, 2);
    t.set_scrollback(1);
    t.feed(b"one\r\ntwo\r\nthree\r\nfour");
    let read = |t: &Terminal| {
        let s = t.screen();
        s.selection_text(s.selection([0, 0], [0, 0], All, "").unwrap(), "\n")
            .unwrap()
    };
    assert_eq!(read(&t), "two\nthree\nfour");
    t.feed(b"\x1b[?1049h\x1b[Halt");
    assert_eq!(read(&t), "alt\n");
    t.feed(b"\x1b[?1049l");
    assert_eq!(read(&t), "two\nthree\nfour");
}

/// Pinned xterm SelectionService, Windows, Unicode 11, one fresh terminal
/// per probe. End columns in this table follow xterm's exclusive convention.
#[test]
fn parity_ter_11_selection_xterm_ranges_and_text() {
    let mut wrapped = terminal(5, 2);
    wrapped.feed(b"a foo.bar  \r\npost");
    let mut unicode = terminal(24, 3);
    unicode.feed("A中🦊e\u{301}  \r\nB🦊中\u{a0}  \r\nX".as_bytes());
    let mut rect = terminal(24, 5);
    rect.feed(b"ALULA  0123456789\r\n\r\nbuild   passed\r\nstatus  ready\r\n> ");
    let mut words = terminal(24, 1);
    words.feed(b"hello.example READY");
    let a = [1, 1];
    let b = [1, 0];
    let c = [8, 0];
    let cases = [
        (&wrapped, Word, a, a, " ", [2, 0], [4, 1], "foo.bar"),
        (&wrapped, Word, a, a, " .", [1, 1], [4, 1], "bar"),
        (
            &wrapped,
            Line,
            [3, 1],
            [3, 1],
            " ",
            [0, 0],
            [5, 2],
            "a foo.bar  ",
        ),
        (
            &wrapped,
            All,
            a,
            a,
            " ",
            [0, 0],
            [5, 3],
            "a foo.bar  \r\npost",
        ),
        (&unicode, Word, b, b, " ", [0, 0], [6, 0], "A中🦊e\u{301}"),
        (
            &unicode,
            Character,
            b,
            [5, 0],
            " ",
            b,
            [6, 0],
            "中🦊e\u{301}",
        ),
        (&unicode, Column, b, [4, 1], " ", b, [5, 1], "中🦊\r\n🦊中"),
        (
            &unicode,
            All,
            a,
            a,
            " ",
            [0, 0],
            [24, 2],
            "A中🦊e\u{301}  \r\nB🦊中   \r\nX",
        ),
        (
            &rect,
            Column,
            [1, 2],
            [4, 3],
            " ",
            [1, 2],
            [5, 3],
            "uild\r\ntatu",
        ),
        (&words, Word, c, c, " .", [6, 0], [13, 0], "example"),
        (
            &words,
            Line,
            c,
            c,
            " ",
            [0, 0],
            [24, 0],
            "hello.example READY",
        ),
    ];
    for (t, unit, from, to, breaks, start, end, text) in cases {
        let s = t.screen();
        let range = s.selection(from, to, unit, breaks).unwrap();
        assert_eq!(range.start, start);
        assert_eq!([range.end[0] + 1, range.end[1]], end);
        assert_eq!(s.selection_text(range, "\r\n").unwrap(), text);
    }
}
