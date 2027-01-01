//! Stateless searches of a single retained screen revision. Offsets never
//! escape the query: the frontend gets inclusive cell ranges, not line text.
use super::Screen;
use regex::RegexBuilder;

pub const FIND_LIMIT: usize = 20_000;
const SEPARATORS: &str = r##" ~!@#$%^&*()+`-=[]{}|\;:"',./<>?"##;

#[derive(Debug, Default, PartialEq, Eq)]
pub struct FindResults {
    /// [start column, start row, end column, end row] in buffer order.
    pub matches: Vec<[usize; 4]>,
    pub limited: bool,
}

struct Span {
    end: usize,
    row: usize,
    left: usize,
    right: usize,
}

impl Screen {
    pub fn find_matches(
        &self,
        query: &str,
        regex: bool,
        whole: bool,
        sensitive: bool,
    ) -> Result<FindResults, &'static str> {
        let mut result = FindResults::default();
        if query.is_empty() {
            return Ok(result);
        }
        if query.len() > 4096 {
            return Err("QueryTooLong");
        }
        let pattern = if regex {
            query.to_owned()
        } else {
            regex::escape(query)
        };
        let matcher = RegexBuilder::new(&pattern)
            .size_limit(1024 * 1024)
            .dfa_size_limit(1024 * 1024)
            .case_insensitive(!sensitive)
            .build()
            .map_err(|_| "InvalidRegex")?;
        // A regex iterator may scan the same suffix for successive matches.
        // Bound repeated work on the session owner even for zero-width hits.
        let started = std::time::Instant::now();
        let mut text = String::new();
        let mut spans = Vec::new();
        for y in 0..self.base() + self.rows() {
            let line = self.buffer_line(y).ok_or("InvalidRow")?;
            let next = self.buffer_line(y + 1).filter(|l| l.wrapped());
            let cols = match next {
                None => line.printed_columns(),
                Some(row)
                    if row.cells()[0].width() == 2
                        && line.cells()[self.cols() - 1].character.is_none()
                        && line.cells()[self.cols() - 1].width() == 1 =>
                {
                    self.cols() - 1
                }
                _ => self.cols(),
            };
            let map = line.text_map();
            for hit in map.hits().iter().take_while(|h| h.columns.start < cols) {
                text.push_str(&map.text()[hit.bytes.clone()]);
                spans.push(Span {
                    end: text.len(),
                    row: y,
                    left: hit.columns.start,
                    right: hit.columns.end - 1,
                });
            }
            if next.is_some() {
                continue;
            }
            let mut consumed = 0;
            for found in matcher.find_iter(&text) {
                if regex && started.elapsed() > std::time::Duration::from_secs(1) {
                    return Err("SearchTimeout");
                }
                if found.is_empty() || found.start() < consumed {
                    continue;
                }
                if whole
                    && (text[..found.start()]
                        .chars()
                        .next_back()
                        .is_some_and(|c| !SEPARATORS.contains(c))
                        || text[found.end()..]
                            .chars()
                            .next()
                            .is_some_and(|c| !SEPARATORS.contains(c)))
                {
                    continue;
                }
                if result.matches.len() == FIND_LIMIT {
                    result.limited = true;
                    return Ok(result);
                }
                let first = &spans[spans.partition_point(|s| s.end <= found.start())];
                let last = &spans[spans.partition_point(|s| s.end < found.end())];
                result
                    .matches
                    .push([first.left, first.row, last.right, last.row]);
                consumed = last.end;
            }
            text.clear();
            spans.clear();
        }
        Ok(result)
    }
}
