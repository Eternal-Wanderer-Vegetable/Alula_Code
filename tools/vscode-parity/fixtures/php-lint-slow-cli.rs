//! A test-only stand-in for PHP's CLI. Its child keeps the inherited pipes open.
use std::env;
use std::process::{self, Command};
use std::thread;
use std::time::Duration;

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if args.first().is_some_and(|arg| arg == "--child") {
        thread::sleep(Duration::from_secs(60));
        return;
    }
    assert_eq!(
        args.iter()
            .take(6)
            .map(|arg| arg.to_string_lossy())
            .collect::<Vec<_>>(),
        [
            "-l",
            "-n",
            "-d",
            "display_errors=On",
            "-d",
            "log_errors=Off"
        ],
    );
    let mut descendant = Command::new(env::current_exe().unwrap())
        .arg("--child")
        .spawn()
        .unwrap();
    let code = descendant.wait().unwrap().code().unwrap_or(1);
    process::exit(code);
}
