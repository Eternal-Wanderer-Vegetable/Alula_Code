// Compile into a disposable profile next to the isolated global config.
// Only repositories with the test marker simulate an ownership mismatch.
use std::{
    env, fs,
    io::Write,
    path::Path,
    process::{self, Command},
};

fn main() {
    let exe = env::current_exe().unwrap();
    let home = exe.parent().unwrap();
    let args: Vec<_> = env::args().skip(1).collect();
    let mut cmd = Command::new("git");
    for (name, _) in env::vars_os() {
        if name.to_string_lossy().starts_with("GIT_CONFIG") {
            cmd.env_remove(name);
        }
    }
    cmd.env("HOME", home)
        .env("USERPROFILE", home)
        .env("GIT_CONFIG_GLOBAL", home.join("isolated.gitconfig"))
        .env("GIT_CONFIG_NOSYSTEM", "1");
    if Path::new(".git/test-owner").exists() {
        cmd.env("GIT_TEST_ASSUME_DIFFERENT_OWNER", "1");
    }
    let mut log = fs::OpenOptions::new()
        .append(true)
        .create(true)
        .open(home.join("calls.log"))
        .unwrap();
    writeln!(
        log,
        "{:?} {args:?}",
        env::current_dir().unwrap().file_name()
    )
    .unwrap();
    process::exit(cmd.args(args).status().unwrap().code().unwrap_or(1));
}
