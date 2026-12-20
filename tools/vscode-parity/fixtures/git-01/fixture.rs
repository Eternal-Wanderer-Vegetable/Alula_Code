// Rust fixture for Windows and Unix. Build with rustc and copy to each name.
use std::io::Write;
use std::process::Command;
use std::time::Duration;

fn main() {
    let args = std::env::args_os().skip(1).collect::<Vec<_>>();
    let exe = std::env::current_exe().unwrap();
    let name = exe.file_stem().unwrap().to_str().unwrap();
    if let Some(path) = std::env::var_os("PROBE_LOG") {
        let mut log = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .unwrap();
        writeln!(
            log,
            "{} {:?} pid={}",
            name,
            args.first(),
            std::process::id()
        )
        .unwrap();
    }
    if args == ["--version"] {
        match name {
            "old" => return println!("git version 1.9.5"),
            "windows" => return println!("git version 2.26.2.windows.1"),
            "malformed" => return println!("something else"),
            "failed" => std::process::exit(7),
            "oversize" => return println!("git version 2.42.{}", "1".repeat(8192)),
            "slow" => std::thread::sleep(Duration::from_secs(30)),
            _ => {}
        }
    }
    let git = std::env::var_os("FIXTURE_GIT").expect("supply the absolute path to real Git");
    let status = Command::new(git).args(args).status().unwrap();
    std::process::exit(status.code().unwrap_or(1));
}
