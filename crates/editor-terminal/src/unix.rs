//! Unix PTY backend for a worker, never the UI thread. A dedicated reader
//! drains the master until its last byte and EOF, and a waiter reaps the root.
//! Exit is delivered once after both sides finish, including trailing output.
mod native;

use crate::{Effect, Event, Exit, GridSize, Session};
use native::{Child, Command};
use std::ffi::OsString;
use std::fs::File;
use std::io::{self, Read, Write};
use std::os::unix::io::AsRawFd;
use std::path::Path;
use std::sync::atomic::Ordering;
use std::sync::{mpsc, Arc};
use std::thread::{self, JoinHandle};
use std::time::Duration;

pub struct Launch<'a> {
    /// Absolute program path. The backend does not search PATH.
    pub executable: &'a Path,
    /// Arguments after argv[0]. The executable path is used as argv[0].
    pub args: &'a [OsString],
    /// Complete environment for the child. The backend neither inherits nor
    /// mutates the parent environment; an empty slice launches with no vars.
    pub env: &'a [(OsString, OsString)],
    pub cwd: &'a Path,
}

#[derive(Debug)]
pub enum Output {
    Bytes(Vec<u8>),
    Exited(Exit),
}

pub struct UnixPty {
    session: Session,
    child: Child,
    master: Option<Arc<File>>,
    wake: Option<File>,
    output: Option<mpsc::Receiver<io::Result<Vec<u8>>>>,
    reader: Option<JoinHandle<()>>,
    waiter: Option<JoinHandle<io::Result<Exit>>>,
}

const CHUNK: usize = 8192;
const SLOTS: usize = 16;

impl UnixPty {
    pub fn spawn(
        mut session: Session,
        launch: &Launch<'_>,
        mut cancelled: impl FnMut() -> bool,
    ) -> io::Result<Self> {
        let key = session.key();
        let mut checkpoint = || {
            if cancelled() {
                Err(io::ErrorKind::Interrupted)
            } else {
                Ok(())
            }
        };
        checkpoint()?;
        if !matches!(session.state, crate::State::Starting) {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        let command = Command::new(launch)?;
        let (master, slave) = native::open(session.initial_size())?;
        checkpoint()?;
        let (wake_read, wake_write) = native::wake_pipe()?;
        let child = native::spawn(&command, master.as_raw_fd(), slave)?;
        if let Err(error) = checkpoint() {
            let _ = child.signal_session(Some(master.as_raw_fd()), libc::SIGKILL);
            // No reader exists yet, so close the master to unblock a child
            // that filled the PTY output buffer before its pending signal.
            drop(master);
            child.reap_now();
            return Err(error.into());
        }
        session.dispatch(key, Event::Ready(child.pid()));

        let master = Arc::new(master);
        let (send, output) = mpsc::sync_channel(SLOTS);
        let completion = send.clone();
        let mut pty = Self {
            session,
            child,
            master: Some(Arc::clone(&master)),
            wake: Some(wake_write),
            output: Some(output),
            reader: None,
            waiter: None,
        };

        let reader_master = Arc::clone(&master);
        let pid = pty.child.pid();
        let reader = thread::Builder::new()
            .name(format!("pty-read-{pid}"))
            .spawn(move || {
                let master_fd = reader_master.as_raw_fd();
                let wake_fd = wake_read.as_raw_fd();
                let mut file = &*reader_master;
                let mut buf = [0; CHUNK];
                let mut discard = false;
                loop {
                    match native::wait_readable(master_fd, wake_fd) {
                        Ok(false) => break,
                        Ok(true) => {}
                        Err(error) => {
                            let _ = send.send(Err(error));
                            break;
                        }
                    }
                    match file.read(&mut buf) {
                        Ok(0) => break,
                        Ok(count) => {
                            if !discard && send.send(Ok(buf[..count].to_vec())).is_err() {
                                // The receiver was dropped. Keep draining until
                                // hangup so a child blocked writing to the PTY
                                // can finish its syscall and receive a pending
                                // termination signal.
                                discard = true;
                            }
                        }
                        Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
                        Err(error)
                            if error.kind() == io::ErrorKind::BrokenPipe
                                || error.raw_os_error() == Some(libc::EIO) =>
                        {
                            break
                        }
                        Err(error) => {
                            let _ = send.send(Err(error));
                            break;
                        }
                    }
                }
            })?;
        pty.reader = Some(reader);

        let waiter_pid = pty.child.raw_pid();
        let waiter_reaped = pty.child.reaped_flag();
        let waiter = thread::Builder::new()
            .name(format!("pty-wait-{pid}"))
            .spawn(move || {
                let status = native::wait_pid(waiter_pid);
                waiter_reaped.store(true, Ordering::Release);
                drop(completion);
                status
            })?;
        pty.waiter = Some(waiter);
        checkpoint()?;
        Ok(pty)
    }

    pub fn pid(&self) -> u32 {
        self.child.pid()
    }

    pub fn session(&self) -> &Session {
        &self.session
    }

    pub fn write(&mut self, bytes: &[u8]) -> io::Result<()> {
        if bytes.is_empty() {
            return Ok(());
        }
        let Effect::Write(data) = self
            .session
            .dispatch(self.session.key(), Event::Input(bytes))
        else {
            return Err(io::ErrorKind::BrokenPipe.into());
        };
        let master = self.master.as_deref().ok_or(io::ErrorKind::BrokenPipe)?;
        let mut file = master;
        file.write_all(data)
    }

    pub fn resize(&mut self, size: GridSize) -> io::Result<()> {
        if !matches!(
            self.session
                .dispatch(self.session.key(), Event::Resize(size)),
            Effect::Resize(_)
        ) {
            return Err(io::ErrorKind::BrokenPipe.into());
        }
        let master = self.master.as_deref().ok_or(io::ErrorKind::BrokenPipe)?;
        native::resize(master.as_raw_fd(), size)
    }

    /// Return None on timeout. Exit is delivered exactly once after all bytes.
    pub fn recv(&mut self, timeout: Duration) -> io::Result<Option<Output>> {
        let key = self.session.key();
        match self
            .output
            .as_ref()
            .ok_or(io::ErrorKind::BrokenPipe)?
            .recv_timeout(timeout)
        {
            Ok(chunk) => {
                let bytes = chunk?;
                self.session.dispatch(key, Event::Output(&bytes));
                Ok(Some(Output::Bytes(bytes)))
            }
            Err(mpsc::RecvTimeoutError::Timeout) => Ok(None),
            Err(mpsc::RecvTimeoutError::Disconnected) => {
                self.output.take();
                self.wake.take();
                self.session.dispatch(key, Event::OutputClosed);
                self.reader
                    .take()
                    .ok_or_else(|| io::Error::other("PTY reader missing"))?
                    .join()
                    .map_err(|_| io::Error::other("PTY reader panicked"))?;
                let exit = self
                    .waiter
                    .take()
                    .ok_or_else(|| io::Error::other("PTY waiter missing"))?
                    .join()
                    .map_err(|_| io::Error::other("PTY waiter panicked"))??;
                self.master.take();
                self.session.dispatch(key, Event::Exited(exit));
                Ok(Some(Output::Exited(exit)))
            }
        }
    }

    /// Stop the root and its foreground group with SIGHUP. Call recv to drain
    /// remaining output, or drop to discard and reclaim all descriptors.
    pub fn shutdown(&mut self) -> io::Result<()> {
        self.session.dispatch(self.session.key(), Event::Close);
        if !self.child.is_reaped() {
            let master_fd = self.master.as_deref().map(AsRawFd::as_raw_fd);
            self.child.signal_session(master_fd, libc::SIGHUP)?;
        }
        Ok(())
    }
}

impl Drop for UnixPty {
    fn drop(&mut self) {
        // Switch the reader to discard mode, then stop the session and reap
        // it while the reader keeps draining a blocked child's output.
        self.output.take();
        if !self.child.is_reaped() {
            let master_fd = self.master.as_deref().map(AsRawFd::as_raw_fd);
            let _ = self.child.signal_session(master_fd, libc::SIGKILL);
        }
        let draining = matches!(
            self.reader.as_ref(),
            Some(reader) if !reader.is_finished()
        );
        if !draining {
            // With no reader left, close the master so a child blocked on a
            // full PTY output buffer can finish its write and take the signal.
            self.master.take();
        }
        if let Some(waiter) = self.waiter.take() {
            let _ = waiter.join();
        } else {
            self.child.reap_now();
        }
        if let Some(reader) = self.reader.as_ref() {
            if !reader.is_finished() {
                if let Some(mut wake) = self.wake.take() {
                    let _ = wake.write(&[1]);
                }
            } else {
                self.wake.take();
            }
        }
        self.master.take();
        if let Some(reader) = self.reader.take() {
            let _ = reader.join();
        }
    }
}
