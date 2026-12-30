//! Terminal widths and user-perceived characters are distinct. The pinned
//! Unicode 11 provider can allocate multiple cells to one extended grapheme.
use super::{unicode11::WIDTHS, Cell, Line};
use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;

pub const MAX_SUFFIX_BYTES: usize = 64;

pub fn scalar_width(ch: char) -> usize {
    if ch.is_ascii_graphic() || ch == ' ' {
        return 1;
    }
    let cp = ch as u32;
    let index = WIDTHS.partition_point(|&(_, end, _)| end < cp);
    WIDTHS
        .get(index)
        .filter(|&&(start, _, _)| start <= cp)
        .map_or(1, |&(_, _, w)| usize::from(w))
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(super) enum Span {
    #[default]
    Single,
    Wide,
    Tail,
}

impl Cell {
    /// 0 denotes the trailing cell of a two-column glyph.
    pub fn width(&self) -> usize {
        match self.span {
            Span::Single => 1,
            Span::Wide => 2,
            Span::Tail => 0,
        }
    }
    pub fn chars(&self) -> impl Iterator<Item = char> + '_ {
        self.character
            .into_iter()
            .chain(self.suffix.as_deref().unwrap_or_default().chars())
    }
    pub(super) fn combine(&mut self, ch: char) -> bool {
        let old = self.suffix.as_deref().unwrap_or_default();
        if old.len() + ch.len_utf8() > MAX_SUFFIX_BYTES {
            return false;
        }
        let mut text = String::with_capacity(old.len() + ch.len_utf8());
        text.push_str(old);
        text.push(ch);
        self.suffix = Some(text.into_boxed_str());
        true
    }
}

impl Line {
    /// A modification through either half invalidates both halves. Only the
    /// two edges can split an existing pair, so printing stays O(1) per cell.
    pub(super) fn split_at(&mut self, x: usize, blank: &Cell) {
        if x > 0 && x < self.cells.len() && self.cells[x].span == Span::Tail {
            self.cells[x - 1] = blank.clone();
            self.cells[x] = blank.clone();
        }
    }

    pub(super) fn erase_cells(&mut self, range: Range<usize>, blank: Cell) {
        if range.is_empty() {
            return;
        }
        self.split_at(range.start, &blank);
        self.split_at(range.end, &blank);
        self.cells[range].fill(blank);
    }

    /// A row-local immutable snapshot. Empty cells contribute spaces,
    /// continuation cells contribute no text. No cache is retained by the VT.
    pub fn text_map(&self) -> TextMap {
        let mut text = String::with_capacity(self.cells.len());
        let mut spans = Vec::new();
        let mut offset = 0;
        for (col, cell) in self.cells.iter().enumerate() {
            if cell.span == Span::Tail {
                continue;
            }
            let begin = text.len();
            let start = offset;
            if cell.character.is_none() {
                text.push(' ');
                offset += 1;
            } else {
                for ch in cell.chars() {
                    text.push(ch);
                    offset += ch.len_utf16();
                }
            }
            spans.push(Hit {
                bytes: begin..text.len(),
                utf16: start..offset,
                columns: col..col + cell.width(),
            });
        }
        // Only boundaries shared by terminal cells and graphemes can be hit.
        let mut breaks = text.grapheme_indices(true).map(|(i, _)| i).peekable();
        let mut hits: Vec<Hit> = Vec::new();
        for part in spans {
            while breaks.peek().is_some_and(|&i| i < part.bytes.start) {
                breaks.next();
            }
            if let Some(last) = hits
                .last_mut()
                .filter(|_| breaks.peek() != Some(&part.bytes.start))
            {
                last.bytes.end = part.bytes.end;
                last.utf16.end = part.utf16.end;
                last.columns.end = part.columns.end;
            } else {
                hits.push(part);
            }
        }
        TextMap { text, hits }
    }
}

/// End-exclusive ranges in a single row snapshot. Byte offsets refer to the
/// decoded UTF-8 row, never to the incoming PTY stream.
#[derive(Debug, PartialEq, Eq)]
pub struct Hit {
    pub bytes: Range<usize>,
    pub utf16: Range<usize>,
    pub columns: Range<usize>,
}

#[derive(Debug, PartialEq, Eq)]
pub struct TextMap {
    text: String,
    hits: Vec<Hit>,
}

impl TextMap {
    pub fn text(&self) -> &str {
        &self.text
    }
    pub fn hits(&self) -> &[Hit] {
        &self.hits
    }
    pub fn at_column(&self, x: usize) -> Option<&Hit> {
        self.hits
            .get(self.hits.partition_point(|h| h.columns.end <= x))
    }
    pub fn at_utf16(&self, offset: usize) -> Option<&Hit> {
        self.hits
            .get(self.hits.partition_point(|h| h.utf16.end <= offset))
    }
}
