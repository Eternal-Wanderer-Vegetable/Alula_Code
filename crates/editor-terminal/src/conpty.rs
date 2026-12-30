//! Windows PTY backend for a worker, never the UI thread. A dedicated reader
//! continues draining during ClosePseudoConsole, including on pre-24H2 hosts.
mod native;
pub mod supervisor;

use editor_process::{windows_kill_on_close_job, ProcessSupervisor};

use crate::{Effect, Event, Exit, GridSize, Session};
use native::{Api, Child, Console};
use std::ffi::OsStr;
use std::fs::File;
use std::io::{self, Read, Write};
use std::path::Path;
use std::sync::{mpsc, Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::Duration;

pub struct Launch<'a> {
    pub executable: &'a Path,
    /// Trusted Windows command line following argv[0], already quoted for
    /// the selected shell. The executable is always passed separately.
    pub command_tail: &'a OsStr,
    pub cwd: &'a Path,
}

#[derive(Debug)]
pub enum Output {
    Bytes(Vec<u8>),
    Exited(Exit),
}

// Also unregister if creating the waiting thread fails.
struct Registration(u32);

impl Drop for Registration {
    fn drop(&mut self) {
        let _ = ProcessSupervisor::global().unregister_external(self.0);
    }
}

pub struct ConPty {
    session: Session,
    child: Child,
    console: Arc<Mutex<Option<Console>>>,
    writer: Option<File>,
    output: Option<mpsc::Receiver<io::Result<Vec<u8>>>>,
    reader: Option<JoinHandle<()>>,
    waiter: Option<JoinHandle<io::Result<u32>>>,
}

const CHUNK: usize = 8192;
const SLOTS: usize = 16;

impl ConPty {
    pub fn supported() -> bool {
        Api::load().is_ok()
    }

    pub fn spawn(
        session: Session,
        launch: &Launch<'_>,
        cancelled: impl FnMut() -> bool,
    ) -> io::Result<Self> {
        Self::start(session, launch, cancelled, Api::load())
    }

    fn start(
        mut session: Session,
        launch: &Launch<'_>,
        mut cancelled: impl FnMut() -> bool,
        api: io::Result<Api>,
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
        let (console, writer, mut pipe) = Console::open(api?, session.initial_size())?;
        checkpoint()?;
        let job = windows_kill_on_close_job()?;
        let child = console.start(launch, &job)?;
        checkpoint()?;
        session.dispatch(key, Event::Ready(child.pid));
        let console = Arc::new(Mutex::new(Some(console)));
        let (send, output) = mpsc::sync_channel(SLOTS);
        // Hold the channel open until both the reader and the waiter finish.
        let completion = send.clone();
        let reader = thread::Builder::new()
            .name(format!("pty-read-{}", child.pid))
            .spawn(move || {
                let mut buf = [0; CHUNK];
                loop {
                    match pipe.read(&mut buf) {
                        Ok(0) => break,
                        Ok(n) => {
                            if send.send(Ok(buf[..n].to_vec())).is_err() {
                                break;
                            }
                        }
                        Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                        Err(e) => {
                            if e.kind() != io::ErrorKind::BrokenPipe {
                                let _ = send.send(Err(e));
                            }
                            break;
                        }
                    }
                }
            })?;
        let mut pty = Self {
            session,
            child,
            console,
            writer: Some(writer),
            output: Some(output),
            reader: Some(reader),
            waiter: None,
        };
        ProcessSupervisor::global().register_external(pty.pid(), pty.session.metadata().clone())?;
        let registration = Registration(pty.pid());
        let process = Arc::clone(&pty.child.handle);
        let owner = Arc::clone(&pty.console);
        pty.waiter = Some(
            thread::Builder::new()
                .name(format!("pty-wait-{}", pty.child.pid))
                .spawn(move || {
                    let status = native::wait(&process);
                    // Orphaned descendants may still hold the PTY open.
                    drop(job);
                    drop(registration);
                    let con = owner.lock().unwrap_or_else(|p| p.into_inner()).take();
                    drop(con);
                    drop(completion);
                    status
                })?,
        );
        checkpoint()?;
        Ok(pty)
    }

    pub fn pid(&self) -> u32 {
        self.child.pid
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
        self.writer
            .as_mut()
            .ok_or(io::ErrorKind::BrokenPipe)?
            .write_all(data)
    }

    pub fn resize(&mut self, size: GridSize) -> io::Result<()> {
        if !matches!(
            self.session
                .dispatch(self.session.key(), Event::Resize(size)),
            Effect::Resize(_)
        ) {
            return Err(io::ErrorKind::BrokenPipe.into());
        }
        self.console
            .lock()
            .unwrap_or_else(|p| p.into_inner())
            .as_mut()
            .ok_or(io::ErrorKind::BrokenPipe)?
            .resize(size)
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
                self.writer.take();
                self.session.dispatch(key, Event::OutputClosed);
                self.reader
                    .take()
                    .unwrap()
                    .join()
                    .map_err(|_| io::Error::other("PTY reader panicked"))?;
                let code = self
                    .waiter
                    .take()
                    .unwrap()
                    .join()
                    .map_err(|_| io::Error::other("PTY waiter panicked"))??;
                let exit = Exit::Code(code);
                self.session.dispatch(key, Event::Exited(exit));
                Ok(Some(Output::Exited(exit)))
            }
        }
    }

    /// Stop the root. Call recv to drain remaining output, or drop to discard.
    pub fn shutdown(&mut self) -> io::Result<()> {
        self.session.dispatch(self.session.key(), Event::Close);
        self.child.terminate()?;
        self.writer.take();
        Ok(())
    }
}

impl Drop for ConPty {
    fn drop(&mut self) {
        // Disconnect a full channel before waiting for the reader to finish.
        self.output.take();
        let _ = self.shutdown();
        if let Some(waiter) = self.waiter.take() {
            let _ = waiter.join();
        } else {
            self.console
                .lock()
                .unwrap_or_else(|p| p.into_inner())
                .take();
        }
        if let Some(reader) = self.reader.take() {
            let _ = reader.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::SessionKey;
    #[test]
    fn unavailable_api_never_launches_a_fallback() {
        let session = Session::new(
            SessionKey {
                window: 1,
                terminal: 1,
                generation: 1,
                request: 1,
            },
            None,
            GridSize::new(80, 24).unwrap(),
        );
        let launch = Launch {
            executable: Path::new("missing"),
            command_tail: OsStr::new(""),
            cwd: Path::new("."),
        };
        let err = ConPty::start(
            session,
            &launch,
            || false,
            Err(io::ErrorKind::Unsupported.into()),
        )
        .err()
        .unwrap();
        assert_eq!(err.kind(), io::ErrorKind::Unsupported);
    }
}
