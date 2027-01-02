use super::{Screen, MAX_OSC_BYTES};

pub const MAX_CSI_BYTES: usize = 128;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Fault {
    InvalidUtf8,
    OverlongCell,
    Interrupted,
    OverlongCsi,
    OverlongOsc,
    Incomplete,
}

/// Offsets are consumed PTY bytes (exclusive), independent of feed boundaries.
#[derive(Default, Debug, Clone, Copy, PartialEq, Eq)]
pub struct Recovery {
    pub consumed: u64,
    pub faults: u64,
    pub last: Option<(u64, Fault)>,
}

#[derive(Default, PartialEq, Eq, Clone, Copy)]
enum State {
    #[default]
    Ground,
    Escape,
    Intermediate,
    Csi,
    IgnoreCsi,
    Osc,
    OscEscape,
    IgnoreOsc,
    String,
}

#[derive(Default)]
pub(super) struct Parser {
    state: State,
    pub recovery: Recovery,
    csi: Vec<u8>,
    pub osc: super::Osc,
    pub commands: super::commands::Commands,
    body: Vec<u8>,
    utf8: [u8; 4],
    pending: usize,
}

impl Parser {
    fn fault(&mut self, fault: Fault) {
        self.osc.integration.interrupt();
        self.commands.interrupt();
        self.recovery.faults = self.recovery.faults.saturating_add(1);
        self.recovery.last = Some((self.recovery.consumed, fault));
        self.state = State::Ground;
        self.csi.clear();
        self.pending = 0;
        self.body.clear();
    }

    pub fn finish(&mut self) {
        self.commands.interrupt();
        if self.pending != 0 || self.state != State::Ground {
            self.fault(Fault::Incomplete);
        }
    }

    pub fn feed(&mut self, screen: &mut Screen, bytes: &[u8]) {
        for &b in bytes {
            let faults = self.recovery.faults;
            // Reprocess a non-continuation, especially ESC, as its own input.
            if self.pending != 0 && b & 0xc0 != 0x80 {
                self.fault(Fault::InvalidUtf8);
            }
            self.recovery.consumed = self.recovery.consumed.saturating_add(1);
            self.byte(screen, b);
            if self.recovery.faults != faults {
                screen.links.active = 0;
            }
        }
    }

    fn end_osc(&mut self, screen: &mut Screen) {
        self.state = State::Ground;
        match std::str::from_utf8(&self.body) {
            Ok(text) => self.osc.dispatch(text, screen, &mut self.commands),
            Err(_) => self.fault(Fault::InvalidUtf8),
        }
        self.body.clear();
    }

    fn byte(&mut self, screen: &mut Screen, b: u8) {
        use State::*;
        if b < 32 || b == 127 {
            screen.can_join = false;
        }
        if self.state == OscEscape {
            if b == b'\\' {
                self.end_osc(screen);
                return;
            }
            // An unrelated escape aborts this OSC. Dispatch its final byte once.
            self.fault(Fault::Interrupted);
            self.state = Escape;
        }
        match b {
            0x1b if self.state == Osc => {
                self.state = OscEscape;
                return;
            }
            0x1b => {
                if !matches!(self.state, Ground | String | IgnoreOsc) {
                    self.fault(Fault::Interrupted);
                }
                self.state = Escape;
                return;
            }
            0x18 | 0x1a => {
                if self.state != Ground {
                    self.fault(Fault::Interrupted);
                }
                return;
            }
            7 if self.state == Osc => {
                self.end_osc(screen);
                return;
            }
            _ if self.state == String => return,
            _ if self.state == Osc => {
                if self.body.len() == MAX_OSC_BYTES {
                    self.fault(Fault::OverlongOsc);
                    self.state = IgnoreOsc;
                } else {
                    self.body.push(b);
                }
                return;
            }
            7 if self.state == IgnoreOsc => {
                self.state = Ground;
                return;
            }
            _ if self.state == IgnoreOsc => return,
            0..=31 | 127 => {
                screen.control(b);
                return;
            }
            _ => {}
        }
        match self.state {
            Ground if b < 128 => {
                screen.print(char::from(b));
            }
            Ground => self.decode(screen, b),
            Escape => {
                self.state = match b {
                    b'[' => {
                        self.csi.clear();
                        Csi
                    }
                    b']' => Osc,
                    b'P' | b'^' | b'_' | b'X' => String,
                    0x20..=0x2f => Intermediate,
                    _ => {
                        if b == b'c' {
                            self.commands = Default::default();
                        }
                        screen.escape(b);
                        Ground
                    }
                };
            }
            Intermediate if b >= 0x30 => self.state = Ground,
            Csi | IgnoreCsi if (0x40..=0x7e).contains(&b) => {
                if self.state == Csi {
                    screen.csi(&self.csi, b);
                }
                self.csi.clear();
                self.state = Ground;
            }
            Csi if self.csi.len() == MAX_CSI_BYTES => {
                self.fault(Fault::OverlongCsi);
                self.state = IgnoreCsi;
            }
            Csi => self.csi.push(b),
            _ => {}
        }
    }

    fn decode(&mut self, screen: &mut Screen, byte: u8) {
        self.utf8[self.pending] = byte;
        self.pending += 1;
        match std::str::from_utf8(&self.utf8[..self.pending]) {
            Ok(s) => {
                let ch = s.chars().next().unwrap();
                self.pending = 0;
                if !ch.is_control() && ch != '\u{feff}' && !screen.print(ch) {
                    self.fault(Fault::OverlongCell);
                }
            }
            Err(e) if e.error_len().is_none() => {}
            Err(_) => self.fault(Fault::InvalidUtf8),
        }
    }
}
