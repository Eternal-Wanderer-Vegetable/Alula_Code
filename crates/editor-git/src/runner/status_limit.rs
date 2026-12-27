//! Bounded porcelain v1 -z reads. The host needs one complete extra entry
//! to distinguish a repository at the configured limit from one over it.
use super::Failure;
use std::io::{self, BufRead, BufReader, Read};
use std::sync::atomic::{AtomicBool, Ordering};

pub(super) const MAX_BYTES: usize = 4 * 1024 * 1024;
const OPTION: &str = "--alula-status-limit";

fn rename_threshold(arg: &str) -> bool {
    let Some(value) = arg
        .strip_prefix("--find-renames=")
        .and_then(|v| v.strip_suffix('%'))
    else {
        return false;
    };
    value.bytes().all(|b| b.is_ascii_digit() || b == b'.')
        && value.parse::<f64>().is_ok_and(|v| v > 0.0 && v <= 100.0)
}

/// Only the SCM branch-status query may carry a limit. In particular keep
/// other status reads (including write preconditions) complete or fail them.
pub(super) fn parse(args: &[String]) -> Result<Option<u32>, Failure> {
    if !args
        .iter()
        .take_while(|s| *s != "--")
        .enumerate()
        // A commit, stash or tag message is data, just like a path after --.
        .any(|(i, s)| s.starts_with(OPTION) && (i == 0 || args[i - 1] != "-m"))
    {
        return Ok(None);
    }
    let args = match args {
        [flag, rest @ ..] if flag == "--no-optional-locks" => rest,
        rest => rest,
    };
    let [op, porcelain, z, branch, ahead, options @ .., last] = args else {
        return Err(Failure::Invalid);
    };
    if op != "status"
        || porcelain != "--porcelain"
        || z != "-z"
        || branch != "--branch"
        || ahead != "--ahead-behind"
    {
        return Err(Failure::Invalid);
    }
    let options = match options {
        [arg, rest @ ..] if rename_threshold(arg) => rest,
        rest => rest,
    };
    let [mode, tail @ ..] = options else {
        return Err(Failure::Invalid);
    };
    if !matches!(
        mode.as_str(),
        "--untracked-files=all" | "--untracked-files=no"
    ) || !(tail.is_empty() || tail == ["--ignore-submodules"])
    {
        return Err(Failure::Invalid);
    }
    let limit = last
        .strip_prefix(OPTION)
        .and_then(|v| v.strip_prefix('='))
        .filter(|v| v.bytes().all(|b| b.is_ascii_digit()))
        .and_then(|v| v.parse::<u32>().ok())
        .filter(|&v| v <= i32::MAX as u32)
        .ok_or(Failure::Invalid)?;
    Ok(Some(limit))
}

pub(super) fn read_status(
    stream: impl Read,
    limit: u32,
    overflow: &AtomicBool,
    cutoff: &AtomicBool,
) -> io::Result<Vec<u8>> {
    let mut input = BufReader::new(stream.take(MAX_BYTES as u64 + 1));
    let mut output = Vec::new();
    let mut consumed = 0;
    let mut count = 0;
    let mut origin = false;
    let invalid = || io::Error::from(io::ErrorKind::InvalidData);
    loop {
        let start = output.len();
        let bytes = input.read_until(0, &mut output)?;
        if bytes == 0 {
            if origin {
                return Err(invalid());
            }
            return Ok(output);
        }
        consumed += bytes;
        if consumed > MAX_BYTES {
            overflow.store(true, Ordering::Release);
            return Ok(Vec::new());
        }
        if bytes < 2 || output.last() != Some(&0) {
            return Err(invalid());
        }
        let field = &output[start..output.len() - 1];
        if start == 0 {
            if !field.starts_with(b"## ") || field.len() < 4 {
                return Err(invalid());
            }
            continue;
        }
        if origin {
            origin = false;
        } else {
            if field.len() < 4 || field[2] != b' ' || field.starts_with(b"## ") {
                return Err(invalid());
            }
            if field.starts_with(b"?? ") && field.ends_with(b"/") {
                output.truncate(start);
                continue;
            }
            if field[..2].iter().any(|b| matches!(b, b'R' | b'C')) {
                origin = true;
                continue;
            }
        }
        count += 1;
        if count > limit {
            cutoff.store(true, Ordering::Release);
            return Ok(output);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn branch_query_shape_and_limit_are_exact() {
        let parse_args =
            |s: &str| parse(&s.split_whitespace().map(str::to_owned).collect::<Vec<_>>());
        let branch = "status --porcelain -z --branch --ahead-behind";
        let normal = format!("{branch} --untracked-files=all");
        let marker = "--alula-status-limit=2";
        assert_eq!(parse_args(&format!("{normal} {marker}")), Ok(Some(2)));
        let with_options = format!(
            "--no-optional-locks {branch} --find-renames=22.5% --untracked-files=no --ignore-submodules {marker}"
        );
        assert_eq!(parse_args(&with_options), Ok(Some(2)));
        assert_eq!(
            parse_args(&format!("{normal} --alula-status-limit=0")),
            Ok(Some(0))
        );
        assert_eq!(parse_args(&normal), Ok(None));
        assert_eq!(parse_args(&format!("commit -m {marker}")), Ok(None));
        assert_eq!(
            parse_args(&format!("--literal-pathspecs add -- {marker}")),
            Ok(None)
        );
        for query in [
            format!("diff {marker}"),
            format!("status --porcelain -z {marker}"),
            format!("{branch} {marker}"),
            format!("{normal} {marker} {marker}"),
            format!("{normal} {marker} --ignore-submodules"),
            format!("{normal} {marker} -- file"),
            format!("{branch} --find-renames=101% --untracked-files=all {marker}"),
            format!("{normal} --alula-status-limit=-1"),
            format!("{normal} --alula-status-limit=2147483648"),
        ] {
            assert_eq!(parse_args(&query), Err(Failure::Invalid), "{query}");
        }
    }

    #[test]
    fn counts_complete_rename_and_copy_entries_across_utf8_and_pipe_boundaries() {
        let header = "## main...origin/main [ahead 1]\0";
        let first = format!("RM {}\0旧 👩‍💻\0", "x".repeat(8190 - header.len() - 3));
        let second = " C 目标\0?? 源文件/\0";
        let all = format!("{header}{first}?? nested/\0{second}");
        let expected = format!("{header}{first}{second}");
        let overflow = AtomicBool::new(false);
        for (limit, raw, cut) in [(1, format!("{all} M third\0"), true), (2, all, false)] {
            let cutoff = AtomicBool::new(false);
            let out = read_status(raw.as_bytes(), limit, &overflow, &cutoff).unwrap();
            assert_eq!(out, expected.as_bytes());
            assert_eq!(cutoff.load(Ordering::Acquire), cut);
            assert!(!overflow.load(Ordering::Acquire));
        }
    }

    #[test]
    fn incomplete_rows_and_oversized_fields_fail_closed() {
        let overflow = AtomicBool::new(false);
        let cutoff = AtomicBool::new(false);
        for bad in [
            "?? no-header\0",
            "## main\0R  next\0",
            "## main\0 M partial",
            "## main\0\0",
        ] {
            assert!(read_status(bad.as_bytes(), 1, &overflow, &cutoff).is_err());
        }
        let long = format!("## main\0 M {}\0", "x".repeat(MAX_BYTES));
        read_status(long.as_bytes(), 1, &overflow, &cutoff).unwrap();
        assert!(overflow.load(Ordering::Acquire));
        assert!(!cutoff.load(Ordering::Acquire));
    }
}
