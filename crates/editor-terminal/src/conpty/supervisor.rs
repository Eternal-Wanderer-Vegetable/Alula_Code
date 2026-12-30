//! Owned by the terminal worker, not a UI thread. Starts run independently.
//! Only a matching launch key can claim output, cancel or release a session.
use super::{BatchOutput, ConPty, FlowStatus, Launch, Output};
use crate::{GridSize, Session, SessionKey};
use std::collections::HashMap;
use std::io::{self, ErrorKind};
use std::sync::{
    atomic::{AtomicBool, Ordering},
    mpsc, Arc,
};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub total: usize,
    pub per_window: usize,
    pub per_workspace: usize,
    pub startup: Duration,
    pub grace: Duration,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            total: 64,
            per_window: 16,
            per_workspace: 8,
            startup: Duration::from_secs(10),
            grace: Duration::from_millis(250),
        }
    }
}

struct Starting {
    deadline: Instant,
    cancel: Arc<AtomicBool>,
    result: mpsc::Receiver<io::Result<ConPty>>,
    worker: JoinHandle<()>,
}

enum State {
    Starting(Starting),
    Running(Box<ConPty>),
    // Native calls cannot be interrupted mid-call. Charge cancelled workers
    // against their original budgets until the final checkpoint and cleanup.
    Cancelling(JoinHandle<()>),
}

struct Slot {
    workspace: Option<String>,
    state: State,
}

pub struct TerminalSupervisor {
    limits: Limits,
    slots: HashMap<SessionKey, Slot>,
}

impl TerminalSupervisor {
    pub fn new(limits: Limits) -> Self {
        Self {
            limits,
            slots: HashMap::new(),
        }
    }

    pub fn occupied(&mut self) -> usize {
        self.slots.retain(
            |_, slot| !matches!(&slot.state, State::Cancelling(worker) if worker.is_finished()),
        );
        self.slots.len()
    }

    /// Reserve capacity before creating any OS resource. Workspaces with
    /// the same identity share a quota. Unscoped terminals belong to a window.
    pub fn begin(&mut self, session: Session, launch: &Launch<'_>) -> io::Result<()> {
        let key = session.key();
        let workspace = session.metadata().workspace.clone();
        if self.occupied() >= self.limits.total {
            return Err(io::Error::new(
                ErrorKind::QuotaExceeded,
                "terminal host limit",
            ));
        }
        let mut window_count = 0;
        let mut workspace_count = 0;
        for (other, slot) in &self.slots {
            if other.window == key.window {
                if other.terminal == key.terminal {
                    return Err(ErrorKind::AlreadyExists.into());
                }
                window_count += 1;
            }
            if workspace == slot.workspace && (workspace.is_some() || key.window == other.window) {
                workspace_count += 1;
            }
        }
        if window_count >= self.limits.per_window {
            return Err(io::Error::new(
                ErrorKind::QuotaExceeded,
                "terminal window limit",
            ));
        }
        if workspace_count >= self.limits.per_workspace {
            return Err(io::Error::new(
                ErrorKind::QuotaExceeded,
                "terminal workspace limit",
            ));
        }
        let deadline = Instant::now()
            .checked_add(self.limits.startup)
            .ok_or(ErrorKind::InvalidInput)?;
        let cancel = Arc::new(AtomicBool::new(false));
        let flag = cancel.clone();
        let (send, result) = mpsc::sync_channel(1);
        let exe = launch.executable.to_owned();
        let cwd = launch.cwd.to_owned();
        let tail = launch.command_tail.to_owned();
        let environment = launch.environment.cloned();
        let worker = thread::Builder::new()
            .name(format!("pty-start-{}", key.terminal))
            .spawn(move || {
                let launch = Launch {
                    executable: &exe,
                    cwd: &cwd,
                    command_tail: &tail,
                    environment: environment.as_ref(),
                };
                let mut started = ConPty::spawn(session, &launch, || {
                    flag.load(Ordering::Acquire) || Instant::now() >= deadline
                });
                if Instant::now() >= deadline {
                    started = Err(ErrorKind::TimedOut.into());
                }
                // A dropped receiver destroys any late PTY instead of publishing it.
                let _ = send.send(started);
            })?;
        self.slots.insert(
            key,
            Slot {
                workspace,
                state: State::Starting(Starting {
                    deadline,
                    cancel,
                    result,
                    worker,
                }),
            },
        );
        Ok(())
    }

    /// Bound the worker's wait by the original startup deadline. A successful
    /// launch queued before the deadline can still be collected afterwards.
    pub fn wait_ready(&mut self, key: SessionKey) -> io::Result<u32> {
        let slot = self.slots.get_mut(&key).ok_or(ErrorKind::NotFound)?;
        let start = match &slot.state {
            State::Running(pty) => return Ok(pty.pid()),
            State::Cancelling(_) => return Err(ErrorKind::Interrupted.into()),
            State::Starting(start) => start,
        };
        let remaining = start.deadline.saturating_duration_since(Instant::now());
        match start.result.recv_timeout(remaining) {
            Ok(Ok(pty)) => {
                let pid = pty.pid();
                slot.state = State::Running(Box::new(pty));
                Ok(pid)
            }
            Ok(Err(error)) => {
                self.slots.remove(&key);
                Err(error)
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => {
                self.slots.remove(&key);
                Err(io::Error::other("terminal launch worker lost"))
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {
                self.cancel(key);
                Err(ErrorKind::TimedOut.into())
            }
        }
    }

    fn running(&mut self, key: SessionKey) -> io::Result<&mut ConPty> {
        match &mut self.slots.get_mut(&key).ok_or(ErrorKind::NotFound)?.state {
            State::Running(pty) => Ok(pty),
            _ => Err(ErrorKind::NotConnected.into()),
        }
    }

    pub fn write(&mut self, key: SessionKey, bytes: &[u8]) -> io::Result<()> {
        self.running(key)?.write(bytes)
    }
    pub fn resize(&mut self, key: SessionKey, size: GridSize) -> io::Result<()> {
        self.running(key)?.resize(size)
    }
    pub fn has_child_processes(&mut self, key: SessionKey) -> io::Result<bool> {
        self.running(key)?.has_child_processes()
    }

    pub fn single_child_name(&mut self, key: SessionKey) -> Option<String> {
        self.running(key).ok()?.single_child_name()
    }

    pub fn flow_status(&mut self, key: SessionKey) -> io::Result<FlowStatus> {
        Ok(self.running(key)?.flow_status())
    }
    pub fn acknowledge(&mut self, key: SessionKey, end: u64) -> io::Result<()> {
        self.running(key)?.acknowledge(end)
    }
    pub fn recv_batch(
        &mut self,
        key: SessionKey,
        timeout: Duration,
    ) -> io::Result<Option<BatchOutput>> {
        let event = self.running(key)?.recv_batch(timeout);
        if matches!(event, Ok(Some(BatchOutput::Exited(..))) | Err(_)) {
            self.slots.remove(&key);
        }
        event
    }

    /// Drain on exit before returning the budget, including abnormal exits.
    pub fn recv(&mut self, key: SessionKey, timeout: Duration) -> io::Result<Option<Output>> {
        let output = self.running(key)?.recv(timeout);
        if matches!(output, Ok(Some(Output::Exited(_))))
            || matches!(&output,Err(e) if e.kind()!=ErrorKind::InvalidInput)
        {
            self.slots.remove(&key);
        }
        output
    }

    /// Immediate cancellation, including a start that has not been claimed yet.
    pub fn cancel(&mut self, key: SessionKey) {
        let Some(mut slot) = self.slots.remove(&key) else {
            return;
        };
        match slot.state {
            State::Starting(start) => {
                start.cancel.store(true, Ordering::Release);
                drop(start.result);
                slot.state = State::Cancelling(start.worker);
            }
            State::Running(_) => return,
            State::Cancelling(_) => {}
        }
        self.slots.insert(key, slot);
    }

    pub fn close_window(&mut self, window: u64) {
        self.close_matching(|key, _| key.window == window);
    }
    pub fn close_workspace(&mut self, window: u64, workspace: &str) {
        self.close_matching(|key, slot| {
            key.window == window && slot.workspace.as_deref() == Some(workspace)
        });
    }

    fn close_matching(&mut self, matches: impl Fn(&SessionKey, &Slot) -> bool) {
        let mut running = Vec::new();
        for (key, slot) in &mut self.slots {
            if !matches(key, slot) {
                continue;
            }
            match &mut slot.state {
                State::Starting(start) => start.cancel.store(true, Ordering::Release),
                State::Running(pty) => {
                    pty.input.finish(None);
                    running.push(*key);
                }
                State::Cancelling(_) => {}
            }
        }
        // Give all shells EOF together, then drain for one shared grace
        // interval. Dropping a remaining PTY forces the entire job closed.
        let began = Instant::now();
        for key in running {
            let Some(Slot {
                state: State::Running(mut pty),
                ..
            }) = self.slots.remove(&key)
            else {
                continue;
            };
            while let Some(left) = self.limits.grace.checked_sub(began.elapsed()) {
                if !matches!(pty.recv(left), Ok(Some(Output::Bytes(_)))) {
                    break;
                }
            }
        }
        let keys: Vec<_> = self
            .slots
            .iter()
            .filter_map(|(key, slot)| matches(key, slot).then_some(*key))
            .collect();
        for key in keys {
            self.cancel(key);
        }
    }
}

impl Drop for TerminalSupervisor {
    fn drop(&mut self) {
        for slot in self.slots.values() {
            if let State::Starting(start) = &slot.state {
                start.cancel.store(true, Ordering::Release);
            }
        }
    }
}
