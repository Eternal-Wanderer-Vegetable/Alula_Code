use super::{Cell, GridSize, Line, Rendition, Screen, MAX_CELLS, MAX_ROWS};
use std::collections::VecDeque;
use std::io::ErrorKind;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MouseTracking {
    #[default]
    Off,
    X10,
    Vt200,
    Drag,
    Any,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MouseEncoding {
    #[default]
    Default,
    Sgr,
    SgrPixels,
}

/// Snapshot for encoding input on the owning terminal session.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Modes {
    pub application_cursor: bool,
    pub application_keypad: bool,
    pub bracketed_paste: bool,
    pub focus: bool,
    pub mouse: MouseTracking,
    pub mouse_encoding: MouseEncoding,
    pub cursor_visible: bool,
    pub wrap: bool,
    pub reverse_wrap: bool,
    pub origin: bool,
    pub insert: bool,
}

impl Default for Modes {
    fn default() -> Self {
        Self {
            application_cursor: false,
            application_keypad: false,
            bracketed_paste: false,
            focus: false,
            mouse: MouseTracking::Off,
            mouse_encoding: MouseEncoding::Default,
            cursor_visible: true,
            wrap: true,
            reverse_wrap: false,
            origin: false,
            insert: false,
        }
    }
}

#[derive(Debug, PartialEq, Eq)]
struct Saved {
    x: usize,
    y: usize,
    style: Rendition,
    origin: bool,
    wrap: bool,
}

#[derive(Debug, PartialEq, Eq)]
pub(super) struct Page {
    pub lines: VecDeque<Line>,
    pub cols: usize,
    pub x: usize,
    pub y: usize,
    pub top: usize,
    pub bottom: usize,
    saved: Option<Saved>,
}

impl Page {
    pub fn new(size: GridSize, blank: Cell) -> Result<Self, ErrorKind> {
        let cols = usize::from(size.cols.get());
        let rows = usize::from(size.rows.get());
        if rows > MAX_ROWS || cols > MAX_CELLS / rows {
            return Err(ErrorKind::InvalidInput);
        }
        let lines = (0..rows)
            .map(|_| Line {
                cells: vec![blank.clone(); cols].into_boxed_slice(),
                wrapped: false,
                marker: None,
            })
            .collect();
        Ok(Self {
            lines,
            cols,
            x: 0,
            y: 0,
            top: 0,
            bottom: rows - 1,
            saved: None,
        })
    }

    fn resized(&self, size: GridSize) -> Result<Self, ErrorKind> {
        let mut next = Self::new(size, Cell::default())?;
        // Region and saved cursor adapt to the new viewport on either page.
        let skip = self.y.saturating_sub(next.bottom);
        let width = self.cols.min(next.cols);
        for (to, from) in next.lines.iter_mut().zip(self.lines.iter().skip(skip)) {
            let keep = if from.cells[width - 1].width() == 2 {
                width - 1
            } else {
                width
            };
            to.cells[..keep].clone_from_slice(&from.cells[..keep]);
            to.wrapped = from.wrapped;
            to.marker = from.marker.clone();
        }
        next.x = self.x.min(next.cols - 1);
        next.y = self.y - skip;
        next.saved = self.saved.as_ref().map(|s| Saved {
            x: s.x.min(next.cols - 1),
            y: s.y.saturating_sub(skip).min(next.bottom),
            ..*s
        });
        Ok(next)
    }

    pub fn scroll(&mut self, top: usize, count: usize, up: bool, blank: Cell) {
        let end = self.bottom + 1;
        let n = count.min(end - top);
        if top == 0 && end == self.lines.len() {
            if up {
                self.lines.rotate_left(n);
            } else {
                self.lines.rotate_right(n);
            }
        } else {
            let region = &mut self.lines.make_contiguous()[top..end];
            if up {
                region.rotate_left(n);
            } else {
                region.rotate_right(n);
            }
        }
        let start = if up { end - n } else { top };
        for line in self.lines.range_mut(start..start + n) {
            line.clear(false, blank.clone());
        }
    }
}

impl Screen {
    pub fn modes(&self) -> Modes {
        self.modes
    }
    pub fn alternate(&self) -> bool {
        self.normal.is_some()
    }
    /// Zero-based inclusive scroll margins.
    pub fn margins(&self) -> (usize, usize) {
        (self.page.top, self.page.bottom)
    }

    pub(super) fn resize(
        &mut self,
        size: GridSize,
        commands: &mut super::commands::Commands,
    ) -> Result<(), ErrorKind> {
        if self.cols() == usize::from(size.cols.get())
            && self.rows() == usize::from(size.rows.get())
        {
            return Ok(());
        }
        // Validate before moving any rows. The alt page only gets rectangular resizing.
        let mut page = self.page.resized(size)?;
        if let Some(normal) = &mut self.normal {
            let mut next = normal.resized(size)?;
            self.history.reflow(normal, &mut next, commands);
            *normal = next;
        } else {
            self.history.reflow(&mut self.page, &mut page, commands);
        }
        self.can_join = false;
        self.page = page;
        Ok(())
    }

    pub(super) fn session_ended(&mut self) {
        self.links.active = 0;
        if let Some(normal) = self.normal.take() {
            self.page = normal;
        }
        self.can_join = false;
        self.page.saved = None;
        self.page.top = 0;
        self.page.bottom = self.rows() - 1;
        self.style = Rendition::default();
        self.modes = Modes::default();
    }

    pub(super) fn save(&mut self) {
        self.page.saved = Some(Saved {
            x: self.page.x,
            y: self.page.y,
            style: self.style,
            origin: self.modes.origin,
            wrap: self.modes.wrap,
        });
    }

    pub(super) fn restore(&mut self) {
        let saved = self.page.saved.as_ref();
        self.modes.origin = saved.is_some_and(|s| s.origin);
        self.modes.wrap = saved.is_none_or(|s| s.wrap);
        self.style = saved.map(|s| s.style).unwrap_or_default();
        let (top, bottom) = if self.modes.origin {
            self.margins()
        } else {
            (0, self.rows() - 1)
        };
        self.page.x = saved.map_or(0, |s| s.x).min(self.cols() - 1);
        self.page.y = saved.map_or(0, |s| s.y).clamp(top, bottom);
    }

    fn switch(&mut self, enable: bool, save: bool) {
        if enable == self.alternate() {
            return;
        }
        self.links.active = 0;
        let (x, y) = self.cursor();
        if enable {
            if save {
                self.save();
            }
            let size = GridSize::new(self.cols() as u16, self.rows() as u16).unwrap();
            // Same validated dimensions. At most one extra page, allocated on demand.
            let alt = Page::new(size, self.style.blank()).unwrap();
            self.normal = Some(std::mem::replace(&mut self.page, alt));
        } else if let Some(normal) = self.normal.take() {
            self.page = normal;
            if save {
                self.restore();
                return;
            }
        }
        self.page.x = x;
        self.page.y = y;
    }

    pub(super) fn mode(&mut self, private: bool, code: usize, on: bool) {
        if !private {
            if code == 4 {
                self.modes.insert = on;
            }
            return;
        }
        match code {
            1 => self.modes.application_cursor = on,
            6 => {
                self.modes.origin = on;
                self.position(0, 0);
            }
            7 => self.modes.wrap = on,
            25 => self.modes.cursor_visible = on,
            45 => self.modes.reverse_wrap = on,
            66 => self.modes.application_keypad = on,
            9 | 1000 | 1002 | 1003 => {
                self.modes.mouse = match (on, code) {
                    (false, _) => MouseTracking::Off,
                    (_, 9) => MouseTracking::X10,
                    (_, 1000) => MouseTracking::Vt200,
                    (_, 1002) => MouseTracking::Drag,
                    _ => MouseTracking::Any,
                }
            }
            1004 => self.modes.focus = on,
            1006 | 1016 => {
                self.modes.mouse_encoding = match (on, code) {
                    (false, _) => MouseEncoding::Default,
                    (_, 1006) => MouseEncoding::Sgr,
                    _ => MouseEncoding::SgrPixels,
                }
            }
            1048 if on => self.save(),
            1048 => self.restore(),
            47 | 1047 | 1049 => self.switch(on, code == 1049),
            2004 => self.modes.bracketed_paste = on,
            _ => {}
        }
    }

    pub(super) fn position(&mut self, x: usize, y: usize) {
        self.page.x = x.min(self.cols() - 1);
        self.page.y = if self.modes.origin {
            (self.page.top + y).min(self.page.bottom)
        } else {
            y.min(self.rows() - 1)
        };
    }

    pub(super) fn vertical(&mut self, n: usize, down: bool, home: bool) {
        let y = self.page.y;
        let (top, bottom) = self.margins();
        let next = if down {
            (y + n).min(if y <= bottom { bottom } else { self.rows() - 1 })
        } else {
            y.saturating_sub(n).max(if y >= top { top } else { 0 })
        };
        // The pinned xterm applies the origin offset after limiting relative travel.
        self.position(if home { 0 } else { self.page.x }, next);
    }

    pub(super) fn region(&mut self, top: usize, bottom: usize) {
        let bottom = if bottom == 0 {
            self.rows()
        } else {
            bottom.min(self.rows())
        };
        if top < bottom {
            self.page.top = top - 1;
            self.page.bottom = bottom - 1;
            self.position(0, 0);
        }
    }

    pub(super) fn shift_rows(&mut self, n: usize, cmd: u8) {
        let mut top = self.page.top;
        if matches!(cmd, b'L' | b'M') {
            if !(top..=self.page.bottom).contains(&self.page.y) {
                return;
            }
            top = self.page.y;
            self.page.x = 0;
        }
        self.page
            .scroll(top, n, matches!(cmd, b'M' | b'S'), self.style.blank());
    }

    pub(super) fn shift_cells(&mut self, n: usize, insert: bool, columns: bool) {
        let (top, bottom) = if columns {
            if !(self.page.top..=self.page.bottom).contains(&self.page.y) {
                return;
            }
            self.margins()
        } else {
            (self.page.y, self.page.y)
        };
        let x = self.page.x.min(self.cols() - 1);
        let n = n.min(self.cols() - x);
        let blank = self.style.blank();
        for line in self.page.lines.range_mut(top..=bottom) {
            line.split_at(x, &blank);
            line.split_at(if insert { line.cells.len() - n } else { x + n }, &blank);
            let cells = &mut line.cells[x..];
            let len = cells.len();
            if insert {
                cells.rotate_right(n);
                cells[..n].fill(blank.clone());
            } else {
                cells.rotate_left(n);
                cells[len - n..].fill(blank.clone());
            }
            if columns {
                line.wrapped = false;
            }
        }
    }
}
