//! OSC state only. No clipboard, file, title-bar or PTY access.
use super::Rgb;
use std::fmt::Write;

pub const MAX_OSC_BYTES: usize = 4096;
pub const MAX_REPLY_BYTES: usize = 8192;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Palette {
    pub indexed: [Rgb; 256],
    pub foreground: Rgb,
    pub background: Rgb,
    pub cursor: Rgb,
}

impl Default for Palette {
    fn default() -> Self {
        // xterm.js default theme, then the 6x6x6 cube and grayscale ramp.
        const BASE: [u32; 16] = [
            0x2e3436, 0xcc0000, 0x4e9a06, 0xc4a000, 0x3465a4, 0x75507b, 0x06989a, 0xd3d7cf,
            0x555753, 0xef2929, 0x8ae234, 0xfce94f, 0x729fcf, 0xad7fa8, 0x34e2e2, 0xeeeeec,
        ];
        const CUBE: [u8; 6] = [0, 95, 135, 175, 215, 255];
        let indexed = std::array::from_fn(|i| match i {
            0..=15 => {
                let [_, r, g, b] = BASE[i].to_be_bytes();
                [r, g, b]
            }
            16..=231 => {
                let offset = i - 16;
                [CUBE[offset / 36], CUBE[offset / 6 % 6], CUBE[offset % 6]]
            }
            _ => [8 + 10 * (i - 232) as u8; 3],
        });
        Self {
            indexed,
            foreground: [255; 3],
            background: [0; 3],
            cursor: [255; 3],
        }
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct Osc {
    pub(super) integration: super::integration::Integration,
    pub(super) initial: Palette,
    pub(super) palette: Palette,
    // Slots 0..15 are theme ANSI colors, 16..18 are FG, BG and cursor.
    // A program can explicitly set a color equal to the initial value.
    theme_overrides: u32,
    title: String,
    replies: String,
    dropped: u64,
}

impl Osc {
    pub fn title(&self) -> &str {
        &self.title
    }
    pub fn theme_overrides(&self) -> u32 {
        self.theme_overrides
    }
    pub fn palette(&self) -> &Palette {
        &self.palette
    }
    pub fn dropped_replies(&self) -> u64 {
        self.dropped
    }
    pub(super) fn take_replies(&mut self) -> String {
        std::mem::take(&mut self.replies)
    }

    pub(super) fn dispatch(
        &mut self,
        body: &str,
        screen: &mut super::Screen,
        commands: &mut super::commands::Commands,
    ) {
        let (id, data) = body.split_once(';').unwrap_or((body, ""));
        if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit()) {
            return;
        }
        let Ok(code) = id.parse::<u16>() else { return };
        match code {
            8 => screen.links.update(data),
            7 | 9 | 133 | 633 | 1337 => {
                self.integration.handle(code, data);
                commands.handle(screen, code, data, &self.integration);
            }
            0 | 2 => {
                self.title.clear();
                self.title.extend(data.chars().filter(|c| !c.is_control()));
            }
            4 => {
                let mut fields = data.split(';');
                while let (Some(slot), Some(spec)) = (fields.next(), fields.next()) {
                    if let Some(index) = index(slot) {
                        self.change(4, Some(index), spec);
                    }
                }
            }
            10..=12 => {
                for (target, spec) in (code..=12).zip(data.split(';')) {
                    self.change(target, None, spec);
                }
            }
            104 if data.is_empty() => {
                self.palette.indexed = self.initial.indexed;
                self.theme_overrides &= !0xffff;
            }
            104 => {
                for i in data.split(';').filter_map(index) {
                    self.palette.indexed[i] = self.initial.indexed[i];
                    if i < 16 {
                        self.theme_overrides &= !(1 << i);
                    }
                }
            }
            110 => {
                self.palette.foreground = self.initial.foreground;
                self.theme_overrides &= !(1 << 16);
            }
            111 => {
                self.palette.background = self.initial.background;
                self.theme_overrides &= !(1 << 17);
            }
            112 => {
                self.palette.cursor = self.initial.cursor;
                self.theme_overrides &= !(1 << 18);
            }
            _ => {}
        }
    }

    fn change(&mut self, code: u16, index: Option<usize>, spec: &str) {
        let color = match (code, index) {
            (4, Some(i)) => &mut self.palette.indexed[i],
            (10, _) => &mut self.palette.foreground,
            (11, _) => &mut self.palette.background,
            (12, _) => &mut self.palette.cursor,
            _ => return,
        };
        if spec == "?" {
            let [r, g, b] = color.map(|v| u16::from(v) * 257);
            let mut reply = format!("\x1b]{code};");
            if let Some(i) = index {
                write!(reply, "{i};").unwrap();
            }
            write!(reply, "rgb:{r:04x}/{g:04x}/{b:04x}\x1b\\").unwrap();
            if self.replies.len() + reply.len() <= MAX_REPLY_BYTES {
                self.replies.push_str(&reply);
            } else {
                self.dropped = self.dropped.saturating_add(1);
            }
        } else if let Some(rgb) = parse_color(spec) {
            *color = rgb;
            match index {
                Some(i) if i < 16 => self.theme_overrides |= 1 << i,
                None => self.theme_overrides |= 1 << (code + 6),
                _ => {}
            }
        }
    }
}

fn index(slot: &str) -> Option<usize> {
    if !slot.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    slot.parse::<u8>().ok().map(usize::from)
}

fn parse_color(spec: &str) -> Option<Rgb> {
    // '#' takes the high bits. 'rgb:' scales each component to the full range.
    let mut rgb = [0; 3];
    if let Some(hex) = spec.strip_prefix('#') {
        if !matches!(hex.len(), 3 | 6 | 9 | 12) || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        let width = hex.len() / 3;
        for (i, out) in rgb.iter_mut().enumerate() {
            let n = u32::from_str_radix(&hex[i * width..(i + 1) * width], 16).ok()?;
            *out = ((n << 4) >> (4 * (width - 1))) as u8;
        }
    } else {
        if !spec.get(..4)?.eq_ignore_ascii_case("rgb:") {
            return None;
        }
        let mut fields = spec[4..].split('/');
        let width = fields.clone().next()?.len();
        if !(1..=4).contains(&width) {
            return None;
        }
        let max = (1u32 << (4 * width)) - 1;
        for out in &mut rgb {
            let field = fields.next()?;
            if field.len() != width || !field.bytes().all(|b| b.is_ascii_hexdigit()) {
                return None;
            }
            let n = u32::from_str_radix(field, 16).ok()?;
            *out = ((n * 255 + max / 2) / max) as u8;
        }
        if fields.next().is_some() {
            return None;
        }
    }
    Some(rgb)
}
