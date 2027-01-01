use editor_terminal::{
    vt::{Color, SelectionUnit, Terminal},
    GridSize,
};

#[test]
fn parity_ter_11_copy_rectangle_preserves_styles_and_utf16_in_history() {
    let mut t = Terminal::new(GridSize::new(16, 2).unwrap()).unwrap();
    t.feed(
        "a\x1b[1;31m中🦊\x1b[0m!\r\nb\x1b[3;4;38;2;1;2;3me\u{301}<& \x1b[0m!\r\n\u{feff}done"
            .as_bytes(),
    );
    let s = t.screen();
    assert_eq!(s.base(), 1);
    let range = s
        .selection([4, 1], [1, 0], SelectionUnit::Column, "")
        .unwrap();
    let result = s.styled_selection(range, "\r\n").unwrap();
    assert_eq!(result.text, "中🦊\r\ne\u{301}<& ");
    assert_eq!(s.selection_text(range, "\r\n").unwrap(), result.text);
    let [(first, red), (last, rgb)] = result.runs[..] else {
        panic!("expected two runs")
    };
    assert_eq!((first, last), (3, 10));
    assert!(red.bold && rgb.italic && rgb.underline);
    assert_eq!(red.foreground, Color::Indexed(1));
    assert_eq!(rgb.foreground, Color::Rgb([1, 2, 3]));
}

#[test]
fn parity_ter_11_copy_style_budget_does_not_truncate_plain_text() {
    let mut t = Terminal::new(GridSize::new(100, 3).unwrap()).unwrap();
    let line = "\x1b[31mR\x1b[32mG".repeat(50);
    for _ in 0..165 {
        t.feed(line.as_bytes());
        t.feed(b"\r\n");
    }
    let s = t.screen();
    let range = s
        .selection([0, 0], [99, 164], SelectionUnit::Character, "")
        .unwrap();
    assert!(s.styled_selection(range, "\n").is_none());
    assert_eq!(s.selection_text(range, "\n").unwrap().len(), 16664);
}
