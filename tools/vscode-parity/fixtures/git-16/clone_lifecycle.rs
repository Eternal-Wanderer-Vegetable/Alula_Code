//! Test only. Compile next to a temporary "mode" file. All repositories
//! are local. Pause a clone or module update with two descendants holding
//! inherited handles. Leave real Git responsible for successful checkouts.
use std::{
    env, fs,
    process::{self, Command},
    thread,
    time::Duration,
};

fn main() {
    let exe = env::current_exe().unwrap();
    let folder = exe.parent().unwrap();
    let args: Vec<_> = env::args_os().skip(1).collect();
    let mode = fs::read_to_string(folder.join("mode")).unwrap_or_default();
    let mode = mode.trim();
    let nested = args.iter().any(|a| a == "submodule");
    let stage = if nested { "modules" } else { "main" };
    if args.first().is_some_and(|a| a == "fixture-leaf") {
        fs::write(folder.join("leaf.pid"), process::id().to_string()).unwrap();
        thread::sleep(Duration::from_secs(60));
        return;
    }
    if args.first().is_some_and(|a| a == "fixture-child") {
        fs::write(folder.join("child.pid"), process::id().to_string()).unwrap();
        let _ = Command::new(&exe).arg("fixture-leaf").status();
        return;
    }
    if (nested || args.iter().any(|a| a == "clone"))
        && (mode == stage || mode == format!("disconnect-{stage}"))
    {
        fs::write(folder.join("parent.pid"), process::id().to_string()).unwrap();
        if !nested {
            fs::create_dir("checkout").unwrap();
            fs::write("checkout/partial", "incomplete").unwrap();
            eprint!("Receiving objects: 50% (1/2)\r");
        }
        let mut child = Command::new(&exe).arg("fixture-child").spawn().unwrap();
        if mode.starts_with("disconnect") {
            for _ in 0..500 {
                if folder.join("leaf.pid").is_file() {
                    break;
                }
                thread::sleep(Duration::from_millis(10));
            }
            eprintln!("fatal: connection closed SECRET_FIXTURE");
            process::exit(128);
        }
        let _ = child.wait();
        process::exit(128);
    }
    let status = Command::new("git").args(args).status().unwrap();
    process::exit(status.code().unwrap_or(1));
}
