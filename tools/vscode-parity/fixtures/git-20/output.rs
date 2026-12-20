// Local synthetic Git output fixture. The fake remote is read from the
// repository config and never contacted.
use std::{
    env, fs,
    process::{self, Command},
    thread,
    time::Duration,
};

fn main() {
    let args: Vec<_> = env::args().skip(1).collect();
    let git = env::var_os("FIXTURE_GIT").unwrap_or_else(|| "git".into());
    let mode = fs::read_to_string(".git/output-mode").unwrap_or_default();
    let op = args
        .iter()
        .find(|a| !a.starts_with("--"))
        .map(String::as_str);
    match (op, mode.trim()) {
        (Some("add" | "commit"), "error") => {
            let remote = Command::new(git)
                .args(["config", "--get", "remote.origin.url"])
                .output()
                .unwrap();
            assert!(remote.status.success());
            eprintln!("fatal: Authentication failed for '{}'\r\nAuthorization: Bearer STDERR_CANARY {args:?}", String::from_utf8_lossy(&remote.stdout).trim());
            println!("hook: STDOUT_CANARY");
            process::exit(128);
        }
        (Some("status"), "slow") => {
            fs::write(".git/output-started", b"started").unwrap();
            thread::sleep(Duration::from_secs(30));
        }
        _ => {}
    }
    process::exit(
        Command::new(git)
            .args(args)
            .status()
            .unwrap()
            .code()
            .unwrap_or(1),
    );
}
