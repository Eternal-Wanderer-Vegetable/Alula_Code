//! Deterministic SSH dialogue for the Flutter bridge tests. No network,
//! configuration or keys. Only the actual packaged Askpass helper is run.
use std::env;
use std::process::{exit, Command};

const CONFIRM: &str =
    "The authenticity of host '[127.0.0.1]:23333 ([127.0.0.1]:23333)' can't be established.\n\
    ED25519 key fingerprint is: SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\n\
    This key is not known by any other names.\n\
    Are you sure you want to continue connecting (yes/no/[fingerprint])? ";
const KEY: &str = "Enter passphrase for key '/fixture/hidden-key': ";

fn ask(prompt: &str) -> Option<Vec<u8>> {
    let mut cmd = Command::new(env::var_os("SSH_ASKPASS")?);
    cmd.env_remove("SSH_ASKPASS_PROMPT").arg(prompt);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }
    let result = cmd.output().ok()?;
    result.status.success().then_some(result.stdout)
}

fn fail(reason: &str) -> ! {
    eprintln!("{reason}");
    eprintln!("fatal: Could not read from remote repository.");
    eprintln!("fixture-private /fixture/hidden-key");
    exit(128)
}

fn main() {
    let args = env::args().skip(1).collect::<Vec<_>>();
    if let [cmd, action, sep, url] = &args[..] {
        assert_eq!(
            [cmd.as_str(), action, sep],
            ["ls-remote", "--get-url", "--"]
        );
        assert_ne!(env::var("GIT_ALLOW_PROTOCOL").unwrap(), "ssh");
        println!("{url}");
        return;
    }
    assert_eq!(args[..3], ["ls-remote", "--heads", "--"]);
    assert_eq!(args[3], "ssh://git@127.0.0.1:23333/repo.git");
    assert_eq!(env::var("GIT_ALLOW_PROTOCOL").unwrap(), "ssh");
    assert_eq!(env::var("GIT_TERMINAL_PROMPT").unwrap(), "0");
    let name = args[4].strip_prefix("refs/heads/").unwrap();
    match name {
        "agent" => {}
        "missing" => return,
        "mismatch" => fail("@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @"),
        "offline" => fail("ssh: connect to host 127.0.0.1 port 23333: Connection refused"),
        "denied" => fail("git@127.0.0.1: Permission denied (publickey)."),
        "first" | "known" | "repeat" => {
            if name == "first" && ask(CONFIRM).as_deref() != Some(b"yes\n") {
                fail("Host key verification failed.");
            }
            let expected = b"fixture-private\n";
            if ask(KEY).as_deref() != Some(expected) || (name == "repeat" && ask(KEY).is_none()) {
                fail("git@127.0.0.1: Permission denied (publickey).");
            }
        }
        _ => exit(1),
    }
    println!("{}\t{}", "b".repeat(40), args[4]);
}
