//! Per-VT capability detection. Never retain payloads, expose the launch nonce
//! or infer that the terminal itself is trusted from one authenticated field.
use super::Terminal;

#[derive(Debug, Default, PartialEq, Eq, Clone, Copy)]
pub enum ShellProtocol {
    #[default]
    Off,
    FinalTerm,
    VsCode,
}

#[derive(Debug, Default, PartialEq, Eq, Clone, Copy)]
pub struct ShellCapabilities {
    pub protocol: ShellProtocol,
    pub commands: bool,
    pub rich: bool,
    pub marks: bool,
    /// None = not seen. Some(false) = reported without a valid nonce.
    pub cwd: Option<bool>,
    pub command_line: Option<bool>,
    pub environment: Option<bool>,
}

#[derive(Default, PartialEq, Eq)]
pub(super) struct Integration {
    nonce: Option<String>,
    batch: Option<bool>,
    capabilities: ShellCapabilities,
}

impl std::fmt::Debug for Integration {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.capabilities.fmt(f)
    }
}

impl Terminal {
    /// Install once on a fresh VT, before accepting any output from this PTY.
    pub fn set_shell_nonce(&mut self, nonce: String) {
        if self.recovery().consumed == 0
            && self.parser.osc.integration.nonce.is_none()
            && nonce.len() == 32
            && nonce.bytes().all(|b| b.is_ascii_hexdigit())
        {
            self.parser.osc.integration.nonce = Some(nonce);
        }
    }

    pub fn shell_capabilities(&self) -> ShellCapabilities {
        self.parser.osc.integration.capabilities
    }
}

impl Integration {
    pub(super) fn authenticates(&self, nonce: Option<&str>) -> bool {
        self.nonce.is_some() && nonce == self.nonce.as_deref()
    }

    pub(super) fn interrupt(&mut self) {
        self.batch = None;
    }

    pub(super) fn handle(&mut self, code: u16, data: &str) {
        let caps = &mut self.capabilities;
        match code {
            633 => {}
            133 if matches!(data.split(';').next(), Some("A" | "B" | "C" | "D")) => {
                if caps.protocol == ShellProtocol::Off {
                    caps.protocol = ShellProtocol::FinalTerm;
                }
                if data.split(';').next() == Some("A") {
                    caps.command_line = None;
                }
                caps.commands = true;
                return;
            }
            1337 if data.split(';').next() == Some("SetMark") => {
                caps.marks = true;
                return;
            }
            _ => {
                let path = match code {
                    7 => data
                        .strip_prefix("file://")
                        .and_then(|s| s.split_once('/'))
                        .map(|_| data),
                    9 => data.strip_prefix("9;"),
                    1337 => data.strip_prefix("CurrentDir="),
                    _ => None,
                };
                if path.is_some_and(|p| !p.is_empty() && !p.starts_with(';')) {
                    caps.cwd = Some(false);
                }
                return;
            }
        }

        let mut parts = data.split(';');
        let op = parts.next().unwrap_or_default();
        let a = parts.next();
        let b = parts.next();
        let c = parts.next();
        let matches = |value: Option<&str>| self.nonce.is_some() && value == self.nonce.as_deref();
        match op {
            "A" | "B" | "C" | "D" | "F" | "G" | "H" | "I" => {
                caps.commands = true;
                if op == "A" {
                    caps.command_line = None;
                }
            }
            "E" if a.is_some() => {
                caps.commands = true;
                caps.command_line = Some(matches(b) && c.is_none());
            }
            "P" => match a.and_then(|s| s.split_once('=')) {
                Some(("Cwd", dir)) if !dir.is_empty() => caps.cwd = Some(matches(b) && c.is_none()),
                Some(("HasRichCommandDetection", value @ ("True" | "False"))) => {
                    caps.commands = true;
                    caps.rich = value == "True";
                }
                Some((
                    "IsWindows" | "ContinuationPrompt" | "Prompt" | "PromptType" | "Task",
                    _,
                )) => {}
                _ => return,
            },
            "SetMark" => caps.marks = true,
            "EnvJson" => {
                self.batch = None;
                if !a.is_some_and(valid_environment) {
                    return;
                }
                caps.environment = Some(matches(b) && c.is_none());
            }
            "EnvSingleStart" => {
                self.batch = None;
                if !matches!(a, Some("0" | "1")) {
                    return;
                }
                self.batch = Some(
                    (a == Some("1") || caps.environment != Some(false))
                        && matches(b)
                        && c.unwrap_or_default().is_empty()
                        && parts.next().is_none(),
                );
            }
            "EnvSingleEntry" | "EnvSingleDelete" => {
                let Some(trusted) = &mut self.batch else {
                    return;
                };
                *trusted &= a.is_some_and(|k| !k.is_empty() && !k.contains('='))
                    && b.is_some()
                    && matches(c)
                    && parts.next().is_none();
            }
            "EnvSingleEnd" => {
                let Some(trusted) = self.batch.take() else {
                    return;
                };
                caps.environment =
                    Some(trusted && matches(a) && b.unwrap_or_default().is_empty() && c.is_none());
            }
            _ => return,
        }
        caps.protocol = ShellProtocol::VsCode;
    }
}

// OSC 633 escapes backslashes and encodes separators as \xHH. Decode only
// within the parser's size limit. Reject partial escapes.
pub(super) fn decode_field(data: &str) -> Option<String> {
    let mut chars = data.chars();
    let mut decoded = String::with_capacity(data.len());
    while let Some(ch) = chars.next() {
        if ch != '\\' {
            decoded.push(ch);
            continue;
        }
        match chars.next() {
            Some('\\') => decoded.push('\\'),
            Some('x' | 'X') => {
                let mut hex = || chars.next().and_then(|d| d.to_digit(16));
                let (hi, lo) = (hex()?, hex()?);
                decoded.push((hi * 16 + lo) as u8 as char);
            }
            _ => return None,
        }
    }
    Some(decoded)
}

fn valid_environment(data: &str) -> bool {
    let Some(decoded) = decode_field(data) else {
        return false;
    };
    serde_json::from_str::<serde_json::Value>(&decoded).is_ok_and(|v| {
        v.as_object()
            .is_some_and(|m| m.values().all(|x| x.is_string() || x.is_null()))
    })
}
