//! OSC 8 targets are untrusted metadata. Only the application can decide
//! whether a scheme or destination may be opened.
use super::Screen;
use serde_json::{json, Value};
use std::collections::{BTreeMap, VecDeque};

const MAX_TARGETS: usize = 256;
const MAX_BYTES: usize = 64 * 1024;
const MAX_RUNS: usize = 1024;

#[derive(Default, Debug, PartialEq, Eq)]
pub(super) struct Hyperlinks {
    pub active: u32,
    last: u32,
    bytes: usize,
    targets: VecDeque<String>,
}

impl Hyperlinks {
    pub fn update(&mut self, body: &str) {
        self.active = 0;
        let Some((params, url)) = body.split_once(';') else {
            return;
        };
        if params.chars().any(char::is_control)
            || url.is_empty()
            || url.chars().any(char::is_control)
            || url.encode_utf16().count() > 2048
        {
            return;
        }
        // Never reuse an evicted handle while an old row may still refer to it.
        let Some(id) = self.last.checked_add(1) else {
            return;
        };
        while self.targets.len() >= MAX_TARGETS || self.bytes + url.len() > MAX_BYTES {
            self.bytes -= self.targets.pop_front().unwrap().len();
        }
        self.bytes += url.len();
        self.targets.push_back(url.to_owned());
        self.last = id;
        self.active = id;
    }

    fn target(&self, id: u32) -> Option<&str> {
        let offset = self.last.checked_sub(id)? as usize;
        Some(
            self.targets
                .get(self.targets.len().checked_sub(offset + 1)?)?,
        )
    }
}

impl Screen {
    /// Runs use half-open physical columns and zero-based viewport rows.
    /// Each visible destination is sent only once, regardless of wrapping.
    pub fn visible_hyperlinks(&self) -> Option<Value> {
        if self.links.targets.is_empty() {
            return None;
        }
        let mut targets = BTreeMap::new();
        let mut runs = Vec::new();
        for y in 0..self.rows() {
            let cells = self.visible_line(y)?.cells();
            let mut x = 0;
            while x < cells.len() {
                let start = x;
                let id = cells[x].link;
                x += cells[x].width().max(1);
                if id == 0 {
                    continue;
                }
                while x < cells.len() && cells[x].link == id {
                    x += cells[x].width().max(1);
                }
                let Some(url) = self.links.target(id) else {
                    continue;
                };
                if runs.len() == MAX_RUNS {
                    return None;
                }
                targets.insert(id, url);
                runs.push([y, start, x, id as usize]);
            }
        }
        (!runs.is_empty()).then(|| json!({"runs":runs,"targets":targets}))
    }
}
