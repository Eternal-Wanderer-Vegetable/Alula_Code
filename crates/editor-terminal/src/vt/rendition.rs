//! Store logical colors, so changing the palette affects existing cells.
use super::Cell;

pub type Rgb = [u8; 3];

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Color {
    #[default]
    Default,
    Indexed(u8),
    Rgb(Rgb),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Rendition {
    pub foreground: Color,
    pub background: Color,
    pub bold: bool,
    pub dim: bool,
    pub italic: bool,
    pub underline: bool,
    pub blink: bool,
    pub inverse: bool,
    pub invisible: bool,
    pub strike: bool,
}

impl Rendition {
    pub(super) fn blank(self) -> Cell {
        Cell {
            style: Self {
                background: self.background,
                ..Self::default()
            },
            ..Cell::default()
        }
    }

    pub(super) fn apply(&mut self, raw: &[u8]) {
        if !raw
            .iter()
            .all(|b| b.is_ascii_digit() || matches!(b, b';' | b':'))
        {
            return;
        }
        let mut params = raw.split(|b| *b == b';');
        while let Some(field) = params.next() {
            let mut parts = field.split(|b| *b == b':');
            let Some(code) = number(parts.next().unwrap()) else {
                continue;
            };
            match code {
                0 => *self = Self::default(),
                1 => self.bold = true,
                2 => self.dim = true,
                3 => self.italic = true,
                4 => self.underline = parts.next() != Some(b"0"),
                5 => self.blink = true,
                7 => self.inverse = true,
                8 => self.invisible = true,
                9 => self.strike = true,
                21 => self.underline = true,
                22 => {
                    self.bold = false;
                    self.dim = false;
                }
                23 => self.italic = false,
                24 => self.underline = false,
                25 => self.blink = false,
                27 => self.inverse = false,
                28 => self.invisible = false,
                29 => self.strike = false,
                30..=37 => self.foreground = Color::Indexed(code - 30),
                40..=47 => self.background = Color::Indexed(code - 40),
                90..=97 => self.foreground = Color::Indexed(code - 90 + 8),
                100..=107 => self.background = Color::Indexed(code - 100 + 8),
                39 => self.foreground = Color::Default,
                49 => self.background = Color::Default,
                38 | 48 | 58 => {
                    // Consume underline color parameters too, so their components
                    // never leak into foreground/background or the style flags.
                    let color = if field.contains(&b':') {
                        extended(&mut parts, true)
                    } else {
                        extended(&mut params, false)
                    };
                    if let Some(color) = color {
                        match code {
                            38 => self.foreground = color,
                            48 => self.background = color,
                            _ => {}
                        }
                    }
                }
                _ => {}
            }
        }
    }
}

fn number(s: &[u8]) -> Option<u8> {
    s.iter()
        .try_fold(0u8, |n, b| n.checked_mul(10)?.checked_add(b - b'0'))
}

fn extended<'a>(params: &mut impl Iterator<Item = &'a [u8]>, colon: bool) -> Option<Color> {
    match number(params.next()?)? {
        5 => Some(Color::Indexed(number(params.next()?)?)),
        2 => {
            // In colon form the first subparameter is the color-space id.
            if colon {
                params.next()?;
            }
            let [r, g, b] = std::array::from_fn(|_| match params.next() {
                Some(channel) => number(channel),
                None if colon => Some(0),
                None => None,
            });
            Some(Color::Rgb([r?, g?, b?]))
        }
        _ => None,
    }
}
