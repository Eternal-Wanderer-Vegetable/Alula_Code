// Compile into an isolated test folder. Only status and the simulated commit
// are intercepted. A real repository supplies rev-parse and normal results.
use std::{
    env, fs,
    io::{self, Write},
    process::{self, Command},
    thread::sleep,
    time::Duration,
};

fn main() {
    let args: Vec<_> = env::args().skip(1).collect();
    if args.first().is_some_and(|a| a == "descendant") {
        sleep(Duration::from_secs(45));
        return;
    }
    let mode = fs::read_to_string(".git/runner-mode").unwrap_or_default();
    let op = args
        .iter()
        .skip(
            if args.get(1).is_some_and(|a| a == "user.useConfigOnly=true") {
                2
            } else {
                0
            },
        )
        .find(|a| !a.starts_with("--"))
        .map(String::as_str);
    // Match status --branch -z on the fixture's main branch. Omitting the
    // header would turn a late (but valid) result into a parser failure.
    let status_row = |path: &str| {
        if args.iter().any(|arg| arg == "--branch") {
            print!("## main\0");
        }
        print!("?? {path}\0");
    };
    match (op, mode.trim()) {
        (Some("status"), "slow" | "crash" | "late") => {
            assert_eq!(env::var("GIT_OPTIONAL_LOCKS").unwrap(), "0");
            let mut child = Command::new(env::current_exe().unwrap())
                .arg("descendant")
                .spawn()
                .unwrap();
            // Recording inside the worktree can itself trigger a refresh.
            if let Some(dir) = env::var_os("FIXTURE_PID_DIR") {
                fs::write(
                    std::path::Path::new(&dir).join(format!("request-{}", process::id())),
                    child.id().to_string(),
                )
                .unwrap();
            }
            if mode.trim() == "crash" {
                process::exit(47);
            }
            if mode.trim() == "late" {
                sleep(Duration::from_millis(500));
                status_row("stale.txt");
                return;
            }
            child.wait().unwrap();
        }
        (Some("status"), "verbose") if std::path::Path::new(".git/finished").exists() => {
            fs::write(".git/reread", b"after-write").unwrap();
            status_row("verified.txt");
        }
        (Some("status"), "stdout") => io::stdout()
            .write_all(&vec![b'x'; 5 * 1024 * 1024])
            .unwrap(),
        (Some("status"), "stderr") => io::stderr().write_all(&vec![b'x'; 300 * 1024]).unwrap(),
        (Some("commit"), "write" | "verbose" | "timeout") => {
            fs::write(".git/started", b"started").unwrap();
            if mode.trim() == "verbose" {
                io::stdout()
                    .write_all(&vec![b'x'; 5 * 1024 * 1024])
                    .unwrap();
            }
            sleep(Duration::from_millis(if mode.trim() == "timeout" {
                5000
            } else {
                400
            }));
            fs::write(".git/finished", b"finished").unwrap();
        }
        _ => process::exit(
            Command::new(env::var_os("FIXTURE_GIT").unwrap_or_else(|| "git".into()))
                .args(args)
                .status()
                .unwrap()
                .code()
                .unwrap_or(1),
        ),
    }
}
