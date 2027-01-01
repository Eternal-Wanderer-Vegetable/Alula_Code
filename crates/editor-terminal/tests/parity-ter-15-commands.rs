use editor_terminal::{vt::Terminal, GridSize};
use serde_json::json;

fn token() -> String {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).unwrap();
    format!("{:032x}", u128::from_le_bytes(bytes))
}
fn term(cols: u16) -> Terminal {
    Terminal::new(GridSize::new(cols, 6).unwrap()).unwrap()
}
fn osc(t: &mut Terminal, field: &str) {
    t.feed(format!("\x1b]{field}\x07").as_bytes());
}

#[test]
fn fragmented_bash_prompt_input_output_cwd_and_marks() {
    let key = token();
    let data = format!(
        "\u{feff}🦊\r\n\x1b]633;P;Cwd=C:\\\\my dir\\x3b中;{key}\x07\
        \x1b]633;A\x07> \x1b]633;B\x1b\\echo 🦊\r\n\
        \x1b]633;F\x07>> \x1b]633;G\x07two\r\n\
        \x1b]633;E;echo 🦊\\x0atwo;{key}\x07\x1b]633;C\x07\
        \x1b]633;SetMark;Id=result;Hidden\x07out\r\n\x1b]633;D;7\x07\
        \x1b]633;P;Cwd=/next\x07\x1b]633;A\x07"
    );
    let mut t = term(20);
    t.set_shell_nonce(key.clone());
    for b in data.as_bytes().chunks(1) {
        t.feed(b);
    }
    let result = t.command_history();
    assert_eq!(
        result["commands"],
        json!([{
            "prompt":[0,1],"input":[2,1],"executed":[0,3],"end":[0,4],
            "command":"echo 🦊\ntwo","trusted":true,"cwd":"C:\\my dir;中","cwdTrusted":true,
            "protocol":633,"exit":7,"spans":[{"right":false,"start":[0,2],"end":[3,2]}]
        }])
    );
    assert_eq!(result["active"]["prompt"], json!([0, 4]));
    assert_eq!(result["cwd"], "/next");
    assert_eq!(result["cwdTrusted"], false);
    assert_eq!(
        result["marks"],
        json!([{"id":"result","hidden":true,"at":[0,3]}])
    );
    assert!(!result.to_string().contains(&key));
    let mut whole = term(20);
    whole.set_shell_nonce(key);
    whole.feed(data.as_bytes());
    assert_eq!(result, whole.command_history());
}

#[test]
fn recorded_powershell_fields_and_unknown_or_empty_exit() {
    let mut t = term(40);
    for op in [
        "P;HasRichCommandDetection=True",
        r"P;ContinuationPrompt=More\x3b> ",
        "P;IsWindows=True",
    ] {
        osc(&mut t, &format!("633;{op}"));
    }
    for status in ["D;1", "D;0", "D", "D;0junk", "D;-9", "D;0;1"] {
        for op in [
            "A",
            r"P;Cwd=C:\x5c中文\x3b",
            "B",
            r"E;echo '中文\x3bok'\x0asecond;",
            "C",
            status,
        ] {
            osc(&mut t, &format!("633;{op}"));
        }
    }
    for op in ["A", "B", "E;", "C", "D", "A", "B", "D"] {
        osc(&mut t, &format!("633;{op}"));
    }
    assert_eq!(t.command_history()["continuationPrompt"], "More;> ");
    osc(&mut t, r"633;P;ContinuationPrompt=\x1b[31m>\x1b[0m ");
    let records = t.command_history();
    assert_eq!(records["continuationPrompt"], "> ");
    let list = records["commands"].as_array().unwrap();
    assert_eq!(list.len(), 8);
    assert_eq!(list[0]["command"], "echo '中文;ok'\nsecond");
    assert_eq!(list[0]["cwd"], "C:\\中文;");
    assert_eq!(
        list.iter().map(|c| c["exit"].clone()).collect::<Vec<_>>(),
        json!([1, 0, null, null, -9, null, null, null])
            .as_array()
            .unwrap()
            .clone()
    );
    assert!(list
        .iter()
        .all(|c| c["trusted"] == false && c["cwdTrusted"] == false));
    assert_eq!(list[6]["command"], "");
    assert!(list[7]["executed"].is_null());
}

#[test]
fn forged_mixed_interrupted_and_out_of_order_cannot_promote() {
    let mut a = term(16);
    let mut b = term(16);
    let key = token();
    a.set_shell_nonce(key.clone());
    b.set_shell_nonce(token());
    for t in [&mut a, &mut b] {
        for op in [
            "633;B",
            "633;D;1",
            "633;A",
            "633;B",
            "633;C",
            "133;D;1",
            "633;A",
            "633;B",
            "633;C",
            "633;C",
            "633;D;0",
            "633;A",
            "633;B",
            "633;F",
            "633;I",
            "633;A",
            "633;B",
            "633;E;unexecuted",
            "633;D;0",
            "633;A",
            "633;B",
            "633;E;first",
            "633;E;second",
            "633;C",
            "633;D;1",
            "633;A",
            "633;B",
        ] {
            osc(t, op);
        }
        t.feed(b"\x1b]633;E;bad\x18");
        osc(t, "633;C");
        osc(t, "633;D;1");
        assert_eq!(t.command_history()["commands"], json!([]));
        for suffix in [key.clone(), format!("{key};extra"), token()] {
            for op in [
                "633;A",
                &format!("633;P;Cwd=/p;{suffix}"),
                "633;B",
                "633;C",
                &format!("633;E;command;{suffix}"),
                "633;D;0",
            ] {
                osc(t, op);
            }
        }
    }
    let history = a.command_history();
    assert_eq!(history["commands"][0]["trusted"], true);
    assert_eq!(history["commands"][0]["cwdTrusted"], true);
    for i in 1..3 {
        assert_eq!(history["commands"][i]["trusted"], false);
        assert_eq!(history["commands"][i]["cwdTrusted"], false);
    }
    assert!(b.command_history()["commands"]
        .as_array()
        .unwrap()
        .iter()
        .all(|c| c["trusted"] == false && c["cwdTrusted"] == false));
    osc(&mut a, "633;A");
    a.finish();
    assert!(a.command_history()["active"].is_null());
    a.feed(b"\x1bc");
    assert_eq!(a.command_history(), term(16).command_history());
}

#[test]
fn weak_paths_right_prompts_and_alternate_screen() {
    let mut t = term(16);
    for (message, path) in [
        ("7;file://host/home/%E4%B8%AD%20x", "/home/中 x"),
        (r"9;9;C:\src", r"C:\src"),
        (r"1337;CurrentDir=/a\x20", r"/a\x20"),
    ] {
        osc(&mut t, message);
        for op in ["133;A", "133;B", "133;C", "133;D;4"] {
            osc(&mut t, op);
        }
        let h = t.command_history();
        let cmd = h["commands"].as_array().unwrap().last().unwrap();
        assert_eq!(cmd["cwd"], path);
        assert_eq!(cmd["cwdTrusted"], false);
        assert_eq!(cmd["trusted"], false);
    }
    t.feed(b"\x1b]633;A\x07>\x1b]633;B\x07\x1b[12G\x1b]633;H\x07abc\x1b]633;I\x07\x1b[2G\x1b]633;C\x07");
    t.feed(b"\x1b[?1049h\x1b]633;A\x07\x1b]633;SetMark\x07");
    assert_eq!(t.command_history()["commands"], json!([]));
    t.feed(b"\x1b[?1049l\x1b]633;D;0\x07\x1b]1337;SetMark\x07");
    let h = t.command_history();
    assert_eq!(h["marks"].as_array().unwrap().len(), 1);
    assert_eq!(
        h["commands"][3]["spans"],
        json!([{"right":true,"start":[11,0],"end":[14,0]}])
    );
}

#[test]
fn reflow_merges_splits_and_expires_without_rebinding() {
    let mut t = term(4);
    t.feed("ab\x1b]633;A\x07中>\x1b]633;B\x07x\x1b]633;SetMark;Id=x\x07y\r\n\x1b]633;E;xy\x07\x1b]633;C\x07z\r\n\x1b]633;D;0\x07".as_bytes());
    for (cols, x, y) in [(4, 1, 1), (10, 5, 0), (3, 0, 2), (10, 5, 0)] {
        t.resize(GridSize::new(cols, 6).unwrap()).unwrap();
        let h = t.command_history();
        let [px, py] = if cols == 3 { [0, 1] } else { [2, 0] };
        assert_eq!(h["commands"][0]["prompt"], json!([px, py]));
        assert_eq!(
            t.screen().buffer_line(py).unwrap().cells()[px].character,
            Some('中')
        );
        assert_eq!(
            t.screen().buffer_line(y).unwrap().cells()[x].character,
            Some('x')
        );
        assert_eq!(h["commands"][0]["input"], json!([x, y]));
        assert_eq!(
            h["marks"][0]["at"],
            json!(if x == 0 { [1, 2] } else { [x + 1, y] })
        );
    }
    t.set_scrollback(1);
    t.feed(b"\r\n\r\n\r\n\r\n\r\n\r\n\r\n\r\n");
    t.resize(GridSize::new(8, 6).unwrap()).unwrap();
    assert_eq!(t.command_history()["commands"], json!([]));
    assert_eq!(t.command_history()["marks"], json!([]));
}

#[test]
fn bounded_repeated_events_and_unfinished_spans() {
    let mut t = term(8);
    for i in 0..140 {
        for op in [
            "633;A",
            "633;B",
            "633;C",
            &format!("633;D;{i}"),
            &format!("633;SetMark;Id={i}"),
        ] {
            osc(&mut t, op);
        }
    }
    let h = t.command_history();
    assert_eq!(h["commands"].as_array().unwrap().len(), 128);
    assert_eq!(h["commands"][0]["exit"], 12);
    assert_eq!(h["marks"].as_array().unwrap().len(), 128);
    assert_eq!(h["marks"][0]["id"], "12");
    osc(&mut t, "633;A");
    osc(&mut t, "633;B");
    for _ in 0..17 {
        osc(&mut t, "633;F");
        osc(&mut t, "633;G");
    }
    assert!(t.command_history()["active"].is_null());
}

#[test]
fn recorded_bash_matches_pinned_xterm_at_every_osc() {
    let fixture: serde_json::Value =
        serde_json::from_str(include_str!("parity-ter-15-commands-bash.json")).unwrap();
    let stream = fixture["stream"].as_str().unwrap().as_bytes();
    let events = fixture["xterm"].as_array().unwrap();
    assert_eq!(events.len(), 33);
    let mut t = Terminal::new(GridSize::new(80, 24).unwrap()).unwrap();
    let mut index = 0;
    for chunk in stream.split_inclusive(|&b| b == 7) {
        t.feed(chunk);
        if chunk.last() != Some(&7) {
            continue;
        }
        let (x, y) = t.screen().cursor();
        let event = &events[index];
        let point = &event[1];
        assert_eq!(point, &json!([x, t.screen().base() + y]), "event {index}");
        let h = t.command_history();
        let field = event[0].as_str().unwrap().split(';').next().unwrap();
        match field {
            "A" => assert_eq!(&h["active"]["prompt"], point),
            "B" => assert_eq!(&h["active"]["input"], point),
            "C" => assert_eq!(&h["active"]["executed"], point),
            "D" => assert_eq!(
                &h["commands"].as_array().unwrap().last().unwrap()["end"],
                point
            ),
            "F" => assert_eq!(&h["active"]["spans"][0]["start"], point),
            "G" => assert_eq!(&h["active"]["spans"][0]["end"], point),
            _ => {}
        }
        index += 1;
    }
    assert_eq!(index, events.len());
    let h = t.command_history();
    let records = h["commands"].as_array().unwrap();
    assert_eq!(records.len(), 4);
    for (i, (command, exit)) in [
        ("false", Some(1)),
        ("echo 'one;two'", Some(0)),
        ("", None),
        ("echo 'continued\nline'", Some(0)),
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(records[i]["command"], command);
        assert_eq!(records[i]["exit"], json!(exit));
        assert_eq!(records[i]["cwd"], "<HOME>/dir ; space");
        assert_eq!(records[i]["trusted"], false);
    }
    assert_eq!(h["active"]["command"], "exit 17");
    assert!(h["active"]["end"].is_null());
    for size in [1, 7, 29, 128, stream.len()] {
        let mut replay = Terminal::new(GridSize::new(80, 24).unwrap()).unwrap();
        for part in stream.chunks(size) {
            replay.feed(part);
        }
        assert_eq!(h, replay.command_history());
    }
}
