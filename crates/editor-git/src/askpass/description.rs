use super::Prompt;

// Parse only the known Git and OpenSSH fragments. Never pass a URL, user,
// filesystem path or unrecognized prompt through to the UI.
pub(super) fn describe(id: u64, pid: u32, text: &str, confirm: bool) -> Prompt {
    let original = text.trim();
    let text = original.to_ascii_lowercase();
    let (kind, host) = if confirm || text.contains("are you sure you want to continue connecting") {
        let host = text
            .strip_prefix("the authenticity of host '")
            .and_then(|s| s.split_once('\''))
            .and_then(|(s, _)| s.split_ascii_whitespace().next());
        ("confirm", host.and_then(ssh_server))
    } else if text.starts_with("enter passphrase") || text.starts_with("passphrase") {
        ("passphrase", None)
    } else if let Some(s) = text.strip_prefix("username for ") {
        ("username", authority(s))
    } else if let Some(s) = text.strip_prefix("password for ") {
        ("password", authority(s))
    } else {
        let host = text
            .strip_suffix("'s password:")
            .and_then(|s| s.rsplit_once('@'))
            .map(|(_, h)| h);
        ("password", host.and_then(ssh_server))
    };
    Prompt {
        id,
        pid,
        kind,
        host: host.unwrap_or_default(),
        https: false,
        fingerprint: if kind == "confirm" {
            fingerprint(original).unwrap_or_default().to_owned()
        } else {
            String::new()
        },
    }
}

// OpenSSH brackets every host on a non-default port, including IPv4 and
// DNS. Normalize that spelling to the authority displayed for the request.
fn ssh_server(value: &str) -> Option<String> {
    if let Some((name, port)) = value.strip_prefix('[').and_then(|v| v.split_once("]:")) {
        if !name.contains(':') {
            return server(&format!("{name}:{port}"));
        }
    }
    if let Ok(ip) = value.parse::<std::net::Ipv6Addr>() {
        return Some(format!("[{ip}]"));
    }
    server(value)
}

fn fingerprint(text: &str) -> Option<&str> {
    let mut keys = text.lines().filter_map(|line| {
        line.split_once(" key fingerprint is ")
            .or_else(|| line.split_once(" key fingerprint is: "))
    });
    let (_, value) = keys.next()?;
    if keys.next().is_some() {
        return None;
    }
    let value = value.strip_suffix('.').unwrap_or(value);
    if let Some(hash) = value.strip_prefix("SHA256:") {
        if hash.len() == 43
            && hash
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/'))
        {
            return Some(value);
        }
    }
    if let Some(hash) = value.strip_prefix("MD5:") {
        if hash.len() == 47
            && hash
                .split(':')
                .all(|pair| pair.len() == 2 && pair.bytes().all(|b| b.is_ascii_hexdigit()))
        {
            return Some(value);
        }
    }
    None
}

fn authority(s: &str) -> Option<String> {
    let url = s.strip_prefix('\'')?.strip_suffix("':")?;
    let (scheme, rest) = url.split_once("://")?;
    if !matches!(scheme, "http" | "https" | "ssh") || rest.contains(['\\', '\'', '\r', '\n']) {
        return None;
    }
    let authority = rest.split(['/', '?', '#']).next()?;
    if authority.bytes().any(|b| b.is_ascii_whitespace()) {
        return None;
    }
    server(authority.split_once('@').map_or(authority, |(_, h)| h))
}

pub(crate) fn server(authority: &str) -> Option<String> {
    let (host, port) = if let Some(v6) = authority.strip_prefix('[') {
        let (addr, port) = v6.split_once(']')?;
        let ip = addr.parse::<std::net::Ipv6Addr>().ok()?;
        (
            format!("[{ip}]"),
            if port.is_empty() {
                None
            } else {
                Some(port.strip_prefix(':')?)
            },
        )
    } else {
        let (h, port) = authority
            .split_once(':')
            .map_or((authority, None), |(h, p)| (h, Some(p)));
        let h = safe_host(h)?.to_ascii_lowercase();
        (h, port)
    };
    if let Some(value) = port {
        let number = value.parse::<u16>().ok()?;
        if number == 0 || value != number.to_string() {
            return None;
        }
        Some(format!("{host}:{number}"))
    } else {
        Some(host)
    }
}

fn safe_host(host: &str) -> Option<&str> {
    if host.parse::<std::net::IpAddr>().is_ok() || host == "localhost" {
        return Some(host);
    }
    if host.len() > 253 || !host.contains('.') {
        return None;
    }
    host.split('.')
        .all(|label| {
            !label.is_empty()
                && label.len() <= 63
                && !label.starts_with('-')
                && !label.ends_with('-')
                && label
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
        .then_some(host)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_known_authorities_reach_the_window() {
        for (text, kind, host) in [
            (
                "Username for 'https://EXAMPLE.test/path?ignored': ",
                "username",
                "example.test",
            ),
            (
                "Password for 'https://user:ignored@server.test:443/a':",
                "password",
                "server.test:443",
            ),
            (
                "Password for 'https://user@[::1]:80/x':",
                "password",
                "[::1]:80",
            ),
            ("user@server.test's password:", "password", "server.test"),
            ("Enter passphrase for key 'C:/用户/私钥':", "passphrase", ""),
            ("Password for 'https://user@a@server.test':", "password", ""),
            ("Password for 'https://user@a.test:bad':", "password", ""),
            ("Password for 'https://a.test\r\nusername':", "password", ""),
            (
                "Password for 'https://a.test\\user@b.test':",
                "password",
                "",
            ),
            ("Password for 'file:///tmp/ignored':", "password", ""),
            ("Unknown prompt containing user@server.test", "password", ""),
        ] {
            let prompt = describe(1, 2, text, false);
            assert_eq!(prompt.kind, kind);
            assert_eq!(prompt.host, host);
            assert!(prompt.fingerprint.is_empty());
        }
    }

    #[test]
    fn confirm_exposes_only_the_host_and_a_well_formed_fingerprint() {
        let text = |hash: &str| {
            format!(
                "The authenticity of host 'git.example.test (127.0.0.1)' can't be established.\r\n\
             ED25519 key fingerprint is {hash}.\r\n\
             Are you sure you want to continue connecting (yes/no/[fingerprint])?"
            )
        };
        for value in [
            "SHA256:Abcdefghijklmnopqrstuvwxyz0123456789+/ABCDE",
            "MD5:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef",
        ] {
            let prompt = describe(1, 2, &text(value), false);
            assert_eq!(prompt.kind, "confirm");
            assert_eq!(prompt.host, "git.example.test");
            assert_eq!(prompt.fingerprint, value);
            // OpenSSH 10.6 uses a colon and omits the trailing period.
            let modern = text(value)
                .replace("is ", "is: ")
                .replace(".\r\nAre", "\r\nAre");
            assert_eq!(describe(1, 2, &modern, false).fingerprint, value);
            let duplicate = format!("{modern}\nED25519 key fingerprint is {value}.");
            assert!(describe(1, 2, &duplicate, false).fingerprint.is_empty());
        }
        for invalid in ["SHA256:short", "MD5:01:23:45", "unrecognized"] {
            assert!(describe(1, 2, &text(invalid), true).fingerprint.is_empty());
        }
        let unknown = describe(1, 2, "unknown account@server.test", true);
        assert_eq!(unknown.kind, "confirm");
        assert!(unknown.host.is_empty() && unknown.fingerprint.is_empty());
    }
}
