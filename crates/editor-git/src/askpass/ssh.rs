use super::{Diagnostic, Prompt};

pub(super) struct SshPrompts {
    host: String,
    confirmed: bool,
    pub confirming: bool,
    password: bool,
}

impl SshPrompts {
    pub fn new(host: &str) -> Self {
        Self {
            host: host.to_owned(),
            confirmed: false,
            confirming: false,
            password: false,
        }
    }

    pub fn accept(&mut self, prompt: &mut Prompt, repeated: bool) -> Result<(), Diagnostic> {
        fn canonical(host: &str) -> &str {
            host.strip_suffix(":22").unwrap_or(host)
        }
        let matches = canonical(&prompt.host) == canonical(&self.host);
        self.confirming = prompt.kind == "confirm";
        match prompt.kind {
            "confirm" => {
                if self.confirmed || prompt.host.is_empty() || prompt.fingerprint.is_empty() {
                    return Err(Diagnostic::HostKeyRejected);
                }
                if !matches {
                    return Err(Diagnostic::HostKeyMismatch);
                }
                self.confirmed = true;
            }
            // SSH can try several distinct identities. A second request for
            // the same key must not start another input loop.
            "passphrase" if !repeated => {}
            "password" if !self.password && !repeated => {
                // A normal "user@host's password:" omits the target port.
                if !prompt.host.is_empty()
                    && !matches
                    && !self
                        .host
                        .strip_prefix(&prompt.host)
                        .is_some_and(|port| port.starts_with(':'))
                {
                    return Err(Diagnostic::Authentication);
                }
                self.password = true;
            }
            _ => return Err(Diagnostic::Authentication),
        }
        prompt.host.clone_from(&self.host);
        Ok(())
    }
}
