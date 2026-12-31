//! Unix fd and child ownership. The backend calls into this module from a
//! worker thread; the UI thread must never block on the calls here.
use super::Launch;
use crate::{Exit, GridSize};
use std::ffi::{c_int, CString};
use std::fs::File;
use std::io::{self, Read};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::io::{AsRawFd, FromRawFd, RawFd};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

pub(super) struct Command {
    executable: CString,
    argv: Vec<*const libc::c_char>,
    envp: Vec<*const libc::c_char>,
    cwd: CString,
    _argv: Vec<CString>,
    _env: Vec<CString>,
}

impl Command {
    pub fn new(launch: &Launch<'_>) -> io::Result<Self> {
        if !launch.executable.is_absolute() || !launch.cwd.is_absolute() {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        let executable = cstring(launch.executable.as_os_str().as_bytes())?;
        let cwd = cstring(launch.cwd.as_os_str().as_bytes())?;
        let mut argv_storage = Vec::with_capacity(launch.args.len() + 1);
        argv_storage.push(executable.clone());
        for arg in launch.args {
            argv_storage.push(cstring(arg.as_bytes())?);
        }
        let mut argv: Vec<*const libc::c_char> =
            argv_storage.iter().map(|value| value.as_ptr()).collect();
        argv.push(ptr::null());

        let mut env_storage = Vec::with_capacity(launch.env.len());
        for (key, value) in launch.env {
            let key = key.as_bytes();
            let value = value.as_bytes();
            if key.is_empty() || key.contains(&b'=') || key.contains(&0) || value.contains(&0) {
                return Err(io::ErrorKind::InvalidInput.into());
            }
            let mut entry = Vec::with_capacity(key.len() + 1 + value.len());
            entry.extend_from_slice(key);
            entry.push(b'=');
            entry.extend_from_slice(value);
            env_storage.push(CString::new(entry).map_err(|_| io::ErrorKind::InvalidInput)?);
        }
        let mut envp: Vec<*const libc::c_char> =
            env_storage.iter().map(|value| value.as_ptr()).collect();
        envp.push(ptr::null());

        Ok(Self {
            executable,
            argv,
            envp,
            cwd,
            _argv: argv_storage,
            _env: env_storage,
        })
    }
}

fn cstring(bytes: &[u8]) -> io::Result<CString> {
    CString::new(bytes).map_err(|_| io::ErrorKind::InvalidInput.into())
}

pub(super) fn open(size: GridSize) -> io::Result<(File, File)> {
    let mut ws = winsize(size);
    let mut master = -1;
    let mut slave = -1;
    let mut name = [0 as libc::c_char; 128];
    let term: *mut libc::termios = ptr::null_mut();
    let ws_ptr: *mut libc::winsize = &mut ws;
    // SAFETY: all out pointers are valid, and openpty initializes both fds on
    // success. termp is null to keep the platform default line discipline.
    if unsafe { libc::openpty(&mut master, &mut slave, name.as_mut_ptr(), term, ws_ptr) } != 0 {
        return Err(io::Error::last_os_error());
    }
    // Immediately take ownership so every later error path closes both fds.
    let master = unsafe { File::from_raw_fd(master) };
    let slave = unsafe { File::from_raw_fd(slave) };
    set_cloexec(master.as_raw_fd())?;
    set_cloexec(slave.as_raw_fd())?;
    resize(master.as_raw_fd(), size)?;
    Ok((master, slave))
}

fn winsize(size: GridSize) -> libc::winsize {
    libc::winsize {
        ws_row: size.rows.get(),
        ws_col: size.cols.get(),
        ws_xpixel: 0,
        ws_ypixel: 0,
    }
}

fn set_cloexec(fd: RawFd) -> io::Result<()> {
    // SAFETY: fd is owned by a live File for the duration of these calls.
    let flags = unsafe { libc::fcntl(fd, libc::F_GETFD) };
    if flags < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: F_SETFD only updates the descriptor flags of this fd.
    if unsafe { libc::fcntl(fd, libc::F_SETFD, flags | libc::FD_CLOEXEC) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

pub(super) fn resize(fd: RawFd, size: GridSize) -> io::Result<()> {
    let ws = winsize(size);
    loop {
        // SAFETY: fd is the master side of an owned PTY and ws is a valid
        // winsize for the duration of the call.
        #[cfg(target_os = "macos")]
        let request = libc::TIOCSWINSZ as libc::c_ulong;
        #[cfg(not(target_os = "macos"))]
        let request = libc::TIOCSWINSZ;
        let result = unsafe { libc::ioctl(fd, request, &ws) };
        if result == 0 {
            return Ok(());
        }
        let error = io::Error::last_os_error();
        if error.kind() == io::ErrorKind::Interrupted {
            continue;
        }
        return Err(error);
    }
}

pub(super) fn wake_pipe() -> io::Result<(File, File)> {
    let mut fds = [-1; 2];
    // SAFETY: pipe writes two valid fds into the array on success.
    if unsafe { libc::pipe(fds.as_mut_ptr()) } != 0 {
        return Err(io::Error::last_os_error());
    }
    let read = unsafe { File::from_raw_fd(fds[0]) };
    let write = unsafe { File::from_raw_fd(fds[1]) };
    set_cloexec(read.as_raw_fd())?;
    set_cloexec(write.as_raw_fd())?;
    Ok((read, write))
}

/// Block until the master has data/hangup or the wake pipe becomes readable.
/// Returns false when the wake pipe wins and the reader should stop.
pub(super) fn wait_readable(master: RawFd, wake: RawFd) -> io::Result<bool> {
    loop {
        let mut fds = [
            libc::pollfd {
                fd: master,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: wake,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        // SAFETY: fds points to two initialized pollfd values and -1 waits
        // without a timeout until a descriptor or a signal wakes the call.
        let result = unsafe { libc::poll(fds.as_mut_ptr(), fds.len() as libc::nfds_t, -1) };
        if result < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error);
        }
        if fds[1].revents != 0 {
            return Ok(false);
        }
        if fds[0].revents != 0 {
            return Ok(true);
        }
    }
}

pub(super) fn spawn(command: &Command, master_fd: RawFd, slave: File) -> io::Result<Child> {
    let mut error_pipe = [-1; 2];
    // SAFETY: pipe writes two valid fds into the array on success.
    if unsafe { libc::pipe(error_pipe.as_mut_ptr()) } != 0 {
        return Err(io::Error::last_os_error());
    }
    let error_read = unsafe { File::from_raw_fd(error_pipe[0]) };
    let error_write = unsafe { File::from_raw_fd(error_pipe[1]) };
    set_cloexec(error_read.as_raw_fd())?;
    set_cloexec(error_write.as_raw_fd())?;
    let slave_fd = slave.as_raw_fd();
    // SAFETY: fork in a multi-threaded process keeps the child to the
    // async-signal-safe setup in child_exec until execve succeeds or _exit.
    let pid = unsafe { libc::fork() };
    if pid < 0 {
        return Err(io::Error::last_os_error());
    }
    if pid == 0 {
        // SAFETY: the child only uses the prebuilt command pointers and raw
        // fds, and diverges without running Rust destructors.
        unsafe { child_exec(command, master_fd, slave_fd, error_write.as_raw_fd()) }
    }
    drop(slave);
    drop(error_write);

    let mut bytes = [0u8; 4];
    let mut filled = 0;
    let mut error_file = error_read;
    loop {
        match error_file.read(&mut bytes[filled..]) {
            Ok(0) => break,
            Ok(count) => {
                filled += count;
                if filled == bytes.len() {
                    break;
                }
            }
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(error) => {
                drop(error_file);
                let _ = signal_group(pid, libc::SIGKILL);
                let _ = wait_pid(pid);
                return Err(error);
            }
        }
    }
    drop(error_file);
    if filled == bytes.len() {
        let errno = c_int::from_ne_bytes(bytes);
        let _ = wait_pid(pid);
        return Err(io::Error::from_raw_os_error(errno));
    }
    if filled != 0 {
        let _ = signal_group(pid, libc::SIGKILL);
        let _ = wait_pid(pid);
        return Err(io::Error::other("short PTY exec error report"));
    }
    Ok(Child::new(pid))
}

unsafe fn report_and_exit(error_fd: RawFd, errno: c_int) -> ! {
    let bytes = errno.to_ne_bytes();
    let mut offset = 0;
    while offset < bytes.len() {
        // SAFETY: error_fd is the CLOEXEC pipe write end, and the slice stays
        // valid for the duration of the call.
        let count = unsafe {
            libc::write(
                error_fd,
                bytes[offset..].as_ptr().cast(),
                bytes.len() - offset,
            )
        };
        if count > 0 {
            offset += count as usize;
            continue;
        }
        if count < 0 && last_errno() == libc::EINTR {
            continue;
        }
        break;
    }
    // SAFETY: terminates the post-fork child without running destructors.
    unsafe { libc::_exit(127) }
}

fn last_errno() -> c_int {
    io::Error::last_os_error()
        .raw_os_error()
        .unwrap_or(libc::EIO)
}

unsafe fn child_exec(command: &Command, master_fd: RawFd, slave_fd: RawFd, error_fd: RawFd) -> ! {
    // SAFETY: between fork and exec only async-signal-safe libc calls are
    // used; all memory references were built by the parent before fork.
    unsafe {
        if libc::setsid() < 0 {
            report_and_exit(error_fd, last_errno());
        }
        #[cfg(target_os = "macos")]
        let sets_ctty = libc::TIOCSCTTY as libc::c_ulong;
        #[cfg(not(target_os = "macos"))]
        let sets_ctty = libc::TIOCSCTTY;
        if libc::ioctl(slave_fd, sets_ctty, 0) < 0 {
            report_and_exit(error_fd, last_errno());
        }
        for target in [libc::STDIN_FILENO, libc::STDOUT_FILENO, libc::STDERR_FILENO] {
            if libc::dup2(slave_fd, target) < 0 {
                report_and_exit(error_fd, last_errno());
            }
        }
        if master_fd > libc::STDERR_FILENO && master_fd != slave_fd {
            libc::close(master_fd);
        }
        if slave_fd > libc::STDERR_FILENO {
            libc::close(slave_fd);
        }
        for signal in [
            libc::SIGPIPE,
            libc::SIGINT,
            libc::SIGQUIT,
            libc::SIGTERM,
            libc::SIGHUP,
            libc::SIGCHLD,
            libc::SIGTSTP,
            libc::SIGTTIN,
            libc::SIGTTOU,
        ] {
            libc::signal(signal, libc::SIG_DFL);
        }
        let mut set = std::mem::zeroed::<libc::sigset_t>();
        libc::sigemptyset(&mut set);
        libc::sigprocmask(libc::SIG_SETMASK, &set, ptr::null_mut());
        if libc::chdir(command.cwd.as_ptr()) < 0 {
            report_and_exit(error_fd, last_errno());
        }
        libc::execve(
            command.executable.as_ptr(),
            command.argv.as_ptr(),
            command.envp.as_ptr(),
        );
        report_and_exit(error_fd, last_errno());
    }
}

pub(super) struct Child {
    pid: libc::pid_t,
    reaped: Arc<AtomicBool>,
}

impl Child {
    fn new(pid: libc::pid_t) -> Self {
        Self {
            pid,
            reaped: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn pid(&self) -> u32 {
        self.pid as u32
    }

    pub fn raw_pid(&self) -> libc::pid_t {
        self.pid
    }

    pub fn reaped_flag(&self) -> Arc<AtomicBool> {
        Arc::clone(&self.reaped)
    }

    pub fn is_reaped(&self) -> bool {
        self.reaped.load(Ordering::Acquire)
    }

    pub fn signal_session(&self, master_fd: Option<RawFd>, signal: c_int) -> io::Result<()> {
        if self.is_reaped() {
            return Ok(());
        }
        let mut first_error = None;
        if let Some(fd) = master_fd {
            // SAFETY: fd is the live master side of this PTY.
            let foreground = unsafe { libc::tcgetpgrp(fd) };
            if foreground > 0 && foreground != self.pid {
                if let Err(error) = signal_group(foreground, signal) {
                    first_error.get_or_insert(error);
                }
            }
        }
        if let Err(error) = signal_group(self.pid, signal) {
            first_error.get_or_insert(error);
        }
        match first_error {
            Some(error) => Err(error),
            None => Ok(()),
        }
    }

    pub fn reap_now(&self) {
        if self.is_reaped() {
            return;
        }
        let _ = wait_pid(self.pid);
        self.reaped.store(true, Ordering::Release);
    }
}

impl Drop for Child {
    fn drop(&mut self) {
        if self.is_reaped() {
            return;
        }
        let _ = signal_group(self.pid, libc::SIGKILL);
        let _ = wait_pid(self.pid);
        self.reaped.store(true, Ordering::Release);
    }
}

pub(super) fn signal_group(pgid: libc::pid_t, signal: c_int) -> io::Result<()> {
    if pgid <= 0 {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    // SAFETY: a negative pid targets the process group id only. The group was
    // created by setsid in our child; ESRCH means it is already gone.
    let result = unsafe { libc::kill(-pgid, signal) };
    if result == 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    if error.raw_os_error() == Some(libc::ESRCH) {
        Ok(())
    } else {
        Err(error)
    }
}

pub(super) fn wait_pid(pid: libc::pid_t) -> io::Result<Exit> {
    let mut status = 0;
    loop {
        // SAFETY: waitpid writes the child status into our stack variable and
        // is retried only when interrupted.
        let result = unsafe { libc::waitpid(pid, &mut status, 0) };
        if result == pid {
            if libc::WIFEXITED(status) {
                return Ok(Exit::Code(libc::WEXITSTATUS(status) as u32));
            }
            if libc::WIFSIGNALED(status) {
                return Ok(Exit::Signal(libc::WTERMSIG(status)));
            }
            return Err(io::Error::other("unexpected PTY child status"));
        }
        if result < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error);
        }
        return Err(io::Error::other("waitpid returned an unexpected pid"));
    }
}
