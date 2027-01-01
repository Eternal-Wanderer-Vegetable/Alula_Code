//! Scrollback belongs to the primary page. Only full rows are retained.
use super::modes::Page;
use super::{Cell, Line, Screen, Terminal, MAX_CELLS};
use std::collections::VecDeque;
use std::sync::{Arc, Weak};

pub const DEFAULT_SCROLLBACK: usize = 1000;
pub const MAX_SCROLLBACK: usize = 100_000;

#[derive(Debug, PartialEq, Eq)]
pub(super) struct History {
    lines: VecDeque<Line>,
    limit: usize,
    // Distance from the live screen. Zero follows output.
    offset: usize,
    evicted: u64,
    cleared: u64,
}

impl Default for History {
    fn default() -> Self {
        Self {
            lines: VecDeque::new(),
            limit: DEFAULT_SCROLLBACK,
            offset: 0,
            evicted: 0,
            cleared: 0,
        }
    }
}

/// Marker lifetime follows its row, without retaining its text or a session list.
#[derive(Debug, Clone)]
pub struct Marker(Weak<()>);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Scrollback {
    pub requested: usize,
    pub capacity: usize,
    pub retained: usize,
    pub cells: usize,
    pub evicted: u64,
    pub cleared: u64,
}

impl Terminal {
    /// Longest logical line in columns, from the viewport top through the live
    /// bottom. A soft-wrapped line can start above the viewport in scrollback.
    pub fn longest_viewport_line(&self) -> usize {
        let screen = &self.screen;
        let top = screen.viewport();
        let mut row = screen.base() + screen.rows();
        let mut longest = 0;
        while row > top {
            row -= 1;
            let mut line = screen.buffer_line(row).unwrap();
            // Trim erased cells only. A printed space counts, as does the
            // second column of a double-width glyph at the end of the line.
            let mut width = line
                .cells
                .iter()
                .rposition(|cell| cell.character.is_some())
                .map_or(0, |x| x + line.cells[x].width());
            while row > 0 && line.wrapped {
                row -= 1;
                line = screen.buffer_line(row).unwrap();
                width += screen.cols();
            }
            longest = longest.max(width);
        }
        longest
    }

    pub fn set_scrollback(&mut self, lines: usize) {
        self.screen.history.limit = lines;
        self.screen.history.trim(self.screen.cols());
    }

    /// Negative distances move up. The alternate screen has no scrollback.
    pub fn scroll_lines(&mut self, delta: isize) {
        if self.screen.alternate() {
            return;
        }
        let h = &mut self.screen.history;
        h.offset = h
            .offset
            .saturating_add_signed(delta.saturating_neg())
            .min(h.lines.len());
    }
    pub fn scroll_pages(&mut self, pages: isize) {
        self.scroll_lines(pages.saturating_mul(self.screen.rows() as isize - 1));
    }
    pub fn scroll_to_bottom(&mut self) {
        if !self.screen.alternate() {
            self.screen.history.offset = 0;
        }
    }

    /// Remove saved rows only. The active grid and cursor stay put.
    pub fn clear_history(&mut self) {
        self.screen.clear_history();
    }

    /// Workbench clear keeps the cursor row as the first prompt.
    pub fn clear_buffer(&mut self) {
        self.clear_history();
        let page = &mut self.screen.page;
        page.lines.swap(0, page.y);
        page.lines[0].marker = None;
        page.lines[0].wrapped = false;
        for line in page.lines.iter_mut().skip(1) {
            line.clear(false, Cell::default());
        }
        page.y = 0;
        self.screen.can_join = false;
    }

    /// Absolute active-buffer row (history first).
    pub fn mark(&mut self, row: usize) -> Option<Marker> {
        let base = self.screen.base();
        let line = if row < base {
            self.screen.history.lines.get_mut(row)?
        } else {
            self.screen.page.lines.get_mut(row - base)?
        };
        let token = line.marker.get_or_insert_with(|| Arc::new(()));
        Some(Marker(Arc::downgrade(token)))
    }

    pub fn reveal(&mut self, marker: &Marker) -> bool {
        let Some(index) = self.screen.resolve(marker) else {
            return false;
        };
        if !self.screen.alternate() {
            self.screen.history.offset = self.screen.base().saturating_sub(index);
        }
        true
    }
}

impl Screen {
    pub fn scrollback(&self) -> Scrollback {
        let h = &self.history;
        Scrollback {
            requested: h.limit,
            capacity: h.capacity(self.cols()),
            retained: h.lines.len(),
            cells: h.lines.len() * self.cols(),
            evicted: h.evicted,
            cleared: h.cleared,
        }
    }
    pub fn base(&self) -> usize {
        if self.alternate() {
            0
        } else {
            self.history.lines.len()
        }
    }
    pub fn viewport(&self) -> usize {
        self.base().saturating_sub(self.history.offset)
    }
    pub fn buffer_line(&self, index: usize) -> Option<&Line> {
        let base = self.base();
        if index < base {
            self.history.lines.get(index)
        } else {
            self.line(index - base)
        }
    }
    pub fn visible_line(&self, row: usize) -> Option<&Line> {
        if row >= self.rows() {
            return None;
        }
        self.buffer_line(self.viewport() + row)
    }
    pub fn resolve(&self, marker: &Marker) -> Option<usize> {
        let token = marker.0.upgrade()?;
        (0..self.base() + self.rows()).find(|&i| {
            self.buffer_line(i)
                .is_some_and(|line| line.marker.as_ref().is_some_and(|t| Arc::ptr_eq(t, &token)))
        })
    }

    pub(super) fn clear_history(&mut self) {
        if self.alternate() {
            return;
        }
        let h = &mut self.history;
        h.cleared = h.cleared.saturating_add(h.lines.len() as u64);
        h.lines = VecDeque::new();
        h.offset = 0;
    }

    pub(super) fn advance_row(&mut self) {
        let blank = self.style.blank();
        if self.alternate() || self.page.top != 0 {
            self.page.scroll(self.page.top, 1, true, blank);
            return;
        }
        let cols = self.cols();
        let h = &mut self.history;
        let cap = h.capacity(cols);
        let outgoing = self.page.lines.pop_front().unwrap();
        let mut replacement = if h.lines.len() == cap {
            h.evicted = h.evicted.saturating_add(1);
            if cap == 0 {
                outgoing
            } else {
                let old = h.lines.pop_front().unwrap();
                h.lines.push_back(outgoing);
                old
            }
        } else {
            h.lines.push_back(outgoing);
            Line::empty(cols)
        };
        if h.offset != 0 {
            h.offset = (h.offset + 1).min(h.lines.len());
        }
        replacement.clear(false, blank);
        self.page.lines.insert(self.page.bottom, replacement);
    }
}

impl Line {
    fn empty(cols: usize) -> Self {
        Self {
            cells: vec![Cell::default(); cols].into_boxed_slice(),
            wrapped: false,
            marker: None,
        }
    }

    fn content_len(&self, continuation: Option<&Line>) -> usize {
        if let Some(next) = continuation {
            // A double-width character can leave a padding cell at the margin.
            let pad = self.cells.last().unwrap().character.is_none()
                && self.cells.last().unwrap().width() == 1
                && next.cells[0].width() == 2;
            return self.cells.len() - usize::from(pad);
        }
        self.cells
            .iter()
            .rposition(|c| *c != Cell::default())
            .map_or(0, |x| x + 1)
    }
}

impl History {
    fn capacity(&self, cols: usize) -> usize {
        self.limit.min(MAX_SCROLLBACK).min(MAX_CELLS / cols)
    }

    fn trim(&mut self, cols: usize) {
        let excess = self.lines.len().saturating_sub(self.capacity(cols));
        self.lines.drain(..excess);
        self.evicted = self.evicted.saturating_add(excess as u64);
        self.offset = self.offset.min(self.lines.len());
        if excess > 0 {
            self.lines.shrink_to_fit();
        }
    }

    /// Stream complete rows into a bounded deque. In particular, expanding
    /// thousands of short lines to a very wide grid must not allocate them all.
    pub(super) fn reflow(
        &mut self,
        page: &mut Page,
        next: &mut Page,
        commands: &mut super::commands::Commands,
    ) {
        let mut remap = commands.remap();
        let cols = next.cols;
        let rows = next.lines.len();
        let cap = self.capacity(cols) + rows;
        let anchor = self.lines.len() - self.offset;
        let cursor = self.lines.len() + page.y;
        let mut source = std::mem::take(&mut self.lines);
        source.append(&mut page.lines);
        // The reference leaves the logical line being edited to the shell.
        let mut start = cursor;
        let mut end = cursor;
        while start > 0 && source[start].wrapped {
            start -= 1;
        }
        while end + 1 < source.len() && source[end + 1].wrapped {
            end += 1;
        }
        // Each hard line through the cursor contributes at least one row.
        // Avoid expanding discarded singletons (e.g. 100k lines at 1 -> 4096 cols).
        let keep_from = (0..=cursor)
            .rev()
            .filter(|&i| i >= start || !source[i].wrapped)
            .nth(cap - 1)
            .unwrap_or(0);
        let mut output = Layout {
            lines: VecDeque::new(),
            cap,
            removed: 0,
        };
        let mut cursor_row = 0;
        let mut view_row = 0;
        let mut i = 0;
        while let Some(mut line) = source.pop_front() {
            if i == anchor {
                view_row = output.count();
            }
            if i == cursor {
                cursor_row = output.count();
            }
            if i > cursor && output.count() >= cursor_row + rows {
                break;
            }
            if i < keep_from && (i >= start || !source.front().is_some_and(|l| l.wrapped)) {
                output.removed += 1;
                i += 1;
                continue;
            }
            if page.cols == cols || (start..=end).contains(&i) {
                if page.cols != cols {
                    remap.take(&line).truncate(cols);
                    let mut cells = line.cells.into_vec();
                    cells.resize(cols, Cell::default());
                    if cells[cols - 1].width() == 2 {
                        cells[cols - 1] = Cell::default();
                    }
                    line.cells = cells.into_boxed_slice();
                }
                output.push(line);
                i += 1;
                continue;
            }
            let mut row = Line::empty(cols);
            row.wrapped = line.wrapped;
            let mut x = 0;
            loop {
                let continuation = source.front().filter(|l| l.wrapped);
                let len = line.content_len(continuation);
                if i == anchor {
                    view_row = output.count() + usize::from(x == cols);
                }
                let mut positions = remap.take(&line);
                for (column, cell) in line.cells.into_vec().into_iter().take(len).enumerate() {
                    let width = cell.width();
                    if width == 0 || width > cols {
                        continue;
                    }
                    if x + width > cols {
                        output.push(row);
                        row = Line::empty(cols);
                        row.wrapped = true;
                        x = 0;
                    }
                    if column == 0 && row.marker.is_none() {
                        row.marker = line.marker.take();
                    }
                    positions.through(column, &mut row, x);
                    if width == 2 {
                        row.cells[x + 1] = Cell {
                            span: super::Span::Tail,
                            style: cell.style,
                            ..Cell::default()
                        };
                    }
                    row.cells[x] = cell;
                    x += width;
                }
                if len == 0 && row.marker.is_none() {
                    row.marker = line.marker.take();
                }
                positions.through(usize::MAX, &mut row, x);
                i += 1;
                if continuation.is_none() {
                    break;
                }
                line = source.pop_front().unwrap();
            }
            output.push(row);
        }
        self.evicted = self.evicted.saturating_add(output.removed as u64);
        let base = output.lines.len().saturating_sub(rows);
        next.y = cursor_row
            .saturating_sub(output.removed + base)
            .min(rows - 1);
        if self.offset != 0 {
            self.offset = base.saturating_sub(view_row.saturating_sub(output.removed));
        }
        for row in &mut next.lines {
            row.clear(false, Cell::default());
        }
        for (to, line) in next.lines.iter_mut().zip(output.lines.drain(base..)) {
            *to = line;
        }
        self.lines = output.lines;
    }
}

struct Layout {
    lines: VecDeque<Line>,
    cap: usize,
    removed: usize,
}
impl Layout {
    fn count(&self) -> usize {
        self.removed + self.lines.len()
    }
    fn push(&mut self, line: Line) {
        if self.lines.len() == self.cap {
            self.lines.pop_front();
            self.removed += 1;
        }
        self.lines.push_back(line);
    }
}
