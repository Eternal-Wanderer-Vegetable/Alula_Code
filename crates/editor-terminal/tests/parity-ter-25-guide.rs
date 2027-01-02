use editor_terminal::{vt::Terminal, GridSize};
use serde_json::json;

fn screen() -> Terminal {
    let mut t = Terminal::new(GridSize::new(16, 5).unwrap()).unwrap();
    t.set_scrollback(256);
    t
}
fn osc(t: &mut Terminal, body: &str) {
    t.feed(format!("\x1b]633;{body}\x07").as_bytes());
}

#[test]
fn complete_trimmed_ranges_and_partial_commands() {
    let mut t = screen();
    osc(&mut t, "A");
    t.feed("\r\n🦊\r\n> ".as_bytes());
    osc(&mut t, "B");
    t.feed(b"echo\r\n");
    osc(&mut t, "C");
    assert!(t.command_decorations()[0].get("guide").is_none());
    t.feed(b"one\r\ntwo\r\n");
    osc(&mut t, "D;1");
    osc(&mut t, "A");
    osc(&mut t, "B");
    t.feed(b"\r\n");
    osc(&mut t, "D;0");
    assert_eq!(t.command_decorations().len(), 1);
    osc(&mut t, "A");
    osc(&mut t, "B");
    t.feed(b"\r\n");
    osc(&mut t, "D");
    osc(&mut t, "SetMark;Id=42");
    let d = t.command_decorations();
    assert_eq!(d.len(), 3);
    assert_eq!(d[0]["guide"], json!([1, 5]));
    assert!(d[1..].iter().all(|r| r.get("guide").is_none()));
    t.feed(b"\x1b[?1049h");
    assert!(t.command_decorations().is_empty());
    t.feed(b"\x1b[?1049l\x1b[3J\x1b[2J");
    assert!(t.command_decorations().is_empty());
}

#[test]
fn limit_and_reflow() {
    for n in [1, 200, 201] {
        let mut t = screen();
        osc(&mut t, "A");
        t.feed(b"> ");
        osc(&mut t, "B");
        t.feed(b"12345678\r\n");
        osc(&mut t, "C");
        for _ in 1..n {
            t.feed(b"x\r\n");
        }
        osc(&mut t, "D");
        let d = t.command_decorations();
        assert_eq!(d.len(), 1);
        if n <= 200 {
            assert_eq!(d[0]["guide"], json!([0, n]));
        } else {
            assert!(d[0].get("guide").is_none());
        }
        if n == 1 {
            t.resize(GridSize::new(6, 5).unwrap()).unwrap();
            assert_eq!(t.command_decorations()[0]["guide"], json!([0, 2]));
        }
        t.set_scrollback(0);
        for _ in 0..6 {
            t.feed(b"\r\n");
        }
        assert!(t.command_decorations().is_empty());
    }
}
