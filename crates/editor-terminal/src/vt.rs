//! Incremental byte stream -> terminal cells. No I/O, OS handles or GUI.
use crate::GridSize;
use modes::Page;
use std::io::ErrorKind;

mod modes;
pub use modes::{Modes, MouseEncoding, MouseTracking};
mod osc;
mod parser;
mod rendition;
pub use osc::{Osc, Palette, MAX_OSC_BYTES, MAX_REPLY_BYTES};
use parser::Parser;
pub use parser::{Fault, Recovery, MAX_CSI_BYTES};
pub use rendition::{Color, Rendition, Rgb};

pub const MAX_CELLS: usize = 512 * 1024;
pub const MAX_ROWS: usize = 4096;

#[derive(Default, Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cell {
    /// An erased cell differs from a printed space.
    pub character: Option<char>,
    pub style: Rendition,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Line {
    cells: Box<[Cell]>,
    wrapped: bool,
}

impl Line {
    pub fn cells(&self) -> &[Cell] {
        &self.cells
    }
    /// True when this line continues its predecessor after a soft wrap.
    pub fn wrapped(&self) -> bool {
        self.wrapped
    }

    fn clear(&mut self, wrapped: bool, blank: Cell) {
        self.cells.fill(blank);
        self.wrapped = wrapped;
    }
}

pub struct Terminal {
    parser: Parser,
    screen: Screen,
}

impl Terminal {
    pub fn new(size: GridSize) -> Result<Self, ErrorKind> {
        Ok(Self {
            parser: Parser::default(),
            screen: Screen::new(size)?,
        })
    }
    /// Reset operations restore this terminal's original theme.
    pub fn with_palette(size: GridSize, palette: Palette) -> Result<Self, ErrorKind> {
        let mut terminal = Self::new(size)?;
        terminal.parser.osc.initial = palette.clone();
        terminal.parser.osc.palette = palette;
        Ok(terminal)
    }
    pub fn osc(&self) -> &Osc {
        &self.parser.osc
    }
    /// Take complete encoded responses. Only the owning session should forward them.
    pub fn take_replies(&mut self) -> String {
        self.parser.osc.take_replies()
    }
    pub fn feed(&mut self, data: &[u8]) {
        self.parser.feed(&mut self.screen, data);
    }
    pub fn resize(&mut self, size: GridSize) -> Result<(), ErrorKind> {
        self.screen.resize(size)
    }
    /// End of stream restores the primary display and neutral input modes.
    pub fn finish(&mut self) {
        self.parser.finish();
        self.screen.session_ended();
    }
    pub fn screen(&self) -> &Screen {
        &self.screen
    }
    pub fn recovery(&self) -> Recovery {
        self.parser.recovery
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct Screen {
    page: Page,
    normal: Option<Page>,
    style: Rendition,
    modes: Modes,
}

impl Screen {
    fn new(size: GridSize) -> Result<Self, ErrorKind> {
        Ok(Self {
            page: Page::new(size, Cell::default())?,
            normal: None,
            style: Rendition::default(),
            modes: Modes::default(),
        })
    }
    pub fn cols(&self) -> usize {
        self.page.cols
    }
    pub fn rows(&self) -> usize {
        self.page.lines.len()
    }
    pub fn line(&self, row: usize) -> Option<&Line> {
        self.page.lines.get(row)
    }
    /// Zero-based. A column of cols() means pending wrap, not an addressable cell.
    pub fn cursor(&self) -> (usize, usize) {
        (self.page.x, self.page.y)
    }

    fn print(&mut self, ch: char) {
        if self.page.x == self.page.cols {
            if self.modes.wrap {
                self.page.x = 0;
                self.down(true);
            } else {
                self.page.x -= 1;
            }
        }
        if self.modes.insert {
            self.shift_cells(1, true, false);
        }
        self.page.lines[self.page.y].cells[self.page.x] = Cell {
            character: Some(ch),
            style: self.style,
        };
        self.page.x += 1;
    }

    fn down(&mut self, wrap: bool) {
        self.page.x = self.page.x.min(self.page.cols - 1);
        if self.page.y == self.page.bottom {
            self.page.scroll(self.page.top, 1, true, self.style.blank());
        } else if self.page.y + 1 < self.rows() {
            self.page.y += 1;
        }
        if wrap {
            self.page.lines[self.page.y].wrapped = true;
        }
    }

    fn control(&mut self, byte: u8) {
        match byte {
            8 if self.modes.reverse_wrap
                && self.page.x == 0
                && self.page.y > self.page.top
                && self.page.y <= self.page.bottom
                && self.page.lines[self.page.y].wrapped =>
            {
                self.page.lines[self.page.y].wrapped = false;
                self.page.y -= 1;
                self.page.x = self.page.cols - 1;
            }
            8 => self.page.x = self.page.x.min(self.page.cols - 1).saturating_sub(1),
            9 if self.page.x < self.page.cols => {
                self.page.x = ((self.page.x / 8 + 1) * 8).min(self.page.cols - 1)
            }
            10..=12 => {
                self.down(false);
                self.page.lines[self.page.y].wrapped = false;
            }
            13 => self.page.x = 0,
            _ => {}
        }
    }

    fn escape(&mut self, byte: u8) {
        match byte {
            b'=' => self.modes.application_keypad = true,
            b'>' => self.modes.application_keypad = false,
            b'7' => self.save(),
            b'8' => self.restore(),
            b'c' => {
                self.session_ended();
                self.page.x = 0;
                self.page.y = 0;
                for line in &mut self.page.lines {
                    line.clear(false, self.style.blank());
                }
            }
            b'D' => self.down(false),
            b'E' => {
                self.page.x = 0;
                self.down(false);
            }
            b'M' => {
                self.page.x = self.page.x.min(self.page.cols - 1);
                if self.page.y == self.page.top {
                    self.page
                        .scroll(self.page.top, 1, false, self.style.blank());
                } else {
                    self.page.y = self.page.y.saturating_sub(1);
                }
            }
            _ => {}
        }
    }

    fn csi(&mut self, raw: &[u8], command: u8) {
        if command == b'm' {
            self.style.apply(raw);
            return;
        }
        let private = raw.first() == Some(&b'?');
        let raw = raw.strip_prefix(b"?").unwrap_or(raw);
        let column = raw.ends_with(b"'");
        let raw = raw.strip_suffix(b"'").unwrap_or(raw);
        if private && !matches!(command, b'h' | b'l') || column && !matches!(command, b'}' | b'~') {
            return;
        }
        if !raw.iter().all(|b| b.is_ascii_digit() || *b == b';') {
            return;
        }
        let mut params = raw.split(|b| *b == b';').map(|s| {
            usize::from(s.iter().fold(0u16, |n, b| {
                n.saturating_mul(10).saturating_add((b - b'0') as u16)
            }))
        });
        if matches!(command, b'h' | b'l') {
            for param in params {
                self.mode(private, param, command == b'h');
            }
            return;
        }
        let first = params.next().unwrap_or(0);
        let n = first.max(1);
        let col = self.page.x.min(self.page.cols - 1);
        match command {
            b's' => self.save(),
            b'u' => self.restore(),
            b'r' => self.region(n, params.next().unwrap_or(0)),
            b'L' | b'M' | b'S' | b'T' => self.shift_rows(n, command),
            b'@' | b'P' => self.shift_cells(n, command == b'@', false),
            b'}' | b'~' if column => self.shift_cells(n, command == b'}', true),
            b'A' | b'F' => self.vertical(n, false, command == b'F'),
            b'B' | b'E' | b'e' => self.vertical(n, true, command == b'E'),
            b'C' | b'a' => self.position(col + n, self.page.y),
            b'D' => self.position(col.saturating_sub(n), self.page.y),
            b'G' | 0x60 => self.position(n - 1, self.page.y),
            b'd' => self.position(col, n - 1),
            b'H' | b'f' => self.position(params.next().unwrap_or(1).max(1) - 1, n - 1),
            b'X' => {
                self.page.x = col;
                self.page.lines[self.page.y].cells[col..(col + n).min(self.page.cols)]
                    .fill(self.style.blank());
            }
            b'K' | b'J' if first <= 2 => self.erase(command == b'J', first),
            _ => {}
        }
    }

    fn erase(&mut self, display: bool, mode: usize) {
        let col = self.page.x;
        let line = &mut self.page.lines[self.page.y];
        if mode == 0 {
            line.cells[col..].fill(self.style.blank());
            if col == 0 {
                line.wrapped = false;
            }
        } else if mode == 1 {
            line.cells[..(col + 1).min(self.page.cols)].fill(self.style.blank());
            if display {
                line.wrapped = false;
            }
        } else {
            line.clear(false, self.style.blank());
        }
        if display {
            if mode != 0 {
                for row in 0..self.page.y {
                    self.page.lines[row].clear(false, self.style.blank());
                }
            }
            if mode != 1 {
                for row in self.page.y + 1..self.rows() {
                    self.page.lines[row].clear(false, self.style.blank());
                }
            } else if col >= self.page.cols - 1 && self.page.y + 1 < self.rows() {
                self.page.lines[self.page.y + 1].wrapped = false;
            }
        }
    }
}
