//! OSC command metadata lives with one parser. Only a matching nonce on
//! the individual field can authenticate it. No command output is copied.
use super::integration::{decode_field, Integration};
use super::{Line, Screen, Terminal};
use serde_json::{json, Value};
use std::collections::{HashMap, VecDeque};
use std::sync::{Arc, Weak};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const LIMIT: usize = 128;
const MAX_SPANS: usize = 16;

#[derive(Default)]
pub(super) struct Commands {
    continuation: Option<String>,
    cwd: Option<Field>,
    active: Option<Record>,
    completed: VecDeque<Record>,
    marks: VecDeque<Mark>,
    // Present only while the session owner requests a batch of history.
    history: Option<VecDeque<Value>>,
}

#[derive(Clone)]
struct Field {
    value: String,
    trusted: bool,
}

struct Mark {
    at: Anchor,
    id: Option<String>,
    hidden: bool,
}

struct Record {
    started: Option<(u64, Instant)>,
    duration: Option<u64>,
    protocol: u16,
    prompt: Anchor,
    input: Option<Anchor>,
    executed: Option<Anchor>,
    end: Option<Anchor>,
    exit: Option<i32>,
    cwd: Option<Field>,
    command: Option<Field>,
    spans: Vec<Span>,
}

struct Span {
    right: bool,
    start: Anchor,
    end: Option<Anchor>,
}

struct Anchor {
    line: Weak<()>,
    x: usize,
}

impl Anchor {
    fn new(line: &mut Line, x: usize) -> Self {
        let id = line.marker.get_or_insert_with(|| Arc::new(()));
        Self {
            line: Arc::downgrade(id),
            x,
        }
    }

    fn capture(screen: &mut Screen) -> Self {
        let (x, y) = screen.cursor();
        Self::new(&mut screen.page.lines[y], x)
    }

    fn position(&self, rows: &HashMap<*const (), usize>) -> Option<[usize; 2]> {
        Some([self.x, *rows.get(&self.line.as_ptr())?])
    }
}

// Reflow may split a single source line or merge multiple marked lines.
// Resolve each anchor exactly once against the destination cell, before
// giving up the source token. Same-width scrolling needs no remapping.
pub(super) struct Remap<'a>(HashMap<*const (), Vec<&'a mut Anchor>>);

pub(super) struct Pending<'a>(Vec<&'a mut Anchor>);

impl<'a> Remap<'a> {
    pub fn take(&mut self, line: &Line) -> Pending<'a> {
        let mut anchors = line
            .marker
            .as_ref()
            .and_then(|id| self.0.remove(&Arc::as_ptr(id)))
            .unwrap_or_default();
        anchors.sort_unstable_by_key(|a| std::cmp::Reverse(a.x));
        Pending(anchors)
    }
}

impl Pending<'_> {
    pub fn through(&mut self, column: usize, row: &mut Line, x: usize) {
        while self.0.last().is_some_and(|a| a.x <= column) {
            *self.0.pop().unwrap() = Anchor::new(row, x);
        }
    }

    pub fn truncate(self, cols: usize) {
        for a in self.0 {
            if a.x > cols {
                a.line = Weak::new();
            }
        }
    }
}

impl Commands {
    pub fn remap(&mut self) -> Remap<'_> {
        let mut map = HashMap::<_, Vec<_>>::new();
        for record in self.completed.iter_mut().chain(&mut self.active) {
            for a in std::iter::once(&mut record.prompt)
                .chain(&mut record.input)
                .chain(&mut record.executed)
                .chain(&mut record.end)
                .chain(
                    record
                        .spans
                        .iter_mut()
                        .flat_map(|s| std::iter::once(&mut s.start).chain(&mut s.end)),
                )
            {
                map.entry(a.line.as_ptr()).or_default().push(a);
            }
        }
        for mark in &mut self.marks {
            map.entry(mark.at.line.as_ptr())
                .or_default()
                .push(&mut mark.at);
        }
        Remap(map)
    }

    pub fn interrupt(&mut self) {
        self.active = None;
    }

    fn set_directory(&mut self, next: Option<Field>) {
        if text(&self.cwd) != text(&next) {
            if let (Some(events), Some(value)) = (&mut self.history, text(&next)) {
                push(events, json!({"cwd":value}));
            }
        }
        self.cwd = next;
    }

    pub fn handle(
        &mut self,
        screen: &mut Screen,
        code: u16,
        data: &str,
        integration: &Integration,
    ) {
        if screen.alternate() {
            return;
        }
        let mut fields = data.split(';');
        let op = fields.next().unwrap_or_default();
        match (code, op) {
            (633 | 1337, "SetMark") => {
                let mut mark = Mark {
                    at: Anchor::capture(screen),
                    id: None,
                    hidden: false,
                };
                for field in fields {
                    if let Some(id) = field.strip_prefix("Id=") {
                        mark.id = Some(id.to_owned());
                    }
                    mark.hidden |= field == "Hidden";
                }
                push(&mut self.marks, mark);
                return;
            }
            (633, "P") => {
                match fields.next().and_then(|s| s.split_once('=')) {
                    Some(("Cwd", dir)) => {
                        self.set_directory(
                            field(dir, fields, integration).filter(|dir| !dir.value.is_empty()),
                        );
                    }
                    Some(("ContinuationPrompt", raw)) => {
                        self.continuation = decode_field(raw).map(|s| plain_prompt(&s));
                    }
                    _ => {}
                }
                return;
            }
            (633 | 133, "A") => {
                self.active = Some(Record {
                    started: None,
                    duration: None,
                    protocol: code,
                    prompt: Anchor::capture(screen),
                    input: None,
                    executed: None,
                    end: None,
                    exit: None,
                    cwd: None,
                    command: None,
                    spans: Vec::new(),
                });
                return;
            }
            (633 | 133, "B" | "C" | "D") | (633, "E" | "F" | "G" | "H" | "I") => {}
            _ => {
                let value = match code {
                    7 if op.starts_with("file://") => uri_path(op),
                    9 if op == "9" => fields.next().map(str::to_owned),
                    1337 if op.starts_with("CurrentDir=") => {
                        Some(op["CurrentDir=".len()..].to_owned())
                    }
                    _ => return,
                };
                self.set_directory(
                    value
                        .filter(|v| !v.is_empty() && !v.contains(char::is_control))
                        .map(|value| Field {
                            value,
                            trusted: false,
                        }),
                );
                return;
            }
        }

        // Take before advancing. Missing, mismatched or duplicate boundaries
        // discard this partial record; they can never complete the next one.
        let Some(mut r) = self.active.take() else {
            return;
        };
        if r.protocol != code || r.prompt.line.strong_count() == 0 {
            return;
        }
        let open = r.spans.last().is_some_and(|s| s.end.is_none());
        let editing = r.input.is_some() && r.executed.is_none();
        match op {
            "B" if r.input.is_none() && !open => {
                r.input = Some(Anchor::capture(screen));
                r.cwd = self.cwd.clone();
            }
            "E" if r.input.is_some() && !open && r.command.is_none() => {
                let Some(cmd) = fields.next().and_then(|v| field(v, fields, integration)) else {
                    return;
                };
                r.command = Some(cmd);
            }
            "F" | "H"
                if !open
                    && r.executed.is_none()
                    && (editing || op == "H")
                    && r.spans.len() < MAX_SPANS =>
            {
                r.spans.push(Span {
                    right: op == "H",
                    start: Anchor::capture(screen),
                    end: None,
                });
            }
            "G" | "I" if open => {
                let span = r.spans.last_mut().unwrap();
                if span.right != (op == "I") {
                    return;
                }
                span.end = Some(Anchor::capture(screen));
            }
            "C" if editing && !open => {
                r.executed = Some(Anchor::capture(screen));
                let utc = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis();
                r.started = Some((utc as u64, Instant::now()));
            }
            "D" if r.input.is_some() && !open => {
                // Empty/cancelled input may get D without C. Never promote a
                // command lacking an execution boundary to trusted history.
                if r.executed.is_none() && (r.command.is_some() || data != "D") {
                    return;
                }
                r.exit = fields
                    .next()
                    .and_then(|v| v.parse().ok())
                    .filter(|_| fields.next().is_none());
                r.end = Some(Anchor::capture(screen));
                r.duration = r
                    .started
                    .map(|(_, clock)| clock.elapsed().as_millis() as u64);
                if let (Some(events), Some(command), Some(_)) =
                    (&mut self.history, text(&r.command), &r.executed)
                {
                    if !command.trim().is_empty() {
                        push(events, json!({"command":command}));
                    }
                }
                push(&mut self.completed, r);
                return;
            }
            _ => return,
        }
        self.active = Some(r);
    }
}

fn push<T>(list: &mut VecDeque<T>, value: T) {
    if list.len() == LIMIT {
        list.pop_front();
    }
    list.push_back(value);
}

fn field(
    raw: &str,
    mut fields: std::str::Split<'_, char>,
    integration: &Integration,
) -> Option<Field> {
    let value = decode_field(raw)?;
    let trusted = integration.authenticates(fields.next()) && fields.next().is_none();
    Some(Field { value, trusted })
}

fn plain_prompt(s: &str) -> String {
    static HIDDEN: std::sync::OnceLock<regex::Regex> = std::sync::OnceLock::new();
    let hidden = HIDDEN.get_or_init(|| {
        regex::Regex::new(
        r"\\\[.*?\\\]|\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|[\x00-\x1f\x7f]"
    ).unwrap()
    });
    hidden.replace_all(s, "").into_owned()
}

fn uri_path(uri: &str) -> Option<String> {
    let (_, path) = uri.strip_prefix("file://")?.split_once('/')?;
    let mut bytes = path.split(['?', '#']).next()?.bytes();
    let mut decoded = vec![b'/'];
    while let Some(b) = bytes.next() {
        decoded.push(if b == b'%' {
            let mut digit = || char::from(bytes.next()?).to_digit(16);
            (digit()? * 16 + digit()?) as u8
        } else {
            b
        });
    }
    String::from_utf8(decoded).ok()
}

fn text(field: &Option<Field>) -> Option<&str> {
    field.as_ref().map(|f| f.value.as_str())
}
fn trusted(field: &Option<Field>) -> bool {
    field.as_ref().is_some_and(|f| f.trusted)
}

impl Record {
    fn snapshot(
        &self,
        rows: &HashMap<*const (), usize>,
        decoration: Option<&Screen>,
    ) -> Option<Value> {
        let prompt = self.prompt.position(rows)?;
        let mut last = prompt;
        let mut next = |a: &Option<Anchor>| {
            let Some(a) = a else { return Some(None) };
            let p = a.position(rows)?;
            if (p[1], p[0]) < (last[1], last[0]) {
                return None;
            }
            last = p;
            Some(Some(p))
        };
        let input = next(&self.input)?;
        let executed = next(&self.executed)?;
        let end = next(&self.end)?;
        let mut spans = Vec::new();
        for span in &self.spans {
            let start = span.start.position(rows)?;
            let to = match &span.end {
                None => None,
                Some(a) => {
                    let p = a.position(rows)?;
                    if (p[1], p[0]) < (start[1], start[0]) {
                        return None;
                    }
                    Some(p)
                }
            };
            if decoration.is_none() {
                spans.push(json!({"right":span.right,"start":start,"end":to}));
            }
        }
        // A compact frame has no text, mark ids, directory or nonce.
        // Index completed records in precisely the order of the full query.
        if let Some(screen) = decoration {
            let status = match (end, executed, self.exit) {
                (None, Some(_), _) => "running",
                (Some(_), _, Some(0)) => "success",
                (Some(_), _, Some(_)) => "error",
                _ => "unknown",
            };
            let mut item = json!({"row":input.map(|p|p[1]),"status":status,"exit":self.exit,
                "start":self.started.map(|s|s.0),"duration":self.duration});
            if let (Some(input), Some(_), Some(end)) = (input, executed, end) {
                // Strip empty leading prompt rows. Keep the half-open range
                // in buffer coordinates so scrolling needs no text query.
                let mut start = prompt[1];
                while start < input[1]
                    && screen
                        .buffer_line(start)
                        .is_some_and(|line| line.cells().iter().all(|c| c.character.is_none()))
                {
                    start += 1;
                }
                if (1..=200).contains(&(end[1] - start)) {
                    item["guide"] = json!([start, end[1]]);
                }
            }
            return Some(item);
        }
        Some(json!({
            "protocol":self.protocol,"prompt":prompt,"input":input,"executed":executed,"end":end,
            "command":text(&self.command),"trusted":trusted(&self.command) && executed.is_some(),
            "cwd":text(&self.cwd),"cwdTrusted":trusted(&self.cwd),"exit":self.exit,"spans":spans
        }))
    }
}

/// Only geometry and a normalized lookup key for ignored commands. Never
/// forward raw shell metadata, working directories or nonces to renderers.
#[derive(Debug)]
pub struct StickyCommand {
    pub start: usize,
    pub count: usize,
    pub end: Option<usize>,
    pub key: Option<[u8; 32]>,
}

impl Record {
    fn sticky(&self, screen: &Screen, rows: &HashMap<*const (), usize>) -> Option<StickyCommand> {
        use sha2::{Digest, Sha256};
        let top = screen.viewport();
        let mut start = self.prompt.position(rows)?[1];
        let [x, input] = self.input.as_ref()?.position(rows)?;
        let [col, executed] = self.executed.as_ref()?.position(rows)?;
        if start > input || input > executed {
            return None;
        }
        let blank = |line: &Line| {
            line.cells()
                .iter()
                .all(|c| matches!(c.character, None | Some(' ')))
        };
        while start < input && blank(screen.buffer_line(start)?) {
            start += 1;
        }
        let after = executed + usize::from(col > 0);
        if top <= start || after <= start {
            return None;
        }
        let (cx, cy) = screen.cursor();
        let end = if let Some(marker) = &self.end {
            let row = marker.position(rows)?[1];
            let last = row.min(screen.base() + cy);
            if row < executed || top >= last {
                return None;
            }
            Some(last)
        } else {
            if top == screen.base() && cy + 1 == screen.rows() {
                let line = screen.line(cy)?;
                let prefix = |s: &str| {
                    line.cells()
                        .iter()
                        .take(s.len())
                        .map(|c| c.character.unwrap_or(' '))
                        .eq(s.chars())
                };
                if (cx == 1 && prefix(":")) || (cx == 5 && prefix("(END)")) {
                    return None;
                }
            }
            None
        };
        let count = after - start;
        if (start..start + count.min(10)).all(|y| screen.buffer_line(y).is_none_or(blank)) {
            return None;
        }
        // OSC 133 can omit command text. For a single input row use only
        // its typed cells, excluding the prompt and the following output.
        let fallback;
        let command = if let Some(value) = text(&self.command) {
            Some(value)
        } else if after == input + 1 {
            let cells = screen.buffer_line(input)?.cells();
            let right = if col == 0 { cells.len() } else { col };
            fallback = cells
                .get(x..right)?
                .iter()
                .filter_map(|c| c.character)
                .collect::<String>();
            Some(fallback.as_str())
        } else {
            None
        };
        let key = command
            .filter(|s| !s.is_empty())
            .map(|s| Sha256::digest(s.trim().to_lowercase().as_bytes()).into());
        Some(StickyCommand {
            start,
            count,
            end,
            key,
        })
    }
}

impl Terminal {
    /// Collect only shell-reported changes, never input bytes, environment or
    /// output. Draining here keeps history out of snapshots and detached views.
    pub fn feed_with_history(&mut self, data: &[u8]) -> VecDeque<Value> {
        self.parser.commands.history = Some(VecDeque::new());
        self.feed(data);
        self.parser.commands.history.take().unwrap_or_default()
    }

    fn command_rows(&self) -> HashMap<*const (), usize> {
        let state = &self.parser.commands;
        let mut rows = HashMap::new();
        if !self.screen.alternate()
            && (state.active.is_some() || !state.completed.is_empty() || !state.marks.is_empty())
        {
            for y in 0..self.screen.base() + self.screen.rows() {
                if let Some(id) = self.screen.buffer_line(y).and_then(|l| l.marker.as_ref()) {
                    if Arc::weak_count(id) != 0 {
                        rows.insert(Arc::as_ptr(id), y);
                    }
                }
            }
        }
        rows
    }

    /// At most 128 completed commands, one active input and 128 visible marks.
    /// Same row resolution and eviction rules as the content-scoped query.
    pub fn command_decorations(&self) -> Vec<Value> {
        self.command_overlays().0
    }

    /// Resolve buffer anchors once for the gutter, ruler and sticky header.
    pub fn command_overlays(&self) -> (Vec<Value>, Option<StickyCommand>) {
        let state = &self.parser.commands;
        let rows = self.command_rows();
        let mut out = Vec::new();
        if rows.is_empty() {
            return (out, None);
        }
        let top = self.screen.viewport();
        let sticky = state
            .active
            .iter()
            .chain(state.completed.iter().rev())
            .find(|r| r.prompt.position(&rows).is_some_and(|p| p[1] <= top))
            .and_then(|r| r.sticky(&self.screen, &rows));
        for r in &state.completed {
            if let Some(mut d) = r.snapshot(&rows, Some(&self.screen)) {
                d["index"] = json!(out.len());
                out.push(d);
            }
        }
        if let Some(d) = state
            .active
            .as_ref()
            .filter(|r| r.input.is_some())
            .and_then(|r| r.snapshot(&rows, Some(&self.screen)))
        {
            out.push(d);
        }
        for mark in state.marks.iter().filter(|m| !m.hidden) {
            if let Some([_, row]) = mark.at.position(&rows) {
                out.push(json!({"row":row,"status":"mark"}));
            }
        }
        (out, sticky)
    }

    /// On demand only. Half-open [column, absolute buffer row] boundaries
    /// include pending wrap. An evicted boundary invalidates the whole range.
    pub fn command_history(&self) -> Value {
        let state = &self.parser.commands;
        let rows = self.command_rows();
        let commands: Vec<_> = state
            .completed
            .iter()
            .filter_map(|r| r.snapshot(&rows, None))
            .collect();
        let active = state.active.as_ref().and_then(|r| r.snapshot(&rows, None));
        let marks: Vec<_> = state
            .marks
            .iter()
            .filter_map(|m| {
                let at = m.at.position(&rows)?;
                Some(json!({"at":at,"id":m.id,"hidden":m.hidden}))
            })
            .collect();
        json!({"commands":commands,"active":active,"marks":marks,
            "continuationPrompt":state.continuation,"cwd":text(&state.cwd),"cwdTrusted":trusted(&state.cwd)})
    }
}
