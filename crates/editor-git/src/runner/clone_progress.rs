//! A ticket exposes one monotonic sample, never stderr, paths, or URLs.
use super::{clone::CloneTarget, https::Remote, Execution, Invocation};
use crate::{scan::physical, Diagnostic};
use editor_process::ProcessSupervisor;
use std::{
    io::{self, Read},
    process::{Command, Stdio},
    sync::atomic::{AtomicBool, AtomicU8, Ordering},
    thread,
    time::{Duration, Instant},
};
use tempfile::TempDir;

const MODULES: u8 = 102;

#[derive(Default)]
pub struct CloneProgress(AtomicU8);

impl CloneProgress {
    pub fn snapshot(&self) -> (&'static str, Option<u8>) {
        match self.0.load(Ordering::Acquire) {
            0 => ("main", None),
            MODULES => ("submodules", None),
            value => ("main", Some(value - 1)),
        }
    }

    fn record(&self, line: &[u8]) {
        let line = line.strip_prefix(b"remote: ").unwrap_or(line);
        for (label, base, weight) in [
            ("Counting objects:", 0, 10),
            ("Compressing objects:", 10, 10),
            ("Receiving objects:", 20, 40),
            ("Resolving deltas:", 60, 40),
        ] {
            if let Some(rest) = line.strip_prefix(label.as_bytes()) {
                let raw = rest.trim_ascii_start();
                let Some(end) = raw.iter().position(|b| *b == b'%') else {
                    return;
                };
                if !(1..=3).contains(&end) || !raw[..end].iter().all(u8::is_ascii_digit) {
                    return;
                }
                let percent = raw[..end]
                    .iter()
                    .fold(0u16, |n, b| n * 10 + u16::from(b - b'0'));
                if percent <= 100 {
                    let value = base + percent * weight / 100;
                    self.0.fetch_max(1 + value as u8, Ordering::Release);
                }
                return;
            }
        }
    }

    // Git emits CR-delimited progress, sometimes split across many pipe reads.
    // Keep bounded diagnostics for the ordinary transport classifier only.
    pub(super) fn drain_clone(
        &self,
        mut stream: impl Read,
        overflow: &AtomicBool,
    ) -> io::Result<Vec<u8>> {
        let mut bytes = Vec::new();
        let mut chunk = [0; 8192];
        let mut start = 0;
        loop {
            let n = stream.read(&mut chunk)?;
            if n == 0 {
                self.record(&bytes[start..]);
                return Ok(bytes);
            }
            if bytes.len() + n > 256 * 1024 {
                overflow.store(true, Ordering::Release);
                io::copy(&mut stream, &mut io::sink())?;
                return Ok(bytes);
            }
            for &b in &chunk[..n] {
                if matches!(b, b'\r' | b'\n') {
                    self.record(&bytes[start..]);
                    start = bytes.len() + 1;
                }
                bytes.push(b);
            }
        }
    }
}

// Run only inside the private checkout just produced by this ticket. Never
// expose a general recursive submodule write on an existing worktree.
pub(super) fn clone_modules(
    plan: CloneTarget<'_>,
    req: &Invocation,
    dir: &TempDir,
    deadline: Instant,
    cancelled: &AtomicBool,
    progress: Option<&CloneProgress>,
    output: &mut Execution,
) {
    if !plan.recursive || output.exit_code != 0 {
        return;
    }
    if let Some(p) = progress {
        p.0.store(MODULES, Ordering::Release);
    }
    let checkout = dir.path().join("checkout");
    let git = checkout.join(".git");
    let update = || -> io::Result<bool> {
        if physical(&git).as_ref() != Some(&git)
            || !git.is_dir()
            || cancelled.load(Ordering::Acquire)
            || Instant::now() >= deadline
        {
            return Ok(false);
        }
        let mut cmd = Command::new(&req.executable);
        Remote::clean_environment(&mut cmd);
        // A network repository must never make Git read a local module.
        // Nested transports run non-interactively without inherited helpers.
        super::ssh::prepare(&mut cmd, true);
        let protocol = match Remote::for_fetch(plan.source) {
            None => "file",
            Some(remote) if remote.ssh => "ssh",
            Some(_) => "https",
        };
        cmd.current_dir(&checkout)
            .env_remove("GIT_CONFIG_COUNT")
            .env("GIT_ALLOW_PROTOCOL", protocol)
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .env("GIT_CONFIG_GLOBAL", dir.path().join("no-global-config"))
            .env("GIT_TEMPLATE_DIR", "")
            .env("GIT_CEILING_DIRECTORIES", dir.path())
            .arg("-c")
            .arg(format!(
                "core.hooksPath={}",
                dir.path().join("disabled-hooks").display()
            ))
            .args([
                "-c",
                "credential.interactive=false",
                "-c",
                "http.sslVerify=true",
                "-c",
                "http.followRedirects=false",
                "-c",
                "core.fsmonitor=false",
                "submodule",
                "update",
                "--init",
                "--recursive",
                "--checkout",
                "--jobs=1",
                "--progress",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(0x08000000);
        }
        let mut child = ProcessSupervisor::global().spawn_git_write(
            &mut cmd,
            "git clone submodules",
            req.root.to_string_lossy().into_owned(),
        )?;
        loop {
            if cancelled.load(Ordering::Acquire) || Instant::now() >= deadline {
                child.kill_tree_and_wait()?;
                return Ok(false);
            }
            if let Some(status) = child.try_wait()? {
                return Ok(status.success());
            }
            thread::sleep(Duration::from_millis(10));
        }
    };
    if !matches!(update(), Ok(true)) {
        output.exit_code = 128;
        output.diagnostic = Some(if cancelled.load(Ordering::Acquire) {
            Diagnostic::CloneModulesCancelled
        } else {
            Diagnostic::CloneModulesFailed
        });
    }
}

#[test]
fn clone_progress_does_not_relay_arbitrary_text() {
    let p = CloneProgress::default();
    assert_eq!(p.snapshot(), ("main", None));
    let overflow = AtomicBool::new(false);
    for (sample, value) in [
        ("remote: Counting objects: 50%\r", 5),
        ("Compressing objects: 79%\n", 17),
        ("Receiving objects:  50% (1/2)\r", 40),
        ("Resolving deltas: 25%", 70),
        (
            "secret 99%\rReceiving objects: 2%\rResolving deltas: 101%\n",
            70,
        ),
    ] {
        p.drain_clone(sample.as_bytes(), &overflow).unwrap();
        assert_eq!(p.snapshot(), ("main", Some(value)));
    }
    let split = [vec![b'\r'; 8187], b"Resolving deltas: 100%".to_vec()].concat();
    p.drain_clone(split.as_slice(), &overflow).unwrap();
    assert_eq!(p.snapshot(), ("main", Some(100)));
    p.drain_clone(vec![0; 270000].as_slice(), &overflow)
        .unwrap();
    assert!(overflow.load(Ordering::Acquire));
}
