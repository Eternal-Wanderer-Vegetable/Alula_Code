//! Incremental byte stream -> terminal cells. No I/O, OS handles or GUI.
use crate::GridSize;
use std::collections::VecDeque;
use std::io::ErrorKind;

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
    /// End of stream. Drop any partial sequence without clearing the display.
    pub fn finish(&mut self) {
        self.parser.finish();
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
    lines: VecDeque<Line>,
    cols: usize,
    x: usize,
    y: usize,
    style: Rendition,
}

impl Screen {
    fn new(size: GridSize) -> Result<Self, ErrorKind> {
        let cols = usize::from(size.cols.get());
        let rows = usize::from(size.rows.get());
        if rows > MAX_ROWS || cols > MAX_CELLS / rows {
            return Err(ErrorKind::InvalidInput);
        }
        let lines = (0..rows)
            .map(|_| Line {
                cells: vec![Cell::default(); cols].into_boxed_slice(),
                wrapped: false,
            })
            .collect();
        Ok(Self {
            lines,
            cols,
            x: 0,
            y: 0,
            style: Rendition::default(),
        })
    }
    pub fn cols(&self) -> usize {
        self.cols
    }
    pub fn rows(&self) -> usize {
        self.lines.len()
    }
    pub fn line(&self, row: usize) -> Option<&Line> {
        self.lines.get(row)
    }
    /// Zero-based. A column of cols() means pending wrap, not an addressable cell.
    pub fn cursor(&self) -> (usize, usize) {
        (self.x, self.y)
    }

    fn print(&mut self, ch: char) {
        if self.x == self.cols {
            self.x = 0;
            self.down(true);
        }
        self.lines[self.y].cells[self.x] = Cell {
            character: Some(ch),
            style: self.style,
        };
        self.x += 1;
    }

    fn down(&mut self, wrap: bool) {
        self.x = self.x.min(self.cols - 1);
        if self.y == self.rows() - 1 {
            self.lines.rotate_left(1);
            self.lines[self.y].clear(wrap, self.style.blank());
        } else {
            self.y += 1;
            if wrap {
                self.lines[self.y].wrapped = true;
            }
        }
    }

    fn control(&mut self, byte: u8) {
        match byte {
            8 => self.x = self.x.min(self.cols - 1).saturating_sub(1),
            9 if self.x < self.cols => self.x = ((self.x / 8 + 1) * 8).min(self.cols - 1),
            10..=12 => {
                self.down(false);
                self.lines[self.y].wrapped = false;
            }
            13 => self.x = 0,
            _ => {}
        }
    }

    fn escape(&mut self, byte: u8) {
        match byte {
            b'c' => {
                self.style = Rendition::default();
                self.x = 0;
                self.y = 0;
                for line in &mut self.lines {
                    line.clear(false, self.style.blank());
                }
            }
            b'D' => self.down(false),
            b'E' => {
                self.x = 0;
                self.down(false);
            }
            b'M' => {
                self.x = self.x.min(self.cols - 1);
                if self.y == 0 {
                    self.lines.rotate_right(1);
                    self.lines[0].clear(false, self.style.blank());
                } else {
                    self.y -= 1;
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
        if !raw.iter().all(|b| b.is_ascii_digit() || *b == b';') {
            return;
        }
        let mut params = raw.split(|b| *b == b';').map(|s| {
            usize::from(s.iter().fold(0u16, |n, b| {
                n.saturating_mul(10).saturating_add((b - b'0') as u16)
            }))
        });
        let first = params.next().unwrap_or(0);
        let n = first.max(1);
        let col = self.x.min(self.cols - 1);
        let last = self.rows() - 1;
        match command {
            b'A' | b'F' => {
                self.y = self.y.saturating_sub(n);
                self.x = if command == b'F' { 0 } else { col };
            }
            b'B' | b'E' | b'e' => {
                self.y = (self.y + n).min(last);
                self.x = if command == b'E' { 0 } else { col };
            }
            b'C' | b'a' => self.x = (col + n).min(self.cols - 1),
            b'D' => self.x = col.saturating_sub(n),
            b'G' | 0x60 => self.x = n.min(self.cols) - 1,
            b'd' => {
                self.x = col;
                self.y = n.min(self.rows()) - 1;
            }
            b'H' | b'f' => {
                self.y = n.min(self.rows()) - 1;
                self.x = params.next().unwrap_or(1).clamp(1, self.cols) - 1;
            }
            b'X' => {
                self.x = col;
                self.lines[self.y].cells[col..(col + n).min(self.cols)].fill(self.style.blank());
            }
            b'K' | b'J' if first <= 2 => self.erase(command == b'J', first),
            _ => {}
        }
    }

    fn erase(&mut self, display: bool, mode: usize) {
        let col = self.x;
        let line = &mut self.lines[self.y];
        if mode == 0 {
            line.cells[col..].fill(self.style.blank());
            if col == 0 {
                line.wrapped = false;
            }
        } else if mode == 1 {
            line.cells[..(col + 1).min(self.cols)].fill(self.style.blank());
            if display {
                line.wrapped = false;
            }
        } else {
            line.clear(false, self.style.blank());
        }
        if display {
            if mode != 0 {
                for row in 0..self.y {
                    self.lines[row].clear(false, self.style.blank());
                }
            }
            if mode != 1 {
                for row in self.y + 1..self.rows() {
                    self.lines[row].clear(false, self.style.blank());
                }
            } else if col >= self.cols - 1 && self.y + 1 < self.rows() {
                self.lines[self.y + 1].wrapped = false;
            }
        }
    }
}
