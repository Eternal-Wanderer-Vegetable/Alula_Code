//! Position conversion at the language protocol boundary.

use super::{line_content_char_len, TextBuffer};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum PositionEncoding {
    Utf8,
    #[default]
    Utf16,
    Utf32,
}

impl TextBuffer {
    /// Compare two snapshots byte for byte without copying their text.
    pub fn same_text(&self, other: &Self) -> bool {
        self.rope.bytes().eq(other.rope.bytes())
    }

    /// Resolve an editor offset to a protocol position. CRLF has one logical
    /// boundary, so an offset between CR and LF cannot describe a wire edit.
    pub fn encoded_position(
        &self,
        offset_utf16: usize,
        encoding: PositionEncoding,
    ) -> Option<(u64, u64)> {
        let index = self.char_idx_at_utf16(offset_utf16).ok()?;
        let line = self.rope.char_to_line(index);
        let column = index - self.rope.line_to_char(line);
        let content = self.rope.line(line);
        if column > line_content_char_len(content) {
            return None;
        }
        let encoded_column = match encoding {
            PositionEncoding::Utf8 => content.char_to_byte(column),
            PositionEncoding::Utf16 => content.char_to_utf16_cu(column),
            PositionEncoding::Utf32 => column,
        };
        Some((line as u64, encoded_column as u64))
    }

    /// Resolve a protocol position to the absolute editor offset. A position
    /// past a valid line's content clamps to its end per LSP. A missing line
    /// or a position inside a Unicode scalar has no editor boundary.
    pub fn offset_at_encoded_position(
        &self,
        line: u64,
        column: u64,
        encoding: PositionEncoding,
    ) -> Option<usize> {
        let line = usize::try_from(line).ok()?;
        let column = usize::try_from(column).ok()?;
        if line >= self.rope.len_lines() {
            return None;
        }
        let slice = self.rope.line(line);
        let content = slice.slice(..line_content_char_len(slice));
        let character = match encoding {
            PositionEncoding::Utf8 => {
                let column = column.min(content.len_bytes());
                let character = content.byte_to_char(column);
                (content.char_to_byte(character) == column).then_some(character)?
            }
            PositionEncoding::Utf16 => {
                let column = column.min(content.len_utf16_cu());
                let character = content.utf16_cu_to_char(column);
                (content.char_to_utf16_cu(character) == column).then_some(character)?
            }
            PositionEncoding::Utf32 => column.min(content.len_chars()),
        };
        Some(
            self.rope
                .char_to_utf16_cu(self.rope.line_to_char(line) + character),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn protocol_position_boundaries_preserve_bom_zwj_combining_and_crlf() {
        let text = "\u{feff}👩\u{200d}💻e\u{301}\r\n下一行";
        let doc = TextBuffer::open(text);
        let cluster = "\u{feff}👩\u{200d}💻";
        let end = "\u{feff}👩\u{200d}💻e\u{301}";
        let offset = cluster.encode_utf16().count();
        let line_end = end.encode_utf16().count();
        for (encoding, column) in [
            (PositionEncoding::Utf8, cluster.len()),
            (PositionEncoding::Utf16, cluster.encode_utf16().count()),
            (PositionEncoding::Utf32, cluster.chars().count()),
        ] {
            assert_eq!(
                doc.encoded_position(offset, encoding),
                Some((0, column as u64))
            );
            assert_eq!(
                doc.offset_at_encoded_position(0, column as u64, encoding),
                Some(offset)
            );
            assert_eq!(
                doc.offset_at_encoded_position(0, 999, encoding),
                Some(line_end)
            );
            assert_eq!(doc.encoded_position(line_end + 1, encoding), None);
            assert_eq!(doc.encoded_position(line_end + 2, encoding), Some((1, 0)));
            assert_eq!(doc.offset_at_encoded_position(2, 0, encoding), None);
        }
        assert_eq!(
            doc.offset_at_encoded_position(0, 4, PositionEncoding::Utf8),
            None
        );
        assert_eq!(
            doc.offset_at_encoded_position(0, 2, PositionEncoding::Utf16),
            None
        );
    }
}
