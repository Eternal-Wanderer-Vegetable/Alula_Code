// Compile into a temporary test profile. Fail only the selected write.
// Real Git handles every read, including reconciliation after the failure.
use std::{env, fs, process};

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let mode = fs::read_to_string(".git/write-mode").unwrap_or_default();
    if args
        .iter()
        .find(|a| *a != "--literal-pathspecs")
        .is_some_and(|op| op == "add")
    {
        match mode.trim() {
            "full" => eprintln!("fatal: unable to write private-canary: No space left on device"),
            "readonly" => eprintln!(
                "fatal: Unable to create 'private-canary/.git/index.lock': Read-only file system"
            ),
            _ => return forward(args),
        }
        process::exit(128);
    }
    forward(args);
}

fn forward(args: Vec<std::ffi::OsString>) {
    let status = process::Command::new("git").args(args).status().unwrap();
    process::exit(status.code().unwrap_or(1));
}
