//! Platform-neutral PTY contract. The backend owns handles and orders reader
//! events. The session owns no queue, does no I/O and never decodes PTY bytes.

use editor_process::{ProcessKind, ProcessMetadata};
use std::io::ErrorKind;
use std::num::NonZeroU16;

/// Persist the terminal id across relaunches, but never reuse a launch key.
/// Workspace identity belongs to the owner, not the shell's mutable cwd.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct SessionKey {
    pub window: u64,
    pub terminal: u64,
    pub generation: u64,
    pub request: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct GridSize {
    pub cols: NonZeroU16,
    pub rows: NonZeroU16,
}

impl GridSize {
    pub fn new(cols: u16, rows: u16) -> Result<Self, ErrorKind> {
        Ok(Self {
            cols: NonZeroU16::new(cols).ok_or(ErrorKind::InvalidInput)?,
            rows: NonZeroU16::new(rows).ok_or(ErrorKind::InvalidInput)?,
        })
    }
}

/// Keep the full Windows process code, and distinguish a Unix signal from
/// a shell which explicitly returned 128 + signal.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Exit {
    Code(u32),
    Signal(i32),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event<'a> {
    Ready(u32),
    StartFailed(ErrorKind),
    Output(&'a [u8]),
    OutputClosed,
    Exited(Exit),
    Input(&'a [u8]),
    Resize(GridSize),
    Close,
}

/// A single dispatch returns at most one effect. The backend must always
/// reclaim its child, including a launch that lost a race with cancellation.
#[derive(Debug, PartialEq, Eq)]
pub enum Effect<'a> {
    Pending,
    Stale,
    Ignored,
    Ready(u32),
    Failed(ErrorKind),
    CancelStart,
    Shutdown,
    Write(&'a [u8]),
    Deliver(&'a [u8]),
    Resize(GridSize),
    Finished(Exit),
}

#[derive(Debug)]
enum State {
    Starting,
    Running {
        closing: bool,
        eof: bool,
        exit: Option<Exit>,
    },
    Closed,
}

#[derive(Debug)]
pub struct Session {
    key: SessionKey,
    metadata: ProcessMetadata,
    initial_size: GridSize,
    state: State,
}

impl Session {
    pub fn new(key: SessionKey, workspace: Option<String>, initial_size: GridSize) -> Self {
        Self {
            key,
            metadata: ProcessMetadata::new(
                format!("Terminal {}:{}", key.window, key.terminal),
                ProcessKind::Terminal,
                workspace,
            ),
            initial_size,
            state: State::Starting,
        }
    }

    pub fn key(&self) -> SessionKey {
        self.key
    }
    pub fn metadata(&self) -> &ProcessMetadata {
        &self.metadata
    }
    pub fn initial_size(&self) -> GridSize {
        self.initial_size
    }
    pub fn is_closed(&self) -> bool {
        matches!(self.state, State::Closed)
    }

    /// The reader posts OutputClosed after its last byte. The waiter can
    /// report Exited before or after that, so neither alone finishes a session.
    pub fn dispatch<'a>(&mut self, key: SessionKey, event: Event<'a>) -> Effect<'a> {
        if self.key != key {
            return Effect::Stale;
        }
        match &mut self.state {
            State::Closed => Effect::Ignored,
            State::Starting => match event {
                Event::Close => {
                    self.state = State::Closed;
                    Effect::CancelStart
                }
                Event::StartFailed(reason) => {
                    self.state = State::Closed;
                    Effect::Failed(reason)
                }
                Event::Ready(pid) if pid != 0 => {
                    self.state = State::Running {
                        closing: false,
                        eof: false,
                        exit: None,
                    };
                    Effect::Ready(pid)
                }
                _ => Effect::Ignored,
            },
            State::Running { closing, eof, exit } => {
                match event {
                    Event::Input(bytes) if !*closing && exit.is_none() && !bytes.is_empty() => {
                        return Effect::Write(bytes)
                    }
                    Event::Resize(size) if !*closing && exit.is_none() => {
                        return Effect::Resize(size)
                    }
                    Event::Close if !*closing && exit.is_none() => {
                        *closing = true;
                        return Effect::Shutdown;
                    }
                    Event::Output(bytes) if !*eof && !bytes.is_empty() => {
                        return Effect::Deliver(bytes)
                    }
                    Event::OutputClosed if !*eof => *eof = true,
                    Event::Exited(status) if exit.is_none() => *exit = Some(status),
                    _ => return Effect::Ignored,
                }
                if let (true, Some(status)) = (*eof, *exit) {
                    self.state = State::Closed;
                    Effect::Finished(status)
                } else {
                    Effect::Pending
                }
            }
        }
    }
}

#[cfg(unix)]
pub mod unix;

#[cfg(windows)]
pub mod conpty;
