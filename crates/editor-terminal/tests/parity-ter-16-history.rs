use editor_terminal::{vt::Terminal, GridSize};
use serde_json::json;

#[test]
fn collect_completed_commands_and_directory_changes_only() {
    let mut t = Terminal::new(GridSize::new(24, 5).unwrap()).unwrap();
    let mut events = Vec::new();
    let raw = concat!(
        "\x1b]633;P;Cwd=/🦊\x07\x1b]633;P;Cwd=/🦊\x07",
        "\x1b]633;P;IsWindows=True\x07\x1b]633;EnvSingleEntry;TEST;secret\x07",
        "\x1b]633;A\x07> \x1b]633;B\x07\x1b]633;E;echo 🦊\\x3b é;unverified\x07",
        "\r\n\x1b]633;C\x07output\r\n\x1b]633;D;2\x07",
        "\x1b]7;file:///next\x07",
        "\x1b]633;A\x07\x1b]633;B\x07\x1b]633;E;ignored\x07\x1b]633;D\x07",
        "\x1b]633;A\x07\x1b]633;B\x07\x1b]633;E;  \x07\x1b]633;C\x07\x1b]633;D;0\x07"
    );
    for byte in raw.as_bytes() {
        events.extend(t.feed_with_history(&[*byte]));
    }
    assert_eq!(
        json!(events),
        json!([{"cwd":"/🦊"},{"command":"echo 🦊; é"},{"cwd":"/next"}])
    );
    t.feed(raw.as_bytes());
    assert!(t.feed_with_history(b"").is_empty());
    assert!(t
        .feed_with_history(b"\x1b[?1049h\x1b]633;P;Cwd=/hidden\x07\x1b[?1049l")
        .is_empty());
}
#[test]
fn bounded_even_across_a_burst() {
    let mut t = Terminal::new(GridSize::new(24, 5).unwrap()).unwrap();
    let batch: String = (0..400)
        .map(|n| format!("\x1b]633;P;Cwd=/{n}\x07"))
        .collect();
    let events = t.feed_with_history(batch.as_bytes());
    assert_eq!(events.len(), 128);
    assert_eq!(events[0], json!({"cwd":"/272"}));
    assert_eq!(events[127], json!({"cwd":"/399"}));
}
