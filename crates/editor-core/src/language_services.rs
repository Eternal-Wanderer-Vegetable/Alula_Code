use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Condvar, Mutex, MutexGuard, OnceLock,
    },
    time::{Duration, Instant},
};

use editor_lsp::LspServer;
use serde::Serialize;

use crate::{ffi, registry_shared};

const MAX_ROOTS: usize = 64;
const STABLE_RUN: Duration = Duration::from_secs(30);

#[derive(Default)]
struct WorkspaceService {
    state: Mutex<State>,
    changed: Condvar,
}

#[derive(Default)]
struct State {
    phase: Phase,
    failures: u32,
}

#[derive(Default)]
enum Phase {
    #[default]
    Idle,
    Starting(Arc<AtomicBool>),
    Running(Arc<LspServer>, Instant),
    Backoff(Instant),
    Closing,
    Closed,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct StartError {
    pub(crate) message: String,
    pub(crate) retry_after_ms: u64,
}

impl StartError {
    fn new(message: impl Into<String>) -> Self {
        Self {
            message: message.into(),
            retry_after_ms: 0,
        }
    }

    fn waiting(until: Instant) -> Self {
        Self {
            message: "语言服务启动退避".into(),
            retry_after_ms: remaining_ms(until),
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct WorkspaceLanguageStatus {
    state: &'static str,
    retry_after_ms: u64,
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) enum ServiceFamily {
    Default,
    Html,
    Stylesheet,
    Json,
    Markdown,
    Php,
    Emmet,
}

type ServiceKey = (ServiceFamily, String);
type Services = HashMap<ServiceKey, Arc<WorkspaceService>>;
static SERVICES: OnceLock<Mutex<Services>> = OnceLock::new();

fn services() -> MutexGuard<'static, Services> {
    SERVICES
        .get_or_init(Mutex::default)
        .lock()
        .unwrap_or_else(|error| error.into_inner())
}

fn key(root: &str, family: ServiceFamily) -> ServiceKey {
    let normalized = if cfg!(windows) {
        root.replace('\\', "/")
            .trim_end_matches('/')
            .to_ascii_lowercase()
    } else {
        root.trim_end_matches('/').to_string()
    };
    (family, normalized)
}

pub(crate) fn retire_path_diagnostics(path: &str) {
    let Ok(uri) = editor_lsp::path_to_uri(path) else {
        return;
    };
    let sessions: Vec<_> = services().values().cloned().collect();
    for service in sessions {
        let server = match &service.lock().phase {
            Phase::Running(server, _) => Some(Arc::clone(server)),
            _ => None,
        };
        if let Some(server) = server {
            server.retire_diagnostic_resource(&uri);
        }
    }
}

fn remaining_ms(until: Instant) -> u64 {
    u64::try_from(until.saturating_duration_since(Instant::now()).as_millis())
        .unwrap_or(u64::MAX)
        .max(1)
}

fn service_to_start(key: &ServiceKey) -> Result<Arc<WorkspaceService>, StartError> {
    let mut entries = services();
    if let Some(existing) = entries.get(key) {
        return Ok(Arc::clone(existing));
    }
    if entries.len() >= MAX_ROOTS {
        entries.retain(|_, service| {
            Arc::strong_count(service) > 1 || service.state.try_lock().map_or(
                true,
                |state| !matches!(state.phase, Phase::Backoff(until) if until <= Instant::now()),
            )
        });
    }
    if entries.len() >= MAX_ROOTS {
        return Err(StartError::new("语言服务工作区数量已达上限"));
    }
    let service = Arc::new(WorkspaceService::default());
    entries.insert(key.clone(), Arc::clone(&service));
    Ok(service)
}

impl State {
    fn fail(&mut self, message: String) -> StartError {
        self.failures = self.failures.saturating_add(1);
        let delay = (250u64 << (self.failures - 1).min(7)).min(30_000);
        self.phase = Phase::Backoff(Instant::now() + Duration::from_millis(delay));
        StartError {
            message,
            retry_after_ms: delay,
        }
    }
}

impl WorkspaceService {
    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|error| error.into_inner())
    }

    fn start(&self, root: &str, command: &[String]) -> Result<Arc<LspServer>, StartError> {
        let cancellation = Arc::new(AtomicBool::new(false));
        let (retired, repeated_crash) = {
            let mut state = self.lock();
            loop {
                match &state.phase {
                    Phase::Running(server, _) if server.is_alive() => {
                        return Ok(Arc::clone(server))
                    }
                    Phase::Starting(_) => {
                        state = self
                            .changed
                            .wait(state)
                            .unwrap_or_else(|error| error.into_inner());
                        continue;
                    }
                    Phase::Backoff(until) if *until > Instant::now() => {
                        return Err(StartError::waiting(*until));
                    }
                    Phase::Closing | Phase::Closed => {
                        return Err(StartError::new("语言服务工作区正在关闭"));
                    }
                    _ => {}
                }
                break;
            }
            match std::mem::replace(&mut state.phase, Phase::Starting(Arc::clone(&cancellation))) {
                Phase::Running(server, started) => {
                    if started.elapsed() >= STABLE_RUN {
                        state.failures = 0;
                    }
                    let repeated = state.failures != 0;
                    state.failures = state.failures.max(1);
                    (Some(server), repeated)
                }
                _ => (None, false),
            }
        };
        if let Some(server) = retired {
            let _ = stop_server(&server);
        }
        let result = if repeated_crash {
            Err("语言服务反复退出".to_string())
        } else {
            LspServer::spawn_cancellable(root, command, &cancellation).map(Arc::new)
        };
        let mut state = self.lock();
        let result = if cancellation.load(Ordering::Acquire) {
            drop(result);
            state.phase = Phase::Closed;
            Err(StartError::new("语言服务启动已取消"))
        } else {
            match result {
                Ok(server) => {
                    state.phase = Phase::Running(Arc::clone(&server), Instant::now());
                    Ok(server)
                }
                Err(message) => Err(state.fail(message)),
            }
        };
        self.changed.notify_all();
        result
    }

    fn close(&self) -> Result<(), String> {
        let server = {
            let mut state = self.lock();
            loop {
                match &state.phase {
                    Phase::Starting(cancelled) => cancelled.store(true, Ordering::Release),
                    Phase::Closing => {}
                    _ => break,
                }
                state = self
                    .changed
                    .wait(state)
                    .unwrap_or_else(|error| error.into_inner());
            }
            match std::mem::replace(&mut state.phase, Phase::Closing) {
                Phase::Running(server, _) => Some(server),
                _ => None,
            }
        };
        let result = server.as_ref().map_or(Ok(()), stop_server);
        self.lock().phase = Phase::Closed;
        self.changed.notify_all();
        result
    }
}

fn stop_server(server: &Arc<LspServer>) -> Result<(), String> {
    let uris = registry_shared()
        .lock()
        .unwrap_or_else(|error| error.into_inner())
        .detach_lsp_server(server);
    ffi::cancel_completions_for_server(server);
    ffi::cancel_semantic_tokens_for_server(server);
    ffi::cancel_definitions_for_server(server);
    for uri in uris {
        let _ = server.did_close(&uri);
    }
    server.shutdown()
}

/// Start or reuse the supervised service for one workspace root.
pub fn lsp_start_for_workspace(root: &str, command: &[String]) -> Result<Arc<LspServer>, String> {
    service_to_start(&key(root, ServiceFamily::Default))
        .and_then(|service| service.start(root, command))
        .map_err(|error| error.message)
}

pub(crate) fn attach_lsp_for_workspace(
    id: u64,
    root: &str,
    command: &[String],
    family: ServiceFamily,
) -> Result<bool, StartError> {
    let service = service_to_start(&key(root, family))?;
    let server = service.start(root, command)?;
    let state = service.lock();
    if !matches!(&state.phase, Phase::Running(current, _) if Arc::ptr_eq(current, &server)) {
        return Err(StartError::new("语言服务工作区正在关闭"));
    }
    let attached = registry_shared()
        .lock()
        .unwrap_or_else(|error| error.into_inner())
        .attach_lsp(id, server);
    Ok(attached)
}

pub(crate) fn attach_running_lsp_for_workspace(id: u64, root: &str, family: ServiceFamily) -> bool {
    let Some(service) = services().get(&key(root, family)).cloned() else {
        return false;
    };
    let state = service.lock();
    let Phase::Running(server, _) = &state.phase else {
        return false;
    };
    server.is_alive()
        && registry_shared()
            .lock()
            .unwrap_or_else(|error| error.into_inner())
            .attach_lsp(id, Arc::clone(server))
}

/// Close the service and remove its retry state. Other roots do not wait on
/// this tree's handshake or its bounded forced shutdown.
pub fn lsp_shutdown_for_workspace(root: &str) -> Result<bool, String> {
    shutdown_service(root, ServiceFamily::Default)
}

pub(crate) fn shutdown_service(root: &str, family: ServiceFamily) -> Result<bool, String> {
    let key = key(root, family);
    let Some(service) = services().get(&key).cloned() else {
        return Ok(false);
    };
    let result = service.close();
    let mut entries = services();
    if entries
        .get(&key)
        .is_some_and(|current| Arc::ptr_eq(current, &service))
    {
        entries.remove(&key);
    }
    result.map(|()| true)
}

pub(crate) fn lsp_workspace_status(root: &str, family: ServiceFamily) -> WorkspaceLanguageStatus {
    let service = services().get(&key(root, family)).cloned();
    let (state, retry_after_ms) =
        service
            .as_ref()
            .map_or(("idle", 0), |service| match &service.lock().phase {
                Phase::Starting(_) => ("starting", 0),
                Phase::Running(server, _) if server.is_alive() => ("ready", 0),
                Phase::Running(_, _) => ("disconnected", 0),
                Phase::Backoff(until) if *until > Instant::now() => {
                    ("backoff", remaining_ms(*until))
                }
                Phase::Closing => ("closing", 0),
                _ => ("idle", 0),
            });
    WorkspaceLanguageStatus {
        state,
        retry_after_ms,
    }
}
