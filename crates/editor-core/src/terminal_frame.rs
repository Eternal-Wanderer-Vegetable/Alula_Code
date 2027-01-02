//! Only changed rows cross the ABI. Offsets in row text use UTF-16 code units.
use editor_terminal::{
    vt::{
        Cell, Color, Line, MouseEncoding, MouseTracking, Palette, Rendition, ShellProtocol,
        Terminal,
    },
    GridSize,
};
use serde_json::{json, Value};

pub(super) struct Frame {
    pub vt: Terminal,
    previous: Vec<(bool, Vec<Cell>)>,
    palette: Option<(Palette, u32)>,
    revision: u64,
    content: u64,
}

fn color(color: Color) -> i32 {
    match color {
        Color::Default => -1,
        Color::Indexed(i) => i32::from(i),
        Color::Rgb([r, g, b]) => i32::from_be_bytes([1, r, g, b]),
    }
}

fn style_run(end: usize, s: Rendition) -> [i32; 4] {
    let flags = [
        s.bold,
        s.dim,
        s.italic,
        s.underline,
        s.blink,
        s.inverse,
        s.invisible,
        s.strike,
    ]
    .into_iter()
    .enumerate()
    .fold(0, |acc, (i, b)| acc | (i32::from(b) << i));
    [end as i32, flags, color(s.foreground), color(s.background)]
}

fn row(y: usize, line: &Line) -> Value {
    let map = line.text_map();
    // Group adjacent cells of identical style. Color tags are -1 default,
    // 0..255 palette or 0x01RRGGBB. The end column is exclusive.
    let mut styles: Vec<[i32; 4]> = Vec::new();
    for (x, c) in line.cells().iter().enumerate() {
        let run = style_run(x + 1, c.style);
        if let Some(last) = styles.last_mut().filter(|last| last[1..] == run[1..]) {
            last[0] = run[0];
        } else {
            styles.push(run);
        }
    }
    let spans: Vec<_> = map
        .hits()
        .iter()
        .map(|h| [h.columns.start, h.columns.end, h.utf16.start, h.utf16.end])
        .collect();
    json!({"row":y,"printed":line.printed_columns(),"wrapped":line.wrapped(),"text":map.text(),"styles":styles,"spans":spans})
}

impl Frame {
    pub fn size(cols: u16, rows: u16) -> Result<GridSize, &'static str> {
        if cols > 512 || rows > 256 || usize::from(cols) * usize::from(rows) > 32768 {
            return Err("GridTooLarge");
        }
        GridSize::new(cols, rows).map_err(|_| "InvalidSize")
    }

    pub fn new(size: GridSize) -> Result<Self, &'static str> {
        Ok(Self {
            vt: Terminal::new(size).map_err(|_| "InvalidSize")?,
            previous: Vec::new(),
            palette: None,
            revision: 0,
            content: 0,
        })
    }

    pub fn update(&mut self, full: bool) -> Value {
        self.content += 1;
        self.render(full)
    }

    /// A scroll affects projection only. Every other update invalidates old
    /// absolute coordinates, even if the viewport has the same dimensions.
    pub fn scroll(&mut self, lines: i32) -> Value {
        self.vt.scroll_lines(lines as isize);
        self.render(false)
    }

    pub fn commands(&self, content: u64) -> Result<Value, &'static str> {
        if content != self.content {
            return Err("StaleCommands");
        }
        let mut history = self.vt.command_history();
        history["event"] = json!("commands");
        history["content"] = json!(content);
        Ok(history)
    }

    pub fn find(
        &self,
        content: u64,
        query: &str,
        regex: bool,
        whole: bool,
        sensitive: bool,
    ) -> Result<Value, &'static str> {
        if content != self.content {
            return Err("StaleSelection");
        }
        let result = self
            .vt
            .screen()
            .find_matches(query, regex, whole, sensitive);
        Ok(match result {
            Ok(r) => {
                json!({"event":"find","content":content,"matches":r.matches,"limited":r.limited})
            }
            Err(e) => json!({"event":"find","content":content,"error":e}),
        })
    }

    pub fn copy_styled(
        &self,
        content: u64,
        from: [usize; 2],
        to: [usize; 2],
        column: bool,
    ) -> Result<Value, &'static str> {
        use editor_terminal::vt::SelectionUnit;
        if content != self.content {
            return Err("StaleSelection");
        }
        let screen = self.vt.screen();
        let unit = if column {
            SelectionUnit::Column
        } else {
            SelectionUnit::Character
        };
        let range = screen
            .selection(from, to, unit, "")
            .ok_or("InvalidSelection")?;
        let copy = screen
            .styled_selection(range, if cfg!(windows) { "\r\n" } else { "\n" })
            .ok_or("SelectionTooLarge")?;
        let styles: Vec<_> = copy
            .runs
            .into_iter()
            .map(|(end, style)| style_run(end, style))
            .collect();
        Ok(json!({"event":"copyStyled","content":content,"text":copy.text,"styles":styles}))
    }

    pub fn selection(
        &self,
        content: u64,
        from: [usize; 2],
        to: [usize; 2],
        unit: &str,
        separators: &str,
        extract: bool,
    ) -> Result<Value, &'static str> {
        use editor_terminal::vt::SelectionUnit;
        if content != self.content {
            return Err("StaleSelection");
        }
        let unit = match unit {
            "character" => SelectionUnit::Character,
            "word" => SelectionUnit::Word,
            "line" => SelectionUnit::Line,
            "column" => SelectionUnit::Column,
            "all" => SelectionUnit::All,
            _ => return Err("InvalidSelection"),
        };
        let screen = self.vt.screen();
        let range = screen
            .selection(from, to, unit, separators)
            .ok_or("InvalidSelection")?;
        let text = if extract {
            Some(
                screen
                    .selection_text(range, if cfg!(windows) { "\r\n" } else { "\n" })
                    .ok_or("SelectionTooLarge")?,
            )
        } else {
            None
        };
        Ok(
            json!({"event":"selection","content":content,"start":range.start,"end":range.end,
              "column":range.column,"text":text}),
        )
    }

    fn render(&mut self, full: bool) -> Value {
        let screen = self.vt.screen();
        let mut rows = Vec::new();
        if full {
            self.previous.clear();
        }
        for y in 0..screen.rows() {
            let line = screen.visible_line(y).unwrap();
            if self
                .previous
                .get(y)
                .is_some_and(|(w, cells)| *w == line.wrapped() && cells == line.cells())
            {
                continue;
            }
            rows.push(row(y, line));
            let saved = (line.wrapped(), line.cells().to_vec());
            if y == self.previous.len() {
                self.previous.push(saved);
            } else {
                self.previous[y] = saved;
            }
        }
        self.previous.truncate(screen.rows());
        self.revision += 1;
        let modes = screen.modes();
        let mouse = match modes.mouse {
            MouseTracking::Off => "none",
            MouseTracking::X10 => "x10",
            MouseTracking::Vt200 => "vt200",
            MouseTracking::Drag => "drag",
            MouseTracking::Any => "any",
        };
        let encoding = match modes.mouse_encoding {
            MouseEncoding::Default => "default",
            MouseEncoding::Sgr => "sgr",
            MouseEncoding::SgrPixels => "pixels",
        };
        let palette = self.vt.osc().palette();
        let overrides = self.vt.osc().theme_overrides();
        let colors = if full
            || self
                .palette
                .as_ref()
                .is_none_or(|(old, mask)| old != palette || *mask != overrides)
        {
            self.palette = Some((palette.clone(), overrides));
            let rgb = |[r, g, b]: [u8; 3]| u32::from_be_bytes([255, r, g, b]);
            Some(
                json!({"overrides":overrides,"fg":rgb(palette.foreground),"bg":rgb(palette.background),
                "cursor":rgb(palette.cursor),"indexed":palette.indexed.map(rgb).as_slice()}),
            )
        } else {
            None
        };
        let caps = self.vt.shell_capabilities();
        let protocol = match caps.protocol {
            ShellProtocol::Off => "off",
            ShellProtocol::FinalTerm => "133",
            ShellProtocol::VsCode => "633",
        };
        let (decorations, header) = self.vt.command_overlays();
        let sticky = header.and_then(|h| {
            let n = h.count.min(10).min(screen.rows() * 2 / 5);
            if n == 0 {
                return None;
            }
            let lines: Option<Vec<_>> = (0..n)
                .map(|i| screen.buffer_line(h.start + i).map(|line| row(i, line)))
                .collect();
            Some(json!({"start":h.start,"count":h.count,"end":h.end,"key":h.key,"rows":lines?}))
        });
        json!({"decorations":decorations,"sticky":sticky,
            "links":screen.visible_hyperlinks(),
            "continues":screen.buffer_line(screen.viewport()+screen.rows()).is_some_and(Line::wrapped),
            "integration":{"protocol":protocol,"commands":caps.commands,"rich":caps.rich,
            "marks":caps.marks,"cwd":caps.cwd,"line":caps.command_line,"env":caps.environment},
            "palette":colors,"content":self.content,"revision":self.revision,"full":full,"rows":rows,"height":screen.rows(),"cols":screen.cols(),
            "cursor":screen.cursor(),"title":self.vt.osc().title(),"alternate":screen.alternate(),
            "base":screen.base(),"viewport":screen.viewport(),
            "modes":{"cursor":modes.application_cursor,"keypad":modes.application_keypad,
                "focus":modes.focus,"paste":modes.bracketed_paste,"visible":modes.cursor_visible,
                "mouse":mouse,"encoding":encoding}})
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parity_ter_13_detectlinks_updates_even_for_unchanged_text() {
        let mut f = Frame::new(Frame::size(12, 3).unwrap()).unwrap();
        f.vt.feed("\u{feff}\r\n\x1b]8;;https://old\x07🦊e\u{301}\x1b]8;;\x07".as_bytes());
        let before = f.update(true);
        assert_eq!(before["links"]["runs"], json!([[1, 0, 3, 1]]));
        assert_eq!(before["rows"][1]["spans"][1], json!([2, 3, 2, 4]));
        f.vt.feed("\r\x1b]8;;https://new\x07🦊e\u{301}\x1b]8;;\x07".as_bytes());
        let after = f.update(false);
        assert_eq!(after["links"]["targets"], json!({"2":"https://new"}));
        assert_eq!(after["rows"][0]["row"], 1);
        f.vt.feed(b"\r\x1b[2K");
        assert!(f.update(false)["links"].is_null());
        f.vt.feed(b"abcdefghijklmnopqrstuvwxy");
        assert_eq!(f.scroll(-1)["continues"], true);
    }
    #[test]
    fn parity_ter_16_sticky_projects_bounded_styled_utf16_rows() {
        let mut f = Frame::new(Frame::size(24, 6).unwrap()).unwrap();
        f.vt.feed("\u{feff}\r\n\x1b]633;A\x07\x1b[31m🦊\x1b[m\r\nx\r\n> \x1b]633;B\x07ok\r\n\x1b]633;E;private\x07\x1b]633;C\x07".as_bytes());
        f.vt.feed(b"1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n");
        let view = f.update(true);
        let h = &view["sticky"];
        assert_eq!(h["count"], 3);
        assert_eq!(h["key"].as_array().unwrap().len(), 32);
        assert_eq!(h["rows"].as_array().unwrap().len(), 2);
        assert_eq!(h["rows"][0]["spans"][0], json!([0, 2, 0, 2]));
        assert_eq!(h["rows"][0]["styles"][0][2], 1);
        assert!(!view.to_string().contains("private"));
        assert!(f.scroll(-100)["sticky"].is_null());
        assert_eq!(f.scroll(100)["sticky"], *h);
        f.vt.feed(b"\x1b[?1049h");
        assert!(f.update(true)["sticky"].is_null());
    }
    #[test]
    fn parity_ter_15_decorations_are_projected_without_input() {
        let mut f = Frame::new(Frame::size(12, 2).unwrap()).unwrap();
        f.vt.feed(b"\x1b]633;A\x07>\x1b]633;B\x07\x1b]633;E;private\x07\x1b]633;C\x07\r\n");
        let frame = f.update(true);
        assert_eq!(frame["decorations"][0]["status"], "running");
        assert!(!frame.to_string().contains("private"));
        f.vt.feed(b"\r\n\x1b]633;D;2\x07");
        let view = f.update(false);
        assert_eq!(view["decorations"][0]["status"], "error");
        assert_eq!(view["decorations"], f.scroll(-1)["decorations"]);
        assert_eq!(view["decorations"][0]["exit"], 2);
        assert!(!view.to_string().contains("private"));
        f.vt.clear_buffer();
        assert_eq!(f.update(true)["decorations"], json!([]));
    }

    #[test]
    fn parity_ter_15_commands_only_on_request_and_for_this_content() {
        let mut frame = Frame::new(Frame::size(16, 3).unwrap()).unwrap();
        let mut bytes = [0u8; 16];
        getrandom::fill(&mut bytes).unwrap();
        let token = format!("{:032x}", u128::from_le_bytes(bytes));
        frame.vt.set_shell_nonce(token.clone());
        frame.vt.feed(format!("\x1b]633;A\x07>\x1b]633;B\x07\x1b]633;E;private;{token}\x07\x1b]633;C\x07\r\n\x1b]633;D;1\x07").as_bytes());
        let view = frame.update(true);
        assert!(!view.to_string().contains("private"));
        assert!(!view.to_string().contains(&token));
        let id = view["content"].as_u64().unwrap();
        frame.scroll(-1);
        let result = frame.commands(id).unwrap();
        assert_eq!(result["commands"][0]["command"], "private");
        assert_eq!(result["commands"][0]["trusted"], true);
        assert!(!result.to_string().contains(&token));
        frame.update(false);
        assert_eq!(frame.commands(id), Err("StaleCommands"));
    }

    #[test]
    fn parity_ter_14_integration_reports_only_capabilities() {
        let mut frame = Frame::new(Frame::size(16, 3).unwrap()).unwrap();
        let mut bytes = [0u8; 16];
        getrandom::fill(&mut bytes).unwrap();
        let token = format!("{:032x}", u128::from_le_bytes(bytes));
        frame.vt.set_shell_nonce(token.clone());
        assert_eq!(frame.update(true)["integration"]["protocol"], "off");
        frame.vt.feed(
            format!("\x1b]633;E;private;{token}\x07\x1b]633;P;Cwd=/private;bad\x07").as_bytes(),
        );
        for state in [frame.update(false), frame.update(true)] {
            assert_eq!(state["integration"]["protocol"], "633");
            assert_eq!(state["integration"]["line"], true);
            assert_eq!(state["integration"]["cwd"], false);
            assert!(!state.to_string().contains("private"));
            assert!(!state.to_string().contains(&token));
        }
    }

    #[test]
    fn parity_ter_10_find_rejects_content_changes_and_preserves_projection() {
        let mut frame = Frame::new(Frame::size(8, 2).unwrap()).unwrap();
        frame.vt.feed("\u{feff}中🦊e\u{301}  \r\nb\r\nc".as_bytes());
        let id = frame.update(true)["content"].as_u64().unwrap();
        let reply = frame.find(id, "🦊e", false, false, true).unwrap();
        assert_eq!(reply["matches"], json!([[2, 0, 4, 0]]));
        assert_eq!(
            frame.find(id, "[", true, false, true).unwrap()["error"],
            "InvalidRegex"
        );
        frame.scroll(-1);
        assert_eq!(frame.find(id, "🦊e", false, false, true).unwrap(), reply);
        frame.vt.feed(b"\x1b[2J\x1b[3J");
        frame.update(false);
        assert_eq!(
            frame.find(id, "b", false, false, true),
            Err("StaleSelection")
        );
    }

    #[test]
    fn parity_ter_11_copy_styles_and_stale_frame() {
        let mut frame = Frame::new(Frame::size(12, 2).unwrap()).unwrap();
        frame
            .vt
            .feed("\x1b[1;3;4;31m中🦊e\u{301}\x1b[0m!\r\nb\r\nc".as_bytes());
        let id = frame.update(true)["content"].as_u64().unwrap();
        let copied = frame.copy_styled(id, [1, 0], [0, 1], false).unwrap();
        let newline = if cfg!(windows) { "\r\n" } else { "\n" };
        assert_eq!(copied["text"], format!("中🦊e\u{301}!{newline}b"));
        assert_eq!(
            copied["styles"],
            json!([[5, 13, 1, -1], [7 + newline.len(), 0, -1, -1]])
        );
        assert_eq!(
            frame.copy_styled(id, [12, 0], [0, 1], true),
            Err("InvalidSelection")
        );
        frame.update(false);
        assert_eq!(
            frame.copy_styled(id, [1, 0], [0, 1], true),
            Err("StaleSelection")
        );
    }

    #[test]
    fn parity_ter_11_selection_tracks_content_not_scroll() {
        let mut frame = Frame::new(Frame::size(8, 2).unwrap()).unwrap();
        frame.vt.feed("中🦊e\u{301}  \r\nb\r\nc".as_bytes());
        let initial = frame.update(true);
        let id = initial["content"].as_u64().unwrap();
        let scroll = frame.scroll(-1);
        assert_eq!(scroll["content"], id);
        assert_eq!(scroll["rows"][0]["printed"], 7);
        let selected = frame
            .selection(id, [1, 0], [3, 0], "character", "", true)
            .unwrap();
        assert_eq!(selected["text"], "中🦊");
        assert_eq!(selected["start"], json!([0, 0]));
        assert_eq!(selected["end"], json!([3, 0]));
        assert!(frame
            .selection(id, [0, 0], [0, 1], "line", "", false)
            .unwrap()["text"]
            .is_null());
        assert_eq!(
            frame.selection(id, [8, 0], [0, 0], "column", "", true),
            Err("InvalidSelection")
        );
        frame.vt.feed(b"\x1b[?1049h");
        frame.update(false);
        assert_eq!(
            frame.selection(id, [0, 0], [0, 0], "all", "", true),
            Err("StaleSelection")
        );
    }

    #[test]
    fn parity_ter_09_colors_keep_explicit_defaults_and_reset_by_slot() {
        let mut f = Frame::new(Frame::size(20, 3).unwrap()).unwrap();
        assert_eq!(f.update(true)["palette"]["overrides"], 0);
        f.vt.feed(
            b"\x1b]4;1;#cc0000;15;#eeeeec;255;#112233\x07\x1b]10;#ffffff;#000000;#ffffff\x07",
        );
        let mask = (1 << 1) | (1 << 15) | (7 << 16);
        assert_eq!(f.update(false)["palette"]["overrides"], mask);
        f.vt.feed(b"\x1b]4;3;?\x07\x1b]10;bad-color\x07");
        assert!(f.update(false)["palette"].is_null());
        f.vt.feed(b"\x1b]104;1\x07\x1b]111\x07");
        assert_eq!(
            f.update(false)["palette"]["overrides"],
            (1 << 15) | (5 << 16)
        );
        f.vt.feed(b"\x1b]104\x07\x1b]110\x07\x1b]112\x07");
        assert_eq!(f.update(false)["palette"]["overrides"], 0);
        f.vt.feed("\u{feff}😀e\u{301}\r\n中".as_bytes());
        let snapshot = f.update(true);
        assert_eq!(
            snapshot["rows"][1]["text"].as_str().unwrap().trim_end(),
            "中"
        );
        let first = &snapshot["rows"][0];
        let text = first["text"].as_str().unwrap();
        assert!(text.contains("😀e\u{301}"));
        assert_eq!(
            first["spans"].as_array().unwrap().last().unwrap()[3],
            text.encode_utf16().count()
        );
    }

    #[test]
    fn parity_ter_09_viewport_deltas_follow_history_and_palette() {
        let mut f = Frame::new(Frame::size(12, 3).unwrap()).unwrap();
        let initial = f.update(true);
        assert_eq!(initial["palette"]["indexed"].as_array().unwrap().len(), 256);
        f.vt.feed("one\r\ntwo\r\nthree\r\nfour".as_bytes());
        let live = f.update(false);
        assert_eq!(live["base"], 1);
        assert!(live["palette"].is_null());
        f.vt.scroll_lines(-1);
        let back = f.update(false);
        assert_eq!(back["viewport"], 0);
        assert_eq!(back["rows"][0]["text"], "one         ");
        f.vt.scroll_lines(-100);
        assert_eq!(f.update(false)["rows"], json!([]));
        f.vt.feed(b"\x1b]4;1;#123456\x07");
        let recolored = f.update(false);
        assert_eq!(recolored["palette"]["indexed"][1], 0xff123456u32);
        assert_eq!(recolored["rows"], json!([]));
        f.vt.scroll_lines(100);
        assert_eq!(f.update(false)["viewport"], 1);
    }

    #[test]
    fn fragmented_and_coalesced_bytes_have_identical_rows() {
        let size = Frame::size(24, 3).unwrap();
        let mut split = Frame::new(size).unwrap();
        let mut whole = Frame::new(size).unwrap();
        let bytes = "\u{feff}A👩🏾‍💻e\u{301}\r\n中\x1b[31mZ".as_bytes();
        assert_eq!(split.update(true)["rows"].as_array().unwrap().len(), 3);
        for b in bytes {
            split.vt.feed(&[*b]);
        }
        whole.vt.feed(bytes);
        let delta = split.update(false);
        assert_eq!(delta["rows"].as_array().unwrap().len(), 2);
        assert_eq!(delta["rows"][0]["spans"][1], json!([1, 7, 1, 8]));
        assert_eq!(delta["rows"][1]["styles"][1][2], 1);
        assert_eq!(split.update(false)["rows"], json!([]));
        assert_eq!(split.update(true)["rows"], whole.update(true)["rows"]);
        assert!(Frame::size(512, 256).is_err());
    }
}
