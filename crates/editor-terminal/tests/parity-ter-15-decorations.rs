use editor_terminal::{vt::Terminal, GridSize};
use serde_json::json;
fn vt() -> Terminal {
    Terminal::new(GridSize::new(12, 4).unwrap()).unwrap()
}
fn osc(t: &mut Terminal, op: &str) {
    t.feed(format!("\x1b]633;{op}\x07").as_bytes());
}

#[test]
fn states_duration_and_private_metadata() {
    let mut t = vt();
    osc(&mut t, "P;Cwd=/private");
    osc(&mut t, "A");
    assert!(t.command_decorations().is_empty());
    t.feed("🦊> ".as_bytes());
    osc(&mut t, "B");
    assert_eq!(t.command_decorations()[0]["status"], "unknown");
    osc(&mut t, "E;private");
    osc(&mut t, "C");
    let running = t.command_decorations();
    assert_eq!(running[0]["status"], "running");
    assert!(running[0]["start"].as_u64().unwrap() > 0);
    assert!(running[0]["duration"].is_null());
    std::thread::sleep(std::time::Duration::from_millis(25));
    t.feed(b"\r\n");
    osc(&mut t, "D;0");
    let done = t.command_decorations();
    assert_eq!(done[0]["status"], "success");
    assert_eq!(done[0]["start"], running[0]["start"]);
    assert!(done[0]["duration"].as_u64().unwrap() >= 10);
    for op in [
        "A",
        "B",
        "C",
        "D;-1",
        "A",
        "B",
        "C",
        "D",
        "SetMark;Id=private",
        "SetMark;Id=private;Hidden",
    ] {
        osc(&mut t, op);
    }
    let d = t.command_decorations();
    assert_eq!(d.len(), 4);
    assert_eq!(d[0], done[0]);
    assert_eq!(d[1]["status"], "error");
    assert_eq!(d[1]["exit"], -1);
    assert_eq!(d[2]["status"], "unknown");
    assert_eq!(d[3]["status"], "mark");
    assert!(!json!(d).to_string().contains("private"));
}

#[test]
fn projection_survives_only_retained_ranges() {
    let mut t = vt();
    t.set_scrollback(2);
    for i in 0..9 {
        for op in ["A", "B", &format!("E;cmd{i}"), "C"] {
            osc(&mut t, op);
        }
        t.feed(b"abcdefghijkl\r\n");
        osc(&mut t, &format!("D;{i}"));
    }
    for width in [12, 6, 16] {
        t.resize(GridSize::new(width, 4).unwrap()).unwrap();
        let d = t.command_decorations();
        let h = t.command_history();
        assert!(!d.is_empty());
        assert_eq!(d.len(), h["commands"].as_array().unwrap().len());
        for (i, item) in d.iter().enumerate() {
            assert_eq!(item["index"], i);
            assert_eq!(item["exit"], h["commands"][i]["exit"]);
            assert_eq!(item["row"], h["commands"][i]["input"][1]);
        }
        t.feed(b"\x1b[?1049h");
        assert!(t.command_decorations().is_empty());
        t.feed(b"\x1b[?1049l");
        assert_eq!(d, t.command_decorations());
    }
    t.feed(b"\x1b[3J\x1b[2J");
    assert!(t.command_decorations().is_empty());
}
