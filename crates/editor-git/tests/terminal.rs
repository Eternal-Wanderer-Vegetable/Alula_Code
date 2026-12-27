use serde_json::Value;
use std::{
    env, fs,
    io::{self, Read, Write},
    net::{TcpListener, TcpStream},
    path::PathBuf,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

const ORIGINAL: &str = "\u{feff}初始 👨‍💻\r\n# 留言\r\n";
const TOKEN: &str = concat!(
    "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff",
    "ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100"
);
const ASK: &str = "Password for 'https://hidden@git.example.test:9443/path': ";
const EDIT: &str = "--terminal-editor";

struct Fixture {
    base: tempfile::TempDir,
    root: PathBuf,
    listener: TcpListener,
}

impl Fixture {
    fn new() -> Self {
        let base = tempfile::tempdir().unwrap();
        let root = base.path().join("终端 测试 🪶");
        fs::create_dir_all(root.join(".git")).unwrap();
        fs::create_dir(root.join("nested")).unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        Self {
            base,
            root,
            listener,
        }
    }

    fn command(&self, program: &str) -> Command {
        let mut cmd = Command::new(program);
        cmd.env_clear();
        for key in ["PATH", "SYSTEMROOT", "WINDIR", "COMSPEC", "PATHEXT"] {
            if let Some(v) = env::var_os(key) {
                cmd.env(key, v);
            }
        }
        cmd.current_dir(&self.root)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .env("ALULA_GIT_TERMINAL_ROOT", &self.root)
            .env(
                "ALULA_GIT_TERMINAL_PORT",
                self.listener.local_addr().unwrap().port().to_string(),
            )
            .env("ALULA_GIT_TERMINAL_TOKEN", TOKEN);
        cmd
    }

    fn helper(&self) -> Command {
        self.command(env!("CARGO_BIN_EXE_alula-askpass"))
    }

    fn connect(&self, child: &mut Child) -> TcpStream {
        let until = Instant::now() + Duration::from_secs(6);
        loop {
            match self.listener.accept() {
                Ok((mut s, _)) => {
                    s.set_nonblocking(false).unwrap();
                    s.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
                    let mut part = [0u8; 64];
                    s.read_exact(&mut part).unwrap();
                    assert!(part == TOKEN.as_bytes()[..64]);
                    return s;
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => (),
                Err(_) => panic!("listener failed"),
            }
            assert!(
                child.try_wait().unwrap().is_none(),
                "process exited before handshake"
            );
            assert!(Instant::now() < until);
            thread::sleep(Duration::from_millis(10));
        }
    }

    fn request(&self, child: &mut Child) -> (TcpStream, Value) {
        let mut s = self.connect(child);
        s.write_all(&TOKEN.as_bytes()[64..]).unwrap();
        let mut len = [0u8; 4];
        s.read_exact(&mut len).unwrap();
        let size = u32::from_be_bytes(len) as usize;
        assert!(size <= 8 * 1024 * 1024);
        let mut data = vec![0; size];
        s.read_exact(&mut data).unwrap();
        let request: Value = serde_json::from_slice(&data).unwrap();
        assert_eq!(request["root"], self.root.to_str().unwrap());
        (s, request)
    }
}

fn send(mut s: TcpStream, data: &[u8]) {
    s.write_all(&(data.len() as u32).to_be_bytes()).unwrap();
    s.write_all(data).unwrap();
}

fn ended(child: Child, ok: bool) {
    let out = child.wait_with_output().unwrap();
    assert_eq!(out.status.code(), Some(if ok { 0 } else { 1 }));
    assert!(out.stdout.is_empty() && out.stderr.is_empty());
}

#[test]
fn real_git_credential_fill_only_sends_the_sanitized_host() {
    let f = Fixture::new();
    let mut child = f
        .command("git")
        .args(["-c", "credential.helper=", "credential", "fill"])
        .env("GIT_ASKPASS", env!("CARGO_BIN_EXE_alula-askpass"))
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("LC_ALL", "C")
        .env("HOME", f.base.path())
        .env("USERPROFILE", f.base.path())
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_CONFIG_GLOBAL", f.base.path().join("empty"))
        .env("GIT_CEILING_DIRECTORIES", f.base.path())
        .stdin(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(b"protocol=https\nhost=git.example.test:9443\n\n")
        .unwrap();
    for (kind, value) in [("username", "test-user"), ("password", "synthetic-only")] {
        let (s, q) = f.request(&mut child);
        assert!(q["pid"].as_u64().unwrap() > 0);
        assert_eq!(q["kind"], kind);
        assert_eq!(q["host"], "git.example.test:9443");
        assert_eq!(q.as_object().unwrap().len(), 4);
        send(s, value.as_bytes());
    }
    let out = child.wait_with_output().unwrap();
    assert!(out.status.success());
    let bytes = String::from_utf8_lossy(&out.stdout);
    assert!(
        bytes.lines().any(|s| s == "username=test-user")
            && bytes.lines().any(|s| s == "password=synthetic-only")
    );
}

#[test]
fn refuses_unknown_peers_cross_root_ssh_and_overlapping_scm_sessions() {
    let f = Fixture::new();
    for cmd in [
        f.helper().arg(ASK).current_dir(f.base.path()),
        f.helper().arg(ASK).env("ALULA_GIT_ASKPASS_PORT", ""),
        f.helper().arg(ASK).env("ALULA_GIT_ASKPASS_TOKEN", ""),
        f.helper()
            .arg(ASK)
            .env("ALULA_GIT_TERMINAL_TOKEN", "x".repeat(128)),
        f.helper().arg(ASK).env("SSH_ASKPASS_PROMPT", "confirm"),
        f.helper().arg("git@host.test's password:"),
        f.helper().arg("Enter passphrase for key 'x':"),
        f.helper().arg("Password for 'ssh://host.test':"),
        f.helper().arg(ASK).env("ALULA_GIT_TERMINAL_ROOT", "."),
        f.helper().arg(ASK).arg("extra"),
    ] {
        ended(cmd.spawn().unwrap(), false);
    }
    assert!(f.listener.accept().is_err());
    let mut child = f.helper().arg(ASK).spawn().unwrap();
    let mut s = f.connect(&mut child);
    s.write_all(&[b'0'; 64]).unwrap();
    ended(child, false);
    assert_eq!(s.read(&mut [0u8; 1]).unwrap(), 0);
    let mut child = f.helper().arg(ASK).spawn().unwrap();
    let (mut s, _) = f.request(&mut child);
    s.write_all(&4097u32.to_be_bytes()).unwrap();
    drop(s);
    ended(child, false);
    for bad in [&b"line\n"[..], b"line\r", b"a\0", b"\xff"] {
        let mut child = f.helper().arg(ASK).spawn().unwrap();
        let (s, q) = f.request(&mut child);
        assert_eq!(q["pid"], child.id());
        send(s, bad);
        ended(child, false);
    }
    let mut child = f
        .helper()
        .arg(ASK)
        .current_dir(f.root.join("nested"))
        .spawn()
        .unwrap();
    let (s, _) = f.request(&mut child);
    send(s, b"");
    let out = child.wait_with_output().unwrap();
    assert!(out.status.success() && out.stdout == b"\n" && out.stderr.is_empty());
}

#[test]
fn editor_round_trips_bom_crlf_and_empty_discard_without_side_files() {
    let f = Fixture::new();
    for (name, answer) in [("COMMIT_EDITMSG", "\u{feff}提交 😀\r\n"), ("MERGE_MSG", "")] {
        let target = f.root.join(".git").join(name);
        fs::write(&target, ORIGINAL).unwrap();
        let mut child = f
            .helper()
            .arg(EDIT)
            .arg(format!(".git/{name}"))
            .spawn()
            .unwrap();
        let (s, q) = f.request(&mut child);
        assert_eq!(q["pid"], child.id());
        assert_eq!(q["kind"], "editor");
        assert_eq!(q["host"], "");
        assert_eq!(q["text"], ORIGINAL);
        send(s, answer.as_bytes());
        ended(child, true);
        assert_eq!(fs::read_to_string(&target).unwrap(), answer);
        fs::remove_file(target).unwrap();
        assert_eq!(fs::read_dir(f.root.join(".git")).unwrap().count(), 0);
    }
}

#[test]
fn editor_rechecks_the_file_and_never_writes_after_a_broken_reply() {
    let f = Fixture::new();
    let target = f.root.join(".git/COMMIT_EDITMSG");
    for mode in [
        "eof",
        "partial",
        "oversized",
        "invalid",
        "changed",
        "replaced",
        "linked",
    ] {
        fs::write(&target, ORIGINAL).unwrap();
        let mut child = f.helper().arg(EDIT).arg(&target).spawn().unwrap();
        let (mut s, _) = f.request(&mut child);
        let extra = f.base.path().join(mode);
        match mode {
            "eof" => drop(s),
            "partial" => {
                s.write_all(&20u32.to_be_bytes()).unwrap();
                s.write_all(b"abc").unwrap();
                drop(s);
            }
            "oversized" => {
                s.write_all(&u32::MAX.to_be_bytes()).unwrap();
                drop(s);
            }
            "invalid" => send(s, b"new\0value"),
            _ => {
                match mode {
                    "changed" => fs::write(&target, "external").unwrap(),
                    "replaced" => {
                        fs::rename(&target, &extra).unwrap();
                        fs::write(&target, ORIGINAL).unwrap();
                    }
                    "linked" => fs::hard_link(&target, &extra).unwrap(),
                    _ => unreachable!(),
                }
                send(s, b"new message");
            }
        }
        ended(child, false);
        assert_eq!(
            fs::read_to_string(&target).unwrap(),
            if mode == "changed" {
                "external"
            } else {
                ORIGINAL
            }
        );
        if extra.exists() {
            assert_eq!(fs::read_to_string(&extra).unwrap(), ORIGINAL);
        }
    }
}

#[test]
fn editor_rejects_other_files_gitfiles_and_links_before_connecting() {
    let f = Fixture::new();
    let target = f.root.join(".git/COMMIT_EDITMSG");
    fs::write(&target, ORIGINAL).unwrap();
    let other = f.root.join(".git/config");
    fs::write(&other, b"not a message").unwrap();
    ended(f.helper().arg(EDIT).arg(&other).spawn().unwrap(), false);
    let linked = f.root.join(".git/MERGE_MSG");
    fs::hard_link(&target, &linked).unwrap();
    ended(f.helper().arg(EDIT).arg(&target).spawn().unwrap(), false);
    fs::remove_file(&linked).unwrap();
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(&target, &linked).unwrap();
        ended(f.helper().arg(EDIT).arg(&linked).spawn().unwrap(), false);
    }
    fs::write(&target, vec![b'a'; 1024 * 1024 + 1]).unwrap();
    ended(f.helper().arg(EDIT).arg(&target).spawn().unwrap(), false);
    fs::rename(f.root.join(".git"), f.root.join("real")).unwrap();
    fs::write(f.root.join(".git"), "gitdir: real\n").unwrap();
    ended(f.helper().arg(EDIT).arg(&target).spawn().unwrap(), false);
    assert!(f.listener.accept().is_err());
}
