use editor_terminal::{
    vt::{Color, Fault, Palette, Terminal, MAX_OSC_BYTES, MAX_REPLY_BYTES},
    GridSize,
};
use serde_json::{json, Value};

fn color(c: Color) -> Value {
    match c {
        Color::Default => Value::Null,
        Color::Indexed(i) => json!(["index", i]),
        Color::Rgb([r, g, b]) => json!(["rgb", u32::from_be_bytes([0, r, g, b])]),
    }
}

fn size() -> GridSize {
    GridSize::new(8, 2).unwrap()
}

#[test]
fn browser_reference() {
    let fixtures: Vec<Value> =
        serde_json::from_str(include_str!("fixtures/parity-ter-02-rendition.json")).unwrap();
    assert_eq!(fixtures.len(), 10);
    for case in fixtures {
        let input = case["input"].as_str().unwrap().as_bytes();
        for step in 1..=input.len() {
            let mut term = Terminal::new(size()).unwrap();
            let mut titles = Vec::new();
            for chunk in input.chunks(step) {
                term.feed(chunk);
                let title = term.osc().title();
                if !title.is_empty() && titles.last().map(String::as_str) != Some(title) {
                    titles.push(title.to_owned());
                }
            }
            term.finish();
            assert_eq!(term.recovery().faults, 0, "{case}");
            assert_eq!(term.take_replies(), case["reply"], "{case}, step={step}");
            assert!(term.take_replies().is_empty());
            let expected = case["titles"].as_array().unwrap();
            assert_eq!(
                term.osc().title(),
                expected.last().and_then(Value::as_str).unwrap_or("")
            );
            if step == 1 {
                assert_eq!(json!(titles), case["titles"]);
            }
            for (x, cell) in term.screen().line(0).unwrap().cells().iter().enumerate() {
                let style = cell.style;
                let flags: String = [
                    style.bold,
                    style.dim,
                    style.italic,
                    style.underline,
                    style.blink,
                    style.inverse,
                    style.invisible,
                    style.strike,
                ]
                .into_iter()
                .map(|b| if b { '1' } else { '0' })
                .collect();
                let actual = json!([
                    cell.character.map(|c| c.to_string()).unwrap_or_default(),
                    flags,
                    color(style.foreground),
                    color(style.background)
                ]);
                assert_eq!(actual, case["cells"][x], "{case}, step={step}, col={x}");
            }
        }
        eprintln!("{} checked {} chunk sizes", case["name"], input.len());
    }
}

#[test]
fn only_completed_commands_apply_to_the_owning_session() {
    let mut theme = Palette {
        foreground: [1, 2, 3],
        ..Palette::default()
    };
    theme.indexed[2] = [17; 3];
    let mut term = Terminal::with_palette(size(), theme.clone()).unwrap();
    let second = Terminal::new(size()).unwrap();
    term.feed(b"\x1b[32mA\x1b]2;hello\x1b");
    assert_eq!(term.osc().title(), "");
    term.feed(b"\\\x1b]4;2;#abcdef");
    assert_eq!(term.osc().title(), "hello");
    assert_eq!(term.osc().palette(), &theme);
    term.feed(b"\x07\x1b]10;rgb:f/0/f\x07");
    assert_eq!(term.osc().palette().indexed[2], [171, 205, 239]);
    assert_eq!(term.osc().palette().foreground, [255, 0, 255]);
    assert_eq!(
        term.screen().line(0).unwrap().cells()[0].style.foreground,
        Color::Indexed(2)
    );
    term.feed(b"\x1b]104;2\x07\x1b]110\x07\x1b]10;?\x1b");
    assert!(term.take_replies().is_empty());
    term.feed(b"\\");
    assert_eq!(term.osc().palette(), &theme);
    assert_eq!(term.take_replies(), "\x1b]10;rgb:0101/0202/0303\x1b\\");
    assert_eq!(second.osc().title(), "");
    assert_eq!(second.osc().palette(), &Palette::default());
}

#[test]
fn reject_incomplete_invalid_and_oversized_commands_without_side_effects() {
    let mut term = Terminal::new(size()).unwrap();
    term.feed(b"\x1b]2;safe\x07\x1b]2;aborted\x18\x1b]2;bad\xff\x07");
    assert_eq!(term.recovery().faults, 2);
    term.feed(b"\x1b]52;c;ignored\x07\x1b]999;ignored\x1b\\");
    for end in [&b"\x07"[..], b"\x1b\\"] {
        let start = term.recovery().consumed;
        term.feed(b"\x1b]2;");
        for _ in 0..2048 {
            term.feed(&[b'x'; MAX_OSC_BYTES]);
        }
        for b in end {
            term.feed(&[*b]);
        }
        assert_eq!(
            term.recovery().last,
            Some((start + MAX_OSC_BYTES as u64 + 3, Fault::OverlongOsc))
        );
        term.feed(b"!");
    }
    term.feed(b"\x1b]4;1;#abcdef\x1b");
    term.finish();
    assert_eq!(term.recovery().faults, 5);
    assert_eq!(term.osc().title(), "safe");
    assert_eq!(term.osc().palette(), &Palette::default());
    assert!(term.take_replies().is_empty());
    assert_eq!(term.screen().cursor(), (2, 0));
    term.feed(b"\x1b]2;");
    term.feed(&[b'a'; MAX_OSC_BYTES - 2]);
    term.feed(b"\x07");
    assert_eq!(term.osc().title().len(), MAX_OSC_BYTES - 2);
}

#[test]
fn bounded_replies_never_cut_a_record() {
    let mut term = Terminal::new(size()).unwrap();
    let reply = "\x1b]11;rgb:0000/0000/0000\x1b\\";
    for _ in 0..1000 {
        term.feed(b"\x1b]11;?\x07");
    }
    let count = MAX_REPLY_BYTES / reply.len();
    assert_eq!(term.take_replies(), reply.repeat(count));
    assert_eq!(term.osc().dropped_replies(), (1000 - count) as u64);
    term.feed(b"\x1b]11;?\x07Z");
    assert_eq!(term.take_replies(), reply);
    assert_eq!(term.screen().cursor(), (1, 0));
    eprintln!(
        "cell={} bytes, buffered={count} dropped={}",
        std::mem::size_of::<editor_terminal::vt::Cell>(),
        term.osc().dropped_replies()
    );
}
