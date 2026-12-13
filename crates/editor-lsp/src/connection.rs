use std::collections::{HashMap, VecDeque};
use std::io::Write;
use std::process::ChildStdin;
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use super::PendingResponse;

pub const MAX_PENDING_REQUESTS: usize = 32;
pub const REQUEST_BACKPRESSURE: &str = "LSP request backpressure";
pub(crate) const MAX_REQUEST_LIFETIME: Duration = Duration::from_secs(60);
const MAX_FRAMES: usize = 96;
const MAX_REQUEST_FRAMES: usize = 64;
const MAX_BYTES: usize = 32 * 1024 * 1024;

struct Frame {
    request_id: Option<i64>,
    text: String,
}

impl Frame {
    fn new(request_id: Option<i64>, message: &Value) -> Result<Self, String> {
        let body = serde_json::to_string(message).map_err(|error| error.to_string())?;
        Ok(Self {
            request_id,
            text: format!("Content-Length: {}\r\n\r\n{body}", body.len()),
        })
    }
}

#[derive(Default)]
struct State {
    closed: bool,
    requests: HashMap<i64, PendingResponse>,
    frames: VecDeque<Frame>,
    bytes: usize,
}

impl State {
    fn push(&mut self, frame: Frame) -> bool {
        if self.frames.len() == MAX_FRAMES || frame.text.len() > MAX_BYTES - self.bytes {
            return false;
        }
        self.bytes += frame.text.len();
        self.frames.push_back(frame);
        true
    }

    fn close(&mut self) {
        self.closed = true;
        self.requests.clear();
        self.frames.clear();
        self.bytes = 0;
    }
}

#[derive(Default)]
pub(crate) struct Connection {
    state: Mutex<State>,
    changed: Condvar,
}

impl Connection {
    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|error| error.into_inner())
    }

    pub(crate) fn start(self: &Arc<Self>, stdin: ChildStdin) -> Result<(), String> {
        let writer = Arc::clone(self);
        let deadline = Arc::clone(self);
        std::thread::Builder::new()
            .name("lsp-writer".into())
            .spawn(move || writer.write_loop(stdin))
            .map_err(|error| error.to_string())?;
        if let Err(error) = std::thread::Builder::new()
            .name("lsp-deadlines".into())
            .spawn(move || deadline.expire_loop())
        {
            self.close();
            return Err(error.to_string());
        }
        Ok(())
    }

    pub(crate) fn send(&self, message: &Value) -> Result<(), String> {
        let frame = Frame::new(None, message)?;
        let mut state = self.lock();
        if state.closed {
            return Err("LSP connection closed".into());
        }
        if !state.push(frame) {
            // A lost synchronization frame would invalidate subsequent requests.
            state.close();
            self.changed.notify_all();
            return Err("LSP outbound queue full; reconnect to resynchronize".into());
        }
        self.changed.notify_all();
        Ok(())
    }

    pub(crate) fn request(
        &self,
        id: i64,
        message: &Value,
        pending: PendingResponse,
        shutdown: bool,
    ) -> Result<(), String> {
        let frame = Frame::new(Some(id), message)?;
        let mut state = self.lock();
        if state.closed {
            return Err("LSP connection closed".into());
        }
        let limit = MAX_PENDING_REQUESTS + usize::from(shutdown);
        if state.requests.len() >= limit
            || (!shutdown && !Self::has_request_room(&state, &frame))
            || !state.push(frame)
        {
            return Err(REQUEST_BACKPRESSURE.into());
        }
        state.requests.insert(id, pending);
        self.changed.notify_all();
        Ok(())
    }

    pub(crate) fn take_response(&self, id: i64) -> Option<PendingResponse> {
        let mut state = self.lock();
        let request = state.requests.remove(&id)?;
        self.changed.notify_all();
        (Instant::now() < request.deadline).then_some(request)
    }

    pub(crate) fn set_deadline(&self, id: i64, deadline: Instant) {
        if let Some(request) = self.lock().requests.get_mut(&id) {
            request.deadline = request.deadline.min(deadline);
            self.changed.notify_all();
        }
    }

    pub(crate) fn cancel(&self, id: i64) {
        let mut state = self.lock();
        if state.requests.remove(&id).is_some() {
            Self::enqueue_cancellation(&mut state, id);
            self.changed.notify_all();
        }
    }

    fn has_request_room(state: &State, frame: &Frame) -> bool {
        state.frames.len() < MAX_REQUEST_FRAMES
            && frame.text.len() <= (MAX_BYTES / 2).saturating_sub(state.bytes)
    }

    fn enqueue_cancellation(state: &mut State, id: i64) {
        if let Some(index) = state
            .frames
            .iter()
            .position(|frame| frame.request_id == Some(id))
        {
            let frame = state.frames.remove(index).expect("queued request frame");
            state.bytes -= frame.text.len();
        } else if let Ok(frame) = Frame::new(
            None,
            &json!({
                "jsonrpc": "2.0", "method": "$/cancelRequest", "params": {"id": id}
            }),
        ) {
            // Local cancellation has already released the request. A congested
            // pipe may prevent the service from receiving the best-effort notice.
            if Self::has_request_room(state, &frame) {
                state.push(frame);
            }
        }
    }

    pub(crate) fn close(&self) {
        self.lock().close();
        self.changed.notify_all();
    }

    pub(crate) fn pending_count(&self) -> usize {
        self.lock().requests.len()
    }

    pub(crate) fn is_open(&self) -> bool {
        !self.lock().closed
    }

    fn write_loop(&self, mut stdin: impl Write) {
        loop {
            let frame = {
                let mut state = self
                    .changed
                    .wait_while(self.lock(), |state| {
                        !state.closed && state.frames.is_empty()
                    })
                    .unwrap_or_else(|error| error.into_inner());
                let Some(frame) = state.frames.pop_front() else {
                    return;
                };
                state.bytes -= frame.text.len();
                frame
            };
            if std::env::var_os("ALULA_LSP_DEBUG").is_some() {
                if let Ok(mut file) = std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open("alula_lsp_out.log")
                {
                    let _ = file.write_all(frame.text.as_bytes());
                }
            }
            if stdin
                .write_all(frame.text.as_bytes())
                .and_then(|()| stdin.flush())
                .is_err()
            {
                self.close();
                return;
            }
        }
    }

    fn expire_loop(&self) {
        let mut state = self.lock();
        while !state.closed {
            let next = state
                .requests
                .values()
                .map(|request| request.deadline)
                .min();
            let Some(next) = next else {
                state = self
                    .changed
                    .wait(state)
                    .unwrap_or_else(|error| error.into_inner());
                continue;
            };
            let now = Instant::now();
            if let Some(delay) = next
                .checked_duration_since(now)
                .filter(|delay| !delay.is_zero())
            {
                (state, _) = self
                    .changed
                    .wait_timeout(state, delay)
                    .unwrap_or_else(|error| error.into_inner());
                continue;
            }
            let expired: Vec<_> = state
                .requests
                .iter()
                .filter_map(|(id, request)| (request.deadline <= now).then_some(*id))
                .collect();
            for id in expired {
                state.requests.remove(&id);
                Self::enqueue_cancellation(&mut state, id);
            }
            self.changed.notify_all();
        }
    }
}
