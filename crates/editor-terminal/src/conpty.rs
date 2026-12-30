//! Windows PTY backend for a worker, never the UI thread. A dedicated reader
//! continues draining during ClosePseudoConsole, including on pre-24H2 hosts.
mod native;
pub mod supervisor;

use editor_process::{windows_kill_on_close_job, ProcessSupervisor};

use crate::flow::{Batch, ByteQueue, Stats, BATCH_BYTES};
use crate::{Effect, Event, Exit, GridSize, Session};
use native::{Api, Child, Console};
use std::ffi::OsStr;
use std::io::{self, Read, Write};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::Duration;

pub struct Launch<'a> {
    pub executable: &'a Path,
    /// Trusted Windows command line following argv[0], already quoted for
    /// the selected shell. The executable is always passed separately.
    pub command_tail: &'a OsStr,
    pub cwd: &'a Path,
    /// A complete child environment. None inherits the host and Some(empty)
    /// deliberately starts with no inherited entries.
    pub environment: Option<&'a std::collections::BTreeMap<String, String>>,
}

#[derive(Debug)]
pub enum Output {
    Bytes(Vec<u8>),
    Exited(Exit),
}

#[derive(Debug)]
pub enum BatchOutput {
    Bytes(Batch),
    Exited(Exit, FlowStatus),
}

#[derive(Debug, Clone, Copy)]
pub struct FlowStatus {
    pub input: Stats,
    pub output: Stats,
}

// Publish EOF only after the reader and the process waiter have both exited.
struct Completion(Arc<ByteQueue>);
impl Drop for Completion {
    fn drop(&mut self) {
        self.0.finish(None);
    }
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
    // The waiter must still close the job as soon as the shell exits.
    job: std::sync::Weak<std::os::windows::io::OwnedHandle>,
    console: Arc<Mutex<Option<Console>>>,
    input: Arc<ByteQueue>,
    output: Arc<ByteQueue>,
    writer: Option<JoinHandle<()>>,
    reader: Option<JoinHandle<()>>,
    waiter: Option<JoinHandle<io::Result<u32>>>,
}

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
        let (console, mut writer, mut pipe) = Console::open(api?, session.initial_size())?;
        checkpoint()?;
        let job = Arc::new(windows_kill_on_close_job()?);
        let child = console.start(launch, &job)?;
        checkpoint()?;
        session.dispatch(key, Event::Ready(child.pid));
        let console = Arc::new(Mutex::new(Some(console)));
        let input = Arc::new(ByteQueue::default());
        let output = Arc::new(ByteQueue::default());
        let completion = Arc::new(Completion(output.clone()));
        let reading = completion.clone();
        let reader = thread::Builder::new()
            .name(format!("pty-read-{}", child.pid))
            .spawn(move || {
                let mut buf = [0; BATCH_BYTES];
                loop {
                    match pipe.read(&mut buf) {
                        Ok(0) => break,
                        Ok(n) => {
                            if reading.0.push(&buf[..n]).is_err() {
                                break;
                            }
                        }
                        Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                        Err(e) => {
                            if e.kind() != io::ErrorKind::BrokenPipe {
                                reading.0.finish(Some(e.kind()));
                            }
                            break;
                        }
                    }
                }
            })?;
        let mut pty = Self {
            session,
            child,
            job: Arc::downgrade(&job),
            console,
            input: input.clone(),
            writer: None,
            output,
            reader: Some(reader),
            waiter: None,
        };
        pty.writer = Some(
            thread::Builder::new()
                .name(format!("pty-write-{}", pty.pid()))
                .spawn(move || {
                    while let Ok(crate::flow::Read::Batch(batch)) = input.read(None) {
                        if let Err(error) = writer.write_all(&batch.bytes) {
                            input.finish(Some(error.kind()));
                            break;
                        }
                        input
                            .acknowledge(batch.end)
                            .expect("single PTY input writer");
                    }
                })?,
        );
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

    /// Only queried at a lifecycle decision. The shell itself is one member.
    pub fn has_child_processes(&self) -> io::Result<bool> {
        match self.job.upgrade() {
            Some(job) => Ok(native::active_processes(&job)? > 1),
            None => Ok(false),
        }
    }

    pub fn single_child_name(&self) -> Option<String> {
        native::single_child_name(self.job.upgrade()?.as_ref(), self.pid())
    }

    pub fn pid(&self) -> u32 {
        self.child.pid
    }
    pub fn session(&self) -> &Session {
        &self.session
    }

    /// Nonblocking input admission. WouldBlock consumes no bytes. Observe
    /// written bytes, asynchronous errors and remaining input via flow_status.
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
        self.input.try_write(data)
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

    pub fn flow_status(&self) -> FlowStatus {
        FlowStatus {
            input: self.input.stats(),
            output: self.output.stats(),
        }
    }

    pub fn acknowledge(&self, end: u64) -> io::Result<()> {
        self.output.acknowledge(end)
    }

    /// Convenience for synchronous consumers. Do not mix with outstanding
    /// unacknowledged batches from recv_batch.
    pub fn recv(&mut self, timeout: Duration) -> io::Result<Option<Output>> {
        let stats = self.output.stats();
        if stats.delivered != stats.acknowledged {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        Ok(match self.recv_batch(timeout)? {
            Some(BatchOutput::Bytes(batch)) => {
                self.acknowledge(batch.end)?;
                Some(Output::Bytes(batch.bytes))
            }
            Some(BatchOutput::Exited(exit, _)) => Some(Output::Exited(exit)),
            None => None,
        })
    }

    /// Exit follows the acknowledgement of the last byte, including the tail
    /// buffered while the process was exiting. None denotes a timeout.
    pub fn recv_batch(&mut self, timeout: Duration) -> io::Result<Option<BatchOutput>> {
        let key = self.session.key();
        if self.session.is_closed() {
            return Err(io::ErrorKind::BrokenPipe.into());
        }
        match self.output.read(Some(timeout))? {
            crate::flow::Read::Batch(batch) => {
                self.session.dispatch(key, Event::Output(&batch.bytes));
                Ok(Some(BatchOutput::Bytes(batch)))
            }
            crate::flow::Read::Timeout => Ok(None),
            crate::flow::Read::End => {
                self.input.finish(None);
                self.session.dispatch(key, Event::OutputClosed);
                self.reader
                    .take()
                    .unwrap()
                    .join()
                    .map_err(|_| io::Error::other("PTY reader panicked"))?;
                self.writer
                    .take()
                    .unwrap()
                    .join()
                    .map_err(|_| io::Error::other("PTY writer panicked"))?;
                let code = self
                    .waiter
                    .take()
                    .unwrap()
                    .join()
                    .map_err(|_| io::Error::other("PTY waiter panicked"))??;
                let exit = Exit::Code(code);
                self.session.dispatch(key, Event::Exited(exit));
                Ok(Some(BatchOutput::Exited(exit, self.flow_status())))
            }
        }
    }

    /// Stop the root. Call recv to drain remaining output, or drop to discard.
    pub fn shutdown(&mut self) -> io::Result<()> {
        self.session.dispatch(self.session.key(), Event::Close);
        self.child.terminate()?;
        self.input.finish(None);
        Ok(())
    }
}

impl Drop for ConPty {
    fn drop(&mut self) {
        // Wake both queue workers even when the consumer withheld credit.
        self.output.finish(None);
        self.input.finish(None);
        let _ = self.shutdown();
        if let Some(waiter) = self.waiter.take() {
            let _ = waiter.join();
        } else {
            self.console
                .lock()
                .unwrap_or_else(|p| p.into_inner())
                .take();
        }
        if let Some(writer) = self.writer.take() {
            let _ = writer.join();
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
            environment: None,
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
