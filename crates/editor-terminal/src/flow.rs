//! Bounded, ordered raw PTY bytes. Positions are cumulative byte counts
//! within one launch, never text offsets. Delivery alone releases no credit.
use std::collections::VecDeque;
use std::io::{self, ErrorKind};
use std::sync::{Condvar, Mutex};
use std::time::Duration;

pub const BATCH_BYTES: usize = 8192;
pub const HIGH_WATER: usize = 100_000;
pub const LOW_WATER: usize = 5_000;

#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
pub struct Stats {
    pub accepted: u64,
    pub delivered: u64,
    pub acknowledged: u64,
    pub peak: usize,
    pub paused: bool,
    pub pauses: u64,
    pub resumes: u64,
    pub closed: bool,
    pub error: Option<ErrorKind>,
}

impl Stats {
    pub fn backlog(self) -> usize {
        (self.accepted - self.acknowledged) as usize
    }
}

#[derive(Debug)]
pub struct Batch {
    pub bytes: Vec<u8>,
    /// Exclusive position to acknowledge after consuming this and all
    /// previous batches from the same stream.
    pub end: u64,
}

#[derive(Default)]
struct Buffer {
    bytes: VecDeque<u8>,
    stats: Stats,
}

impl Buffer {
    fn append(&mut self, data: &[u8]) {
        self.bytes.extend(data);
        let stats = &mut self.stats;
        stats.accepted += data.len() as u64;
        stats.peak = stats.peak.max(stats.backlog());
        if stats.backlog() == HIGH_WATER {
            stats.paused = true;
            stats.pauses += 1;
        }
    }

    fn waiting(&self) -> bool {
        self.bytes.is_empty() && (!self.stats.closed || self.stats.backlog() != 0)
    }
}

#[derive(Default)]
pub struct ByteQueue {
    state: Mutex<Buffer>,
    changed: Condvar,
}

#[derive(Debug)]
pub enum Read {
    Timeout,
    Batch(Batch),
    End,
}

impl ByteQueue {
    pub fn stats(&self) -> Stats {
        self.state.lock().unwrap().stats
    }

    /// Producer on the control side. Accept the entire input or nothing.
    /// The caller retains its bytes and can retry after the writer drains.
    pub fn try_write(&self, data: &[u8]) -> io::Result<()> {
        if data.len() > BATCH_BYTES {
            return Err(ErrorKind::InvalidInput.into());
        }
        let mut state = self.state.lock().unwrap();
        let stats = state.stats;
        if stats.closed {
            return Err(stats.error.unwrap_or(ErrorKind::BrokenPipe).into());
        }
        if stats.paused || data.len() > HIGH_WATER - stats.backlog() {
            return Err(ErrorKind::WouldBlock.into());
        }
        state.append(data);
        self.changed.notify_all();
        Ok(())
    }

    /// For the dedicated pipe reader only. A full queue parks that reader
    /// on a condition variable, never a shared workbench or control thread.
    pub fn push(&self, mut data: &[u8]) -> io::Result<()> {
        let mut state = self.state.lock().unwrap();
        while !data.is_empty() {
            state = self
                .changed
                .wait_while(state, |s| s.stats.paused && !s.stats.closed)
                .unwrap();
            if state.stats.closed {
                return Err(ErrorKind::BrokenPipe.into());
            }
            let count = data.len().min(HIGH_WATER - state.stats.backlog());
            state.append(&data[..count]);
            data = &data[count..];
            self.changed.notify_all();
        }
        Ok(())
    }

    pub fn read(&self, timeout: Option<Duration>) -> io::Result<Read> {
        let state = self.state.lock().unwrap();
        let mut state = match timeout {
            Some(limit) => {
                self.changed
                    .wait_timeout_while(state, limit, |s| s.waiting())
                    .unwrap()
                    .0
            }
            None => self.changed.wait_while(state, |s| s.waiting()).unwrap(),
        };
        if state.waiting() {
            return Ok(Read::Timeout);
        }
        let count = BATCH_BYTES.min(state.bytes.len());
        if count == 0 {
            return match state.stats.error {
                Some(error) => Err(error.into()),
                None => Ok(Read::End),
            };
        }
        let bytes = state.bytes.drain(..count).collect();
        state.stats.delivered += count as u64;
        Ok(Read::Batch(Batch {
            bytes,
            end: state.stats.delivered,
        }))
    }

    pub fn acknowledge(&self, end: u64) -> io::Result<()> {
        let mut state = self.state.lock().unwrap();
        let stats = &mut state.stats;
        if !(stats.acknowledged..=stats.delivered).contains(&end) {
            return Err(ErrorKind::InvalidInput.into());
        }
        stats.acknowledged = end;
        if stats.paused && stats.backlog() < LOW_WATER {
            stats.paused = false;
            stats.resumes += 1;
            self.changed.notify_all();
        } else if stats.closed && stats.backlog() == 0 {
            self.changed.notify_all();
        }
        Ok(())
    }

    /// Stop accepting bytes. Existing bytes and acknowledgements drain
    /// before EOF or a producer error is reported.
    pub fn finish(&self, error: Option<ErrorKind>) {
        let mut state = self.state.lock().unwrap();
        state.stats.closed = true;
        if error.is_some() {
            state.stats.error = error;
        }
        self.changed.notify_all();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;

    #[test]
    fn pause_until_low_water_and_reject_unearned_credit() {
        let q = ByteQueue::default();
        q.push(&vec![42; HIGH_WATER]).unwrap();
        assert_eq!(q.try_write(&[9]).unwrap_err().kind(), ErrorKind::WouldBlock);
        assert_eq!(
            q.try_write(&[0; BATCH_BYTES + 1]).unwrap_err().kind(),
            ErrorKind::InvalidInput
        );
        assert!(q.acknowledge(1).is_err());
        while q.stats().delivered < HIGH_WATER as u64 {
            let Read::Batch(b) = q.read(None).unwrap() else {
                panic!()
            };
            assert!(b.bytes.len() <= BATCH_BYTES);
        }
        assert_eq!(q.stats().backlog(), HIGH_WATER);
        let boundary = (HIGH_WATER - LOW_WATER) as u64;
        q.acknowledge(boundary).unwrap();
        assert!(q.stats().paused);
        q.acknowledge(boundary + 1).unwrap();
        q.acknowledge(boundary + 1).unwrap();
        assert!(q.acknowledge(boundary).is_err());
        assert_eq!(q.stats().resumes, 1);
        q.try_write(b"end").unwrap();
        q.finish(Some(ErrorKind::Other));
        let Read::Batch(last) = q.read(None).unwrap() else {
            panic!()
        };
        assert_eq!(last.bytes, b"end");
        assert!(matches!(
            q.read(Some(Duration::ZERO)).unwrap(),
            Read::Timeout
        ));
        q.acknowledge(last.end).unwrap();
        assert_eq!(q.read(None).unwrap_err().kind(), ErrorKind::Other);
    }

    #[test]
    fn ordered_binary_stream_with_slow_consumer() {
        let q = Arc::new(ByteQueue::default());
        let bytes: Vec<u8> = (0..=255).cycle().take(7 * HIGH_WATER + 37).collect();
        q.push(&bytes[..HIGH_WATER]).unwrap();
        let producer = Arc::clone(&q);
        std::thread::scope(|scope| {
            scope.spawn(|| {
                producer.push(&bytes[HIGH_WATER..]).unwrap();
                producer.finish(None);
            });
            let mut received = Vec::new();
            while let Read::Batch(batch) = q.read(None).unwrap() {
                received.extend(batch.bytes);
                assert_eq!(batch.end, received.len() as u64);
                std::thread::sleep(Duration::from_millis(1));
                q.acknowledge(batch.end).unwrap();
            }
            assert_eq!(received, bytes);
        });
        let stats = q.stats();
        assert!(stats.pauses >= 1);
        assert_eq!(stats.peak, HIGH_WATER);
        assert_eq!(stats.pauses, stats.resumes);
        assert_eq!(stats.backlog(), 0);
        eprintln!("flow={stats:?}");
    }

    #[test]
    fn cancellation_wakes_a_full_producer() {
        let q = ByteQueue::default();
        q.push(&vec![1; HIGH_WATER]).unwrap();
        std::thread::scope(|scope| {
            let sender = scope.spawn(|| q.push(&[2]));
            q.finish(None);
            assert_eq!(
                sender.join().unwrap().unwrap_err().kind(),
                ErrorKind::BrokenPipe
            );
        });
    }
}
