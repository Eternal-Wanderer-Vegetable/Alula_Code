//! A force approval binds one branch, one receiver and one policy. Never
//! derive an updated lease from a background fetch at execution time.
use super::super::execute_local;
use crate::{Failure, Invocation};
use std::sync::atomic::AtomicBool;

#[derive(Clone, Copy)]
pub(super) enum Force<'a> {
    Plain,
    Lease(&'a str),
    Includes(&'a str),
}

impl<'a> Force<'a> {
    pub fn parse(args: &mut &[String], receipt: &'a str, size: usize) -> Option<Self> {
        let (expect, rest, includes) = match *args {
            [mode, tail @ ..] if mode == "--force" && receipt == "force" => {
                *args = tail;
                return Some(Self::Plain);
            }
            [mode, flag, tail @ ..]
                if mode == "--force-with-lease" && flag == "--force-if-includes" =>
            {
                (receipt.strip_prefix("includes:")?, tail, true)
            }
            [mode, tail @ ..] if mode == "--force-with-lease" => {
                (receipt.strip_prefix("lease:")?, tail, false)
            }
            _ => return None,
        };
        // An empty expectation is creation-only. An all-zero string is
        // not a receipt for a tracking ref.
        if !expect.is_empty()
            && (expect.len() != size
                || !expect
                    .bytes()
                    .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
                || expect.bytes().all(|b| b == b'0'))
        {
            return None;
        }
        *args = rest;
        Some(if includes {
            Self::Includes(expect)
        } else {
            Self::Lease(expect)
        })
    }

    pub fn lease(self) -> Option<&'a str> {
        match self {
            Self::Plain => None,
            Self::Lease(oid) | Self::Includes(oid) => Some(oid),
        }
    }
}

fn reflog(
    req: &Invocation,
    reference: &str,
    count: usize,
    cancelled: &AtomicBool,
) -> Result<Vec<(String, u64)>, Failure> {
    let out = execute_local(
        Invocation {
            executable: req.executable.clone(),
            root: req.root.clone(),
            args: [
                "log",
                "-g",
                "--no-color",
                "--no-show-signature",
                "--format=%H%x00%gD",
                "--date=unix",
                &format!("-n{count}"),
                reference,
                "--",
            ]
            .map(String::from)
            .into(),
            timeout_ms: req.timeout_ms.min(5000),
        },
        cancelled,
    )?;
    if out.exit_code != 0 || !out.stderr.is_empty() {
        return Err(Failure::WriteChanged);
    }
    std::str::from_utf8(&out.stdout)
        .map_err(|_| Failure::WriteChanged)?
        .lines()
        .map(|row| {
            let (oid, selector) = row.split_once('\0').ok_or(Failure::WriteChanged)?;
            if !matches!(oid.len(), 40 | 64) || !oid.bytes().all(|b| b.is_ascii_hexdigit()) {
                return Err(Failure::WriteChanged);
            }
            let time = selector
                .strip_prefix(reference)
                .and_then(|s| s.strip_prefix("@{"))
                .and_then(|s| s.strip_suffix('}'))
                .and_then(|s| s.parse().ok())
                .ok_or(Failure::WriteChanged)?;
            Ok((oid.to_owned(), time))
        })
        .collect()
}

// --force-if-includes is a no-op with an explicit lease. Keep the explicit
// compare-and-swap and independently check reachability, like remote.c's
// is_reachable_in_reflog. Include the first entry older than the tracking
// ref's latest reflog timestamp. Bounded history fails closed.
pub(super) fn includes(
    req: &Invocation,
    current: &str,
    tracking: &str,
    expected: &str,
    cancelled: &AtomicBool,
) -> Result<bool, Failure> {
    if expected.is_empty() {
        return Ok(true);
    }
    let since = match reflog(req, tracking, 1, cancelled)?.first() {
        Some((id, timestamp)) if id == expected => *timestamp,
        Some(_) => return Err(Failure::WriteChanged),
        None => 0,
    };
    let mut tips = Vec::new();
    for (id, timestamp) in reflog(req, current, 1024, cancelled)? {
        if id == expected {
            return Ok(true);
        }
        tips.push(id);
        if timestamp < since {
            break;
        }
    }
    // Is expected excluded by at least one of these tips? Split to keep
    // well below the Windows command-line length limit, including SHA-256.
    for batch in tips.chunks(256) {
        let mut args =
            Vec::from(["rev-list", "--max-count=1", expected, "--not"].map(String::from));
        args.extend_from_slice(batch);
        args.push("--".into());
        let out = execute_local(
            Invocation {
                executable: req.executable.clone(),
                root: req.root.clone(),
                args,
                timeout_ms: req.timeout_ms.min(5000),
            },
            cancelled,
        )?;
        if out.exit_code != 0 || !out.stderr.is_empty() {
            return Err(Failure::WriteChanged);
        }
        if out.stdout.is_empty() {
            return Ok(true);
        }
    }
    Ok(false)
}
