use crate::typescript_services::TsWorkspace;
use editor_lsp::{path_to_uri, Diagnostic, DiagnosticCode, WorkspaceMarkerPublication};
use editor_tsserver::RequestState;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Component, Path};
use std::time::{Duration, Instant};

const MAX_FILES: usize = 128;
const MAX_PROJECT_PROBES: usize = 64;
const MAX_MARKERS: usize = 4096;
const MAX_TEXT_BYTES: usize = 1024 * 1024;
const BATCH_TIMEOUT: Duration = Duration::from_secs(8);
const STYLE_CHECK_CODES: [i64; 8] = [6133, 6138, 6192, 6196, 7027, 7028, 7029, 7030];

#[derive(Clone, Copy, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Validation {
    enabled: bool,
    suggestions: bool,
}

#[derive(Deserialize)]
struct Languages {
    javascript: Validation,
    javascriptreact: Validation,
    typescript: Validation,
    typescriptreact: Validation,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct DiagnosticRequest {
    pub(crate) generation: u64,
    pub(crate) epoch: u64,
    project: bool,
    style_warnings: bool,
    open_documents: BTreeMap<u64, Validation>,
    languages: Languages,
}

struct Source {
    path: String,
    version: Option<i64>,
    validation: Validation,
}

pub(crate) fn collect(
    workspace: &TsWorkspace,
    request: &DiagnosticRequest,
    documents: Vec<(u64, String, u64)>,
) -> Result<Vec<WorkspaceMarkerPublication>, String> {
    let collector = Collector {
        workspace,
        epoch: request.epoch,
        deadline: Instant::now() + BATCH_TIMEOUT,
    };
    let mut sources = BTreeMap::new();
    let mut anchors = Vec::new();
    for (id, path, version) in documents {
        let validation = request.open_documents.get(&id).copied().unwrap_or_default();
        if validation.enabled {
            anchors.push(path.clone());
        }
        sources.insert(
            path_key(&path),
            Source {
                path,
                version: i64::try_from(version).ok(),
                validation,
            },
        );
    }

    let mut configs = BTreeSet::new();
    let mut covered_projects = BTreeSet::new();
    for anchor in anchors.iter().take(MAX_PROJECT_PROBES) {
        let project = collector.query(
            "projectInfo",
            json!({"file":anchor, "needFileNameList":false}),
        )?;
        let project_name = project["configFileName"].as_str();
        if let Some(config) = project_name {
            if within_root(config, &workspace.root)
                && Path::new(config).is_file()
                && config_validation(config, &request.languages).enabled
            {
                configs.insert(config.to_owned());
            }
        }
        if request.project
            && project_name.is_some_and(|name| covered_projects.insert(path_key(name)))
        {
            let project = collector.query(
                "projectInfo",
                json!({"file":anchor, "needFileNameList":true}),
            )?;
            for path in project["fileNames"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
            {
                if sources.len() >= MAX_FILES || !within_root(path, &workspace.root) {
                    continue;
                }
                let key = path_key(path);
                if key.contains("/node_modules/") {
                    continue;
                }
                let validation = file_validation(path, &request.languages);
                if validation.enabled {
                    sources.entry(key).or_insert_with(|| Source {
                        path: path.to_owned(),
                        version: None,
                        validation,
                    });
                }
            }
        }
    }

    let mut publications = Vec::new();
    let mut budget = MarkerBudget::default();
    for config in configs {
        let results = [
            collector.query(
                "semanticDiagnosticsSync",
                json!({"file":config,"projectFileName":config,"includeLinePosition":true}),
            )?,
            collector.query(
                "compilerOptionsDiagnostics-full",
                json!({"projectFileName":config}),
            )?,
        ];
        add_publication(
            &mut publications,
            &mut budget,
            &config,
            None,
            results,
            true,
            request.style_warnings,
        );
    }
    for source in sources
        .into_values()
        .filter(|source| source.validation.enabled)
    {
        if budget.spent() {
            break;
        }
        let args = json!({"file":source.path,"includeLinePosition":true});
        let mut reports = vec![
            collector.query("syntacticDiagnosticsSync", args.clone())?,
            collector.query("semanticDiagnosticsSync", args.clone())?,
        ];
        if source.validation.suggestions {
            reports.push(collector.query("suggestionDiagnosticsSync", args)?);
        }
        add_publication(
            &mut publications,
            &mut budget,
            &source.path,
            source.version,
            reports,
            false,
            request.style_warnings,
        );
    }
    Ok(publications)
}

struct Collector<'a> {
    workspace: &'a TsWorkspace,
    epoch: u64,
    deadline: Instant,
}

impl Collector<'_> {
    fn query(&self, command: &str, args: Value) -> Result<Value, String> {
        if !self.workspace.diagnostic_ticket_is_current(self.epoch) {
            return Err("TypeScript diagnostics were superseded".into());
        }
        let server = &self.workspace.server;
        let seq = server.request(command, args, None)?;
        while Instant::now() < self.deadline
            && self.workspace.diagnostic_ticket_is_current(self.epoch)
        {
            match server.poll(seq, None) {
                RequestState::Pending => std::thread::sleep(Duration::from_millis(12)),
                RequestState::Completed { response } if response["success"] == true => {
                    return Ok(response["body"].clone());
                }
                RequestState::Completed { .. } => return Ok(Value::Null),
                _ => return Err("TypeScript diagnostics request ended before a reply".into()),
            }
        }
        let _ = server.cancel(seq, None);
        Err("TypeScript diagnostics expired or were superseded".into())
    }
}

#[derive(Default)]
struct MarkerBudget {
    rows: usize,
    bytes: usize,
}

impl MarkerBudget {
    fn spent(&self) -> bool {
        self.rows >= MAX_MARKERS || self.bytes >= MAX_TEXT_BYTES
    }
}

fn add_publication(
    publications: &mut Vec<WorkspaceMarkerPublication>,
    budget: &mut MarkerBudget,
    path: &str,
    version: Option<i64>,
    results: impl IntoIterator<Item = Value>,
    configuration: bool,
    style_warnings: bool,
) {
    let Ok(uri) = marker_uri(path) else {
        return;
    };
    let mut rows = Vec::new();
    for response in results {
        let Value::Array(values) = response else {
            continue;
        };
        for item in &values {
            let Some(marker) = marker(item, version, configuration, style_warnings) else {
                continue;
            };
            if rows.contains(&marker) {
                continue;
            }
            let bytes = uri.len() + marker.message.len();
            if budget.spent() || budget.bytes + bytes > MAX_TEXT_BYTES {
                break;
            }
            budget.rows += 1;
            budget.bytes += bytes;
            rows.push(marker);
        }
    }
    if !rows.is_empty() {
        publications.push((uri, version, rows));
    }
}

fn marker(
    item: &Value,
    version: Option<i64>,
    configuration: bool,
    style_warnings: bool,
) -> Option<Diagnostic> {
    let message = item["message"].as_str()?;
    let coordinates = |position: &Value| {
        Some((
            position["line"].as_u64()?.checked_sub(1)?,
            position["offset"].as_u64()?.checked_sub(1)?,
        ))
    };
    let (start, end) = match (
        coordinates(&item["startLocation"]),
        coordinates(&item["endLocation"]),
    ) {
        (Some(start), Some(end)) if start <= end => (start, end),
        _ if configuration => ((0, 0), (0, 1)),
        _ => return None,
    };
    let code = item["code"].as_i64();
    let severity = match item["category"].as_str()? {
        "suggestion" | "message" => 3,
        "warning" => 2,
        "error" if style_warnings && code.is_some_and(|code| STYLE_CHECK_CODES.contains(&code)) => {
            2
        }
        _ => 1,
    };
    let mut marker = Diagnostic::workspace_marker(severity, start, end, message.to_owned());
    marker.document_version = version;
    marker.workspace_config = configuration.then_some(true);
    marker.source = Some("ts".to_owned());
    marker.code = code.map(DiagnosticCode::Integer);
    if item["reportsUnnecessary"] == true {
        marker.tags.push(1);
    }
    if item["reportsDeprecated"] == true {
        marker.tags.push(2);
    }
    Some(marker)
}

fn path_key(path: &str) -> String {
    if cfg!(windows) {
        path.replace('\\', "/").to_lowercase()
    } else {
        path.to_owned()
    }
}

pub(crate) fn marker_uri(path: &str) -> Result<String, String> {
    path_to_uri(&path_key(path))
}

pub(crate) fn within_root(path: &str, root: &str) -> bool {
    let candidate = Path::new(path);
    candidate.is_absolute()
        && !candidate
            .components()
            .any(|part| part == Component::ParentDir)
        && path_key(path)
            .strip_prefix(path_key(root).trim_end_matches('/'))
            .is_some_and(|rest| rest.starts_with('/'))
}

fn config_validation(path: &str, languages: &Languages) -> Validation {
    if Path::new(path)
        .file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| name.starts_with("jsconfig"))
    {
        languages.javascript
    } else {
        languages.typescript
    }
}

fn file_validation(path: &str, languages: &Languages) -> Validation {
    match Path::new(path)
        .extension()
        .and_then(|ext| ext.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase()
        .as_str()
    {
        "js" | "mjs" | "cjs" => languages.javascript,
        "jsx" => languages.javascriptreact,
        "ts" | "mts" | "cts" => languages.typescript,
        "tsx" => languages.typescriptreact,
        _ => Validation::default(),
    }
}
