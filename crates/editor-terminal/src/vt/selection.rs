//! Inclusive cell ranges in the retained buffer. Never move the viewport or
//! retain history for a selection. Cell boundaries map to whole graphemes.
use super::{Line, Rendition, Screen};
use std::collections::HashSet;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SelectionUnit {
    Character,
    Word,
    Line,
    Column,
    All,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Selection {
    pub start: [usize; 2],
    pub end: [usize; 2],
    pub column: bool,
}

pub struct StyledSelection {
    pub text: String,
    pub runs: Vec<(usize, Rendition)>,
}

impl Line {
    /// Explicit spaces survive extraction. Empty right padding does not.
    pub fn printed_columns(&self) -> usize {
        self.cells()
            .iter()
            .enumerate()
            .rev()
            .find_map(|(i, c)| c.character.map(|_| i + c.width()))
            .unwrap_or_default()
    }
}

impl Screen {
    /// Grid coordinates are [column, absolute row], in the current buffer.
    pub fn selection(
        &self,
        mut a: [usize; 2],
        mut b: [usize; 2],
        unit: SelectionUnit,
        separators: &str,
    ) -> Option<Selection> {
        let last = self.base() + self.rows() - 1;
        if unit == SelectionUnit::All {
            return Some(Selection {
                start: [0, 0],
                end: [self.cols() - 1, last],
                column: false,
            });
        }
        if [a, b].iter().any(|&[x, y]| x >= self.cols() || y > last) {
            return None;
        }
        if (a[1], a[0]) > (b[1], b[0]) {
            std::mem::swap(&mut a, &mut b);
        }
        if unit == SelectionUnit::Column {
            return Some(Selection {
                start: [a[0].min(b[0]), a[1]],
                end: [a[0].max(b[0]), b[1]],
                column: true,
            });
        }
        match unit {
            SelectionUnit::Line => {
                while a[1] > 0 && self.buffer_line(a[1])?.wrapped() {
                    a[1] -= 1;
                }
                while b[1] < last && self.buffer_line(b[1] + 1)?.wrapped() {
                    b[1] += 1;
                }
                a[0] = 0;
                b[0] = self.cols() - 1;
            }
            SelectionUnit::Word => {
                if separators.len() > 4096 {
                    return None;
                }
                let breaks = separators.chars().collect();
                a = self.word_edge(a, false, &breaks)?;
                b = self.word_edge(b, true, &breaks)?;
            }
            _ => {
                a[0] = self
                    .buffer_line(a[1])?
                    .text_map()
                    .at_column(a[0])?
                    .columns
                    .start;
                b[0] = self
                    .buffer_line(b[1])?
                    .text_map()
                    .at_column(b[0])?
                    .columns
                    .end
                    - 1;
            }
        }
        Some(Selection {
            start: a,
            end: b,
            column: false,
        })
    }

    fn word_edge(
        &self,
        [mut x, mut y]: [usize; 2],
        forward: bool,
        breaks: &HashSet<char>,
    ) -> Option<[usize; 2]> {
        let mut edge = None;
        let mut spaces = false;
        loop {
            let line = self.buffer_line(y)?;
            let map = line.text_map();
            let mut i = map.hits().partition_point(|h| h.columns.end <= x);
            while let Some(hit) = map.hits().get(i) {
                let part = &map.text()[hit.bytes.clone()];
                if edge.is_none() {
                    spaces = part == " ";
                } else if spaces && part != " "
                    || !spaces && part.chars().any(|ch| breaks.contains(&ch))
                {
                    return edge;
                }
                edge = Some([
                    if forward {
                        hit.columns.end - 1
                    } else {
                        hit.columns.start
                    },
                    y,
                ]);
                if forward {
                    i += 1;
                } else if i > 0 {
                    i -= 1;
                } else {
                    break;
                }
            }
            if spaces {
                return edge;
            }
            if forward && self.buffer_line(y + 1).is_some_and(Line::wrapped) {
                y += 1;
                x = 0;
            } else if !forward && y > 0 && line.wrapped() {
                y -= 1;
                x = self.cols() - 1;
            } else {
                return edge;
            }
        }
    }

    /// Walk one row at a time. Do not silently truncate the clipboard if a
    /// pathological buffer of combining characters exceeds the transfer budget.
    pub fn selection_text(&self, range: Selection, newline: &str) -> Option<String> {
        self.extract(range, newline, None)
    }

    /// Style boundaries are exclusive UTF-16 offsets into the same plain
    /// text. Do not send cells, hyperlinks or the entire retained buffer.
    pub fn styled_selection(&self, range: Selection, newline: &str) -> Option<StyledSelection> {
        let mut runs = Vec::new();
        let text = self.extract(range, newline, Some(&mut runs))?;
        Some(StyledSelection { text, runs })
    }

    fn extract(
        &self,
        range: Selection,
        newline: &str,
        mut runs: Option<&mut Vec<(usize, Rendition)>>,
    ) -> Option<String> {
        let mut offset = 0;
        let [x0, y0] = range.start;
        let [x1, y1] = range.end;
        if y1 < y0
            || x0 >= self.cols()
            || x1 >= self.cols()
            || (range.column || y0 == y1) && x0 > x1
        {
            return None;
        }
        let mut text = String::new();
        for y in y0..=y1 {
            let line = self.buffer_line(y)?;
            if y != y0 && (range.column || !line.wrapped()) {
                text.push_str(newline);
                offset += newline.encode_utf16().count();
            }
            let left = if range.column || y == y0 { x0 } else { 0 };
            let right = if range.column || y == y1 {
                x1 + 1
            } else {
                self.cols()
            };
            let right = right.min(line.printed_columns());
            if left < right {
                let map = line.text_map();
                let first = map.at_column(left)?.bytes.start;
                let end = map.at_column(right - 1)?.bytes.end;
                if let Some(styles) = runs.as_deref_mut() {
                    for hit in map
                        .hits()
                        .iter()
                        .skip_while(|h| h.columns.end <= left)
                        .take_while(|h| h.columns.start < right)
                    {
                        offset += hit.utf16.len();
                        let style = line.cells()[hit.columns.start].style;
                        if let Some(last) = styles.last_mut().filter(|(_, s)| *s == style) {
                            last.0 = offset;
                        } else {
                            if styles.len() >= 16384 {
                                return None;
                            }
                            styles.push((offset, style));
                        }
                    }
                }
                text.push_str(&map.text()[first..end]);
            }
            if text.len() > 4 * 1024 * 1024 {
                return None;
            }
        }
        Some(text.replace('\u{a0}', " "))
    }
}
