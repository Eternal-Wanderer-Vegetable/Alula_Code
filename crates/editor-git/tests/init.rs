use editor_git::{execute_checked, Diagnostic, Execution, Failure, Invocation};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::{Duration, Instant},
};

fn init_fixture() -> (tempfile::TempDir, PathBuf, PathBuf) {
    let git = env::split_paths(&env::var_os("PATH").unwrap())
        .map(|dir| dir.join(if cfg!(windows) { "git.exe" } else { "git" }))
        .find(|p| p.is_absolute() && p.is_file())
        .unwrap();
    let temp = tempfile::tempdir().unwrap();
    let base = temp.path().canonicalize().unwrap();
    #[cfg(windows)]
    let base = {
        let name = base.to_str().unwrap();
        Path::new(name.strip_prefix(r"\\?\").unwrap_or(name))
    };
    let root = base.join("项目 空格 😀");
    fs::create_dir(&root).unwrap();
    (temp, root, git)
}

fn call(
    root: &Path,
    git: &Path,
    args: &[&str],
    stamp: Option<&str>,
    cancelled: &AtomicBool,
    timeout_ms: u64,
) -> Result<Execution, Failure> {
    execute_checked(
        Invocation {
            root: root.to_owned(),
            executable: git.to_owned(),
            args: args.iter().copied().map(String::from).collect(),
            timeout_ms,
        },
        stamp,
        cancelled,
    )
}

fn init(root: &Path, git: &Path, args: &[&str]) -> Execution {
    let result = call(root, git, args, None, &AtomicBool::new(false), 10000).unwrap();
    assert!(result.stdout.is_empty() && result.stderr.is_empty() && result.retry_stamp.is_none());
    result
}

fn git(exe: &Path, root: &Path, args: &[&str]) -> Vec<u8> {
    let out = Command::new(exe)
        .args(args)
        .current_dir(root)
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_CONFIG_GLOBAL", root.join("empty"))
        .output()
        .unwrap();
    assert!(out.status.success(), "{args:?}");
    out.stdout
}

#[test]
fn initialize() {
    for args in [&["init", "-b", "主题/新分支😀"][..], &["init"][..]] {
        let (_temp, root, exe) = init_fixture();
        let file = root.join("已有 😀.txt");
        let contents = "\u{feff}不改写\r\n";
        fs::write(&file, contents).unwrap();
        let out = init(&root, &exe, args);
        assert_eq!(out.exit_code, 0, "{:?}", out.diagnostic);
        let path = String::from_utf8(git(&exe, &root, &["rev-parse", "--show-toplevel"])).unwrap();
        assert_eq!(Path::new(path.trim_end()), root);
        let head = String::from_utf8(git(&exe, &root, &["symbolic-ref", "HEAD"])).unwrap();
        assert!(head.trim_end().starts_with("refs/heads/"));
        if let Some(name) = args.get(2) {
            assert_eq!(head.trim_end(), format!("refs/heads/{name}"));
        }
        assert!(git(&exe, &root, &["for-each-ref"]).is_empty());
        assert_eq!(
            git(&exe, &root, &["status", "--porcelain", "-z", "-uall"]),
            "?? 已有 😀.txt\0".as_bytes()
        );
        assert_eq!(fs::read(&file).unwrap(), contents.as_bytes());
        assert_eq!(fs::read_dir(&root).unwrap().count(), 2);
    }
}

#[test]
fn existing() {
    for mode in ["regular", "bare", "broken", "empty", "link"] {
        let (_temp, root, exe) = init_fixture();
        let dot = root.join(".git");
        match mode {
            "regular" => {
                git(&exe, &root, &["init", "-q", "-b", "existing"]);
            }
            "bare" => {
                git(&exe, &root, &["init", "--bare", "-q"]);
            }
            "broken" => fs::write(&dot, "gitdir: ../missing\n").unwrap(),
            "empty" => fs::create_dir(&dot).unwrap(),
            #[cfg(unix)]
            "link" => std::os::unix::fs::symlink("missing", &dot).unwrap(),
            _ => continue,
        }
        let child = root.join("nested");
        fs::create_dir(&child).unwrap();
        for (path, expected) in [
            (&root, Diagnostic::ExistingRepository),
            (&child, Diagnostic::ParentRepository),
        ] {
            let result = init(path, &exe, &["init", "-b", "other"]);
            assert_eq!(result.exit_code, 128);
            assert_eq!(result.diagnostic, Some(expected), "{mode}");
        }
        assert!(!child.join(".git").exists());
        match mode {
            "regular" => assert_eq!(
                git(&exe, &root, &["symbolic-ref", "HEAD"]),
                b"refs/heads/existing\n"
            ),
            "bare" => assert!(!dot.exists()),
            "broken" => assert_eq!(fs::read(dot).unwrap(), b"gitdir: ../missing\n"),
            "empty" => assert_eq!(fs::read_dir(dot).unwrap().count(), 0),
            _ => assert!(dot.is_symlink()),
        }
    }
}

#[test]
fn invalid() {
    let (_temp, root, exe) = init_fixture();
    let active = AtomicBool::new(false);
    for name in [
        "",
        "../other",
        "topic.lock",
        "HEAD",
        "@",
        ".git",
        "a/../b",
        "-c",
        "foo\nbar",
        "x y",
        "a..b",
        "a.",
        "a*b",
        "x\\y",
        &"x".repeat(1025),
    ] {
        assert_eq!(
            call(&root, &exe, &["init", "-b", name], None, &active, 1000).err(),
            Some(Failure::Invalid)
        );
    }
    for args in [
        &["init", "--bare"][..],
        &["init", "--", "other"],
        &["init", "-b", "ok", "../other"],
        &["-c", "a=b", "init"],
    ] {
        assert_eq!(
            call(&root, &exe, args, None, &active, 1000).err(),
            Some(Failure::Invalid)
        );
    }
    assert_eq!(
        call(&root, &exe, &["init"], Some("receipt"), &active, 1000).err(),
        Some(Failure::Invalid)
    );
    assert_eq!(
        call(&root.join("missing"), &exe, &["init"], None, &active, 1000).err(),
        Some(Failure::WriteChanged)
    );
    #[cfg(unix)]
    {
        let alias = root.with_file_name("alias");
        std::os::unix::fs::symlink(&root, &alias).unwrap();
        assert_eq!(
            call(&alias, &exe, &["init"], None, &active, 1000).err(),
            Some(Failure::WriteChanged)
        );
    }
    assert_eq!(
        call(&root, &exe, &["init"], None, &AtomicBool::new(true), 1000).err(),
        Some(Failure::Cancelled)
    );
    assert_eq!(fs::read_dir(&root).unwrap().count(), 0);
}

#[cfg(unix)]
#[test]
fn init_denied() {
    use std::os::unix::fs::PermissionsExt;
    let (_temp, root, exe) = init_fixture();
    let original = root.metadata().unwrap().permissions();
    fs::set_permissions(&root, fs::Permissions::from_mode(0o555)).unwrap();
    let result = init(&root, &exe, &["init"]);
    fs::set_permissions(&root, original).unwrap();
    assert_eq!(result.diagnostic, Some(Diagnostic::Permission));
    assert_eq!(fs::read_dir(&root).unwrap().count(), 0);
}

#[test]
fn init_race() {
    let (_temp, root, git) = init_fixture();
    let base = root.parent().unwrap();
    let source = base.join("fixture.rs");
    let exe = base.join(format!("init fixture{}", env::consts::EXE_SUFFIX));
    fs::write(base.join("exe"), git.to_str().unwrap()).unwrap();
    fs::write(
        &source,
        r#"
        use std::{env, fs, process::Command, thread, time::Duration};
        fn main(){
            let dir = env::current_exe().unwrap();
            let base = dir.parent().unwrap();
            let git = fs::read_to_string(base.join("exe")).unwrap();
            assert!(Command::new(git).args(env::args().skip(1)).status().unwrap().success());
            fs::write(base.join("ready"), "").unwrap();
            for _ in 0..1000 {
                if base.join("resume").is_file() {return;}
                thread::sleep(Duration::from_millis(10));
            }
        }
    "#,
    )
    .unwrap();
    assert!(Command::new("rustc")
        .arg(source)
        .arg("-o")
        .arg(&exe)
        .status()
        .unwrap()
        .success());
    let existing = root.join("existing");
    fs::write(&existing, b"preserve").unwrap();
    let cancel = AtomicBool::new(false);
    let ready = base.join("ready");
    for phase in ["cancel", "timeout", "existing"] {
        cancel.store(false, Ordering::Release);
        let timeout = if phase == "timeout" { 2500 } else { 15000 };
        thread::scope(|s| {
            let job = s.spawn(|| call(&root, &exe, &["init"], None, &cancel, timeout));
            let until = Instant::now() + Duration::from_secs(8);
            while !ready.exists() {
                assert!(!job.is_finished() && Instant::now() < until);
                thread::sleep(Duration::from_millis(10));
            }
            match phase {
                "cancel" => {
                    cancel.store(true, Ordering::Release);
                    assert_eq!(job.join().unwrap().err(), Some(Failure::Cancelled));
                }
                "timeout" => assert_eq!(job.join().unwrap().err(), Some(Failure::WriteUnknown)),
                _ => {
                    fs::create_dir(root.join(".git")).unwrap();
                    fs::write(base.join("resume"), "").unwrap();
                    assert_eq!(
                        job.join().unwrap().unwrap().diagnostic,
                        Some(Diagnostic::ExistingRepository)
                    );
                    assert_eq!(fs::read_dir(root.join(".git")).unwrap().count(), 0);
                }
            }
        });
        fs::remove_file(&ready).unwrap();
        assert_eq!(fs::read(&existing).unwrap(), b"preserve");
        assert_eq!(
            fs::read_dir(&root).unwrap().count(),
            if phase == "existing" { 2 } else { 1 }
        );
    }
}
