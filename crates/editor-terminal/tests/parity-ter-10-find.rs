use editor_terminal::{
    vt::{Terminal, FIND_LIMIT},
    GridSize,
};

fn grid(cols: u16, rows: u16, text: &str) -> Terminal {
    let mut t = Terminal::new(GridSize::new(cols, rows).unwrap()).unwrap();
    t.feed(text.as_bytes());
    t
}

#[test]
fn wrapped_history_wide_padding_combining_and_utf16() {
    let mut t = grid(5, 2, "abcd中🦊e\u{301}\r\nnext\r\nend");
    let s = t.screen();
    assert!(s.base() > 0);
    let hits = |q| s.find_matches(q, false, false, true).unwrap().matches;
    assert_eq!(hits("d中🦊e"), [[3, 0, 4, 1]]);
    assert_eq!(hits("中"), [[0, 1, 1, 1]]);
    assert_eq!(hits("🦊"), [[2, 1, 3, 1]]);
    assert_eq!(hits("\u{301}"), [[4, 1, 4, 1]]);
    assert!(hits("tn").is_empty());
    assert!(hits("tend").is_empty());
    t.scroll_lines(-1);
    assert_eq!(
        t.screen()
            .find_matches("d中", false, false, true)
            .unwrap()
            .matches,
        [[3, 0, 1, 1]]
    );
}

#[test]
fn case_word_regex_repeat_and_zero_width() {
    let t = grid(40, 2, "Foo foo foo_bar /foo/ Foo. aaaa");
    let s = t.screen();
    assert_eq!(
        s.find_matches("foo", false, false, false)
            .unwrap()
            .matches
            .len(),
        5
    );
    assert_eq!(
        s.find_matches("foo", false, true, true)
            .unwrap()
            .matches
            .len(),
        2
    );
    assert_eq!(
        s.find_matches("f[o]+", true, true, false)
            .unwrap()
            .matches
            .len(),
        4
    );
    assert_eq!(
        s.find_matches("aa", false, false, true)
            .unwrap()
            .matches
            .len(),
        2
    );
    assert_eq!(s.find_matches("[", true, false, true), Err("InvalidRegex"));
    assert_eq!(
        s.find_matches(&"x".repeat(4097), false, false, true),
        Err("QueryTooLong")
    );
    for term in ["^", "$", "z*", "missing", ""] {
        assert!(s
            .find_matches(term, true, false, false)
            .unwrap()
            .matches
            .is_empty());
    }
}

#[test]
fn evictions_clear_and_alternate_screen_discard_matches() {
    let mut t = grid(12, 2, "\u{feff}old\r\nnew");
    t.set_scrollback(1);
    let count = |t: &Terminal, q| {
        t.screen()
            .find_matches(q, false, false, true)
            .unwrap()
            .matches
            .len()
    };
    assert_eq!(count(&t, "old"), 1);
    t.feed(b"\r\nnew\r\nnew");
    assert_eq!(count(&t, "old"), 0);
    assert_eq!(count(&t, "new"), 3);
    t.feed(b"\x1b[?1049hother");
    assert_eq!(count(&t, "new"), 0);
    assert_eq!(count(&t, "other"), 1);
    t.feed(b"\x1b[?1049l\x1b[2J\x1b[3J");
    assert_eq!(count(&t, "new"), 0);
}

#[test]
fn soft_wrap_preserves_exact_cells_and_hard_breaks() {
    let t = grid(7, 2, "ab12345abc\r\nend");
    let hits = |q| {
        t.screen()
            .find_matches(q, false, false, false)
            .unwrap()
            .matches
    };
    assert_eq!(hits("45ab"), [[5, 0, 1, 1]]);
    assert_eq!(hits("ab"), [[0, 0, 1, 0], [0, 1, 1, 1]]);
    assert!(hits("cend").is_empty());
}

#[test]
fn bounded_highlights() {
    let t = grid(200, 120, &"x".repeat(FIND_LIMIT + 1));
    let result = t.screen().find_matches("x", false, false, true).unwrap();
    assert_eq!(result.matches.len(), FIND_LIMIT);
    assert!(result.limited);
}
