use editor_terminal::{vt::Terminal, GridSize};
use sha2::{Digest, Sha256};

fn term(rows: u16) -> Terminal {
    let mut t = Terminal::new(GridSize::new(24, rows).unwrap()).unwrap();
    t.set_scrollback(256);
    t
}
fn start(t: &mut Terminal) {
    t.feed("\x1b]633;A\x07   \r\n🦊 head\r\n$ \x1b]633;B\x07echo\r\nnext\r\n\x1b]633;E; CoDeX \x07\x1b]633;C\x07".as_bytes());
}
fn lines(t: &mut Terminal, n: usize) {
    for _ in 0..n {
        t.feed(b"out\r\n");
    }
}
#[test]
fn parity_ter_16_sticky_partial_pager_alt_and_clear() {
    let mut t = term(8);
    lines(&mut t, 10);
    assert!(t.command_overlays().1.is_none());
    start(&mut t);
    assert!(t.command_overlays().1.is_none());
    lines(&mut t, 15);
    let h = t.command_overlays().1.unwrap();
    assert_eq!((h.start, h.count, h.end), (11, 3, None));
    assert_eq!(
        h.key.unwrap().as_slice(),
        Sha256::digest(b"codex").as_slice()
    );
    t.feed(b":");
    assert!(t.command_overlays().1.is_none());
    t.feed(b"\r(END)");
    assert!(t.command_overlays().1.is_none());
    t.feed(b"!\x1b[?1049h");
    assert!(t.command_overlays().1.is_none());
    t.feed(b"\x1b[?1049l");
    assert!(t.command_overlays().1.is_some());
    t.feed(b"\x1b[3J\x1b[2J");
    assert!(t.command_overlays().1.is_none());
}

#[test]
fn parity_ter_16_sticky_transitions_and_trim() {
    let mut t = term(6);
    start(&mut t);
    lines(&mut t, 12);
    t.feed(b"\x1b]633;D;0\x07\x1b]133;A\x07> \x1b]133;B\x07CLS\r\n\x1b]133;C\x07");
    lines(&mut t, 10);
    for top in 0..=t.screen().base() {
        t.scroll_lines(top as isize - t.screen().viewport() as isize);
        let h = t.command_overlays().1;
        match top {
            0 | 1 | 16 => assert!(h.is_none()),
            2..=15 => {
                let h = h.unwrap();
                assert_eq!((h.start, h.count, h.end), (1, 3, Some(16)));
            }
            _ => {
                let h = h.unwrap();
                assert_eq!((h.start, h.count, h.end), (16, 1, None));
                assert_eq!(h.key.unwrap().as_slice(), Sha256::digest(b"cls").as_slice());
            }
        }
    }
    t.set_scrollback(1);
    assert!(t.command_overlays().1.is_none());
}
