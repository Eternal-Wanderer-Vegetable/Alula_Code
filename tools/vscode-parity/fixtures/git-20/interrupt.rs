// Compile in the temporary profile and set git.path there only. Real Git
// performs the push. Drop its acknowledgement at the process boundary.
use std::{
    env, fs,
    io::Write,
    process::{self, Command},
    thread,
    time::Duration,
};

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let mode = fs::read_to_string(".git/interrupt-mode").unwrap_or_default();
    let mut git = Command::new("git");
    git.args(&args);
    // ls-remote --get-url only expands local URL configuration.
    if !mode.trim().is_empty() && !args.iter().any(|a| a == "--get-url") {
        if let Some(op) = args.iter().find(|a| *a == "push" || *a == "ls-remote") {
            let mut log = fs::OpenOptions::new()
                .append(true)
                .create(true)
                .open(".git/interrupt-log")
                .unwrap();
            writeln!(log, "{}", op.to_string_lossy()).unwrap();
            match (op.to_str(), mode.trim()) {
                (Some("push"), "before" | "after") => {
                    if mode.trim() == "after" {
                        assert!(git.output().unwrap().status.success());
                    }
                    thread::sleep(Duration::from_millis(450));
                    eprintln!("fatal: the remote end hung up unexpectedly");
                    process::exit(128);
                }
                (Some("ls-remote"), "after") => process::exit(128),
                _ => {}
            }
        }
    }
    process::exit(git.status().unwrap().code().unwrap_or(1));
}
