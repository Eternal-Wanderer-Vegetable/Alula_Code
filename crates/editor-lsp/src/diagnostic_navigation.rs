use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::ops::Bound::{self, Included, Unbounded};
use std::sync::Mutex;

use serde::{Deserialize, Serialize};

use super::{normalize_uri, Diagnostic, DiagnosticCache, LspServer};

/// A workspace marker owner backed by a protocol other than LSP.
pub struct WorkspaceMarkerSource(Mutex<DiagnosticCache>);

pub type WorkspaceMarkerPublication = (String, Option<i64>, Vec<Diagnostic>);

impl Default for WorkspaceMarkerSource {
    fn default() -> Self {
        Self(Mutex::new(DiagnosticCache::new()))
    }
}

impl WorkspaceMarkerSource {
    pub fn replace(
        &self,
        publications: Vec<WorkspaceMarkerPublication>,
    ) -> Result<(), &'static str> {
        let mut cache = self.0.lock().map_err(|_| "marker cache unavailable")?;
        cache.disconnect();
        for (uri, version, diagnostics) in publications {
            cache.publish(normalize_uri(&uri), version, diagnostics);
        }
        Ok(())
    }

    pub fn publish(&self, uri: &str, diagnostics: Vec<Diagnostic>) {
        if let Ok(mut cache) = self.0.lock() {
            let uri = normalize_uri(uri);
            if diagnostics.is_empty() {
                cache.discard(&uri);
            } else {
                cache.publish(uri, None, diagnostics);
            }
        }
    }

    pub fn clear(&self) {
        if let Ok(mut cache) = self.0.lock() {
            if !cache.by_uri.is_empty() {
                cache.disconnect();
            }
        }
    }

    pub fn discard(&self, uri: &str) {
        if let Ok(mut cache) = self.0.lock() {
            cache.discard(&normalize_uri(uri));
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceDiagnosticCandidate {
    pub uri: String,
    pub wrapped: bool,
    pub diagnostic: Diagnostic,
    pub unopened_total: usize,
    pub unopened_before_file: usize,
    pub file_total: usize,
}

type DiagnosticOrder = (u32, (u64, u64), (u64, u64));

fn navigable_diagnostics(
    diagnostics: &[Diagnostic],
) -> impl Iterator<Item = (DiagnosticOrder, &Diagnostic)> {
    let mut seen = HashSet::new();
    diagnostics.iter().filter_map(move |diagnostic| {
        let end = (diagnostic.end_line?, diagnostic.end_character?);
        let start = (diagnostic.line, diagnostic.character);
        if !(1..=3).contains(&diagnostic.severity) || end < start {
            return None;
        }
        let order = (diagnostic.severity, start, end);
        // Match the workbench's marker identity when a provider repeats a row.
        seen.insert((
            order,
            diagnostic.message.as_str(),
            diagnostic.source.as_deref(),
            diagnostic.code.as_ref(),
        ))
        .then_some((order, diagnostic))
    })
}

impl LspServer {
    /// Read one diagnostic and counts for navigable markers outside open files.
    /// The cached provider version, including its absence, is returned verbatim.
    pub fn next_unopened_diagnostic(
        &self,
        cursor_uri: Option<&str>,
        open_uris: &[String],
        forward: bool,
    ) -> Option<WorkspaceDiagnosticCandidate> {
        Self::next_workspace_diagnostic(&[self], cursor_uri, open_uris, forward)
    }

    pub fn next_workspace_diagnostic(
        servers: &[&LspServer],
        cursor_uri: Option<&str>,
        open_uris: &[String],
        forward: bool,
    ) -> Option<WorkspaceDiagnosticCandidate> {
        Self::next_workspace_marker(servers, &[], cursor_uri, open_uris, forward)
    }

    pub fn next_workspace_marker(
        servers: &[&LspServer],
        sources: &[&WorkspaceMarkerSource],
        cursor_uri: Option<&str>,
        open_uris: &[String],
        forward: bool,
    ) -> Option<WorkspaceDiagnosticCandidate> {
        with_diagnostic_caches(servers, sources, |caches| {
            next_diagnostic(caches, cursor_uri, open_uris, forward)
        })
        .ok()
        .flatten()
    }
}

fn next_diagnostic(
    caches: &[&DiagnosticCache],
    cursor_uri: Option<&str>,
    open_uris: &[String],
    forward: bool,
) -> Option<WorkspaceDiagnosticCandidate> {
    let cursor = cursor_uri.map(normalize_uri);
    let excluded = open_uris
        .iter()
        .map(|uri| normalize_uri(uri))
        .collect::<HashSet<_>>();
    let is_unopened_file = |uri: &str| uri.starts_with("file://") && !excluded.contains(uri);
    let mut unopened_total = 0;
    let (wrapped, uri, file_total, diagnostic) = diagnostic_resources(caches, Unbounded)
        .filter(|uri| is_unopened_file(uri))
        .filter_map(|uri| {
            let mut file_total = 0;
            let diagnostic = diagnostics_for_uri(caches, uri)
                .inspect(|_| file_total += 1)
                .min_by(|left, right| {
                    let order = |item: &Diagnostic| {
                        (
                            item.severity,
                            item.line,
                            item.character,
                            item.end_line,
                            item.end_character,
                        )
                    };
                    if forward {
                        order(left).cmp(&order(right))
                    } else {
                        order(right).cmp(&order(left))
                    }
                })?;
            unopened_total += file_total;
            let wrapped = cursor.as_deref().is_some_and(|cursor| {
                if forward {
                    uri <= cursor
                } else {
                    uri >= cursor
                }
            });
            Some((wrapped, uri, file_total, diagnostic))
        })
        .min_by(|a, b| {
            a.0.cmp(&b.0)
                .then_with(|| if forward { a.1.cmp(b.1) } else { b.1.cmp(a.1) })
        })?;
    let unopened_before_file = diagnostic_resources(caches, Unbounded)
        .take_while(|other| *other < uri)
        .filter(|other| is_unopened_file(other))
        .map(|other| diagnostics_for_uri(caches, other).count())
        .sum();
    Some(WorkspaceDiagnosticCandidate {
        uri: uri.to_owned(),
        wrapped,
        diagnostic: diagnostic.clone(),
        unopened_total,
        unopened_before_file,
        file_total,
    })
}

const MAX_DIAGNOSTIC_PAGE_ROWS: usize = 256;
const DIAGNOSTIC_PAGE_TEXT_BUDGET: usize = 512 * 1024;
const MAX_OPEN_DIAGNOSTIC_ROWS: usize = 4096;
const OPEN_DIAGNOSTIC_TEXT_BUDGET: usize = 4 * 1024 * 1024;

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceDiagnosticPageRequest {
    pub open_uris: Vec<String>,
    #[serde(default)]
    pub open_versions: BTreeMap<String, i64>,
    pub limit: usize,
    pub cursor: Option<WorkspaceDiagnosticCursor>,
    pub known_snapshot: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceDiagnosticCursor {
    pub snapshot: String,
    pub uri: String,
    pub marker_index: usize,
}

#[derive(Debug, Default, Serialize)]
pub struct WorkspaceDiagnosticCounts {
    pub errors: usize,
    pub warnings: usize,
    pub infos: usize,
}

impl WorkspaceDiagnosticCounts {
    fn record(&mut self, severity: u32) {
        match severity {
            1 => self.errors += 1,
            2 => self.warnings += 1,
            3 => self.infos += 1,
            _ => {}
        }
    }
}

#[derive(Debug, Serialize)]
pub struct WorkspaceDiagnosticEntry {
    pub uri: String,
    pub diagnostic: Diagnostic,
}

#[derive(Debug, Serialize)]
#[serde(
    tag = "status",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum WorkspaceDiagnosticPage {
    Page {
        snapshot: String,
        items: Vec<WorkspaceDiagnosticEntry>,
        #[serde(skip_serializing_if = "Vec::is_empty")]
        open_items: Vec<WorkspaceDiagnosticEntry>,
        #[serde(skip_serializing_if = "Option::is_none")]
        open_counts: Option<WorkspaceDiagnosticCounts>,
        next_cursor: Option<WorkspaceDiagnosticCursor>,
        #[serde(skip_serializing_if = "Option::is_none")]
        counts: Option<WorkspaceDiagnosticCounts>,
    },
    Unchanged {
        snapshot: String,
    },
    Stale {
        snapshot: String,
    },
}

impl LspServer {
    /// Read unopened diagnostics under one immutable cache revision and URI scope.
    /// The initial page carries workspace counts. Continuations preserve the
    /// provider's original document version and order within each resource.
    pub fn unopened_diagnostics_page(
        &self,
        request: WorkspaceDiagnosticPageRequest,
    ) -> Result<WorkspaceDiagnosticPage, &'static str> {
        Self::workspace_diagnostics_page(&[self], request)
    }

    pub fn workspace_diagnostics_page(
        servers: &[&LspServer],
        request: WorkspaceDiagnosticPageRequest,
    ) -> Result<WorkspaceDiagnosticPage, &'static str> {
        Self::workspace_markers_page(servers, &[], request)
    }

    pub fn workspace_markers_page(
        servers: &[&LspServer],
        sources: &[&WorkspaceMarkerSource],
        request: WorkspaceDiagnosticPageRequest,
    ) -> Result<WorkspaceDiagnosticPage, &'static str> {
        with_diagnostic_caches(servers, sources, |caches| read_page(caches, request))?
    }

    /// A resource move retires this provider's old URI until it is reopened.
    pub fn retire_diagnostic_resource(&self, uri: &str) {
        if let Ok(mut cache) = self.shared.diagnostics.lock() {
            cache.retire(normalize_uri(uri));
        }
    }
}

fn with_diagnostic_caches<T>(
    servers: &[&LspServer],
    sources: &[&WorkspaceMarkerSource],
    read: impl FnOnce(&[&DiagnosticCache]) -> T,
) -> Result<T, &'static str> {
    let mut leases: Vec<_> = servers
        .iter()
        .map(|server| &server.shared.diagnostics)
        .chain(sources.iter().map(|source| &source.0))
        .collect();
    leases.sort_unstable_by_key(|cache| std::ptr::from_ref(*cache));
    leases.dedup_by(|left, right| std::ptr::eq(*left, *right));
    let locks = leases
        .iter()
        .map(|cache| cache.lock().map_err(|_| "diagnostic cache unavailable"))
        .collect::<Result<Vec<_>, _>>()?;
    let mut caches: Vec<_> = locks.iter().map(|cache| &**cache).collect();
    caches.sort_unstable_by_key(|cache| cache.owner);
    Ok(read(&caches))
}

fn diagnostics_for_uri<'a>(
    caches: &'a [&DiagnosticCache],
    uri: &'a str,
) -> impl Iterator<Item = &'a Diagnostic> {
    caches
        .iter()
        .filter_map(move |cache| cache.by_uri.get(uri))
        .flat_map(|diagnostics| {
            navigable_diagnostics(diagnostics).map(|(_, diagnostic)| diagnostic)
        })
}

// Walk ordered URI keys from each owner without building a combined index.
fn diagnostic_resources<'a>(
    caches: &'a [&DiagnosticCache],
    start: Bound<&'a str>,
) -> impl Iterator<Item = &'a str> {
    let mut streams: Vec<_> = caches
        .iter()
        .map(|cache| {
            cache
                .by_uri
                .range::<str, _>((start, Unbounded))
                .map(|(uri, _)| uri.as_str())
                .peekable()
        })
        .collect();
    std::iter::from_fn(move || {
        let uri = streams
            .iter_mut()
            .filter_map(|stream| stream.peek().copied())
            .min()?;
        for stream in &mut streams {
            if stream.peek() == Some(&uri) {
                stream.next();
            }
        }
        Some(uri)
    })
}

fn read_page(
    caches: &[&DiagnosticCache],
    request: WorkspaceDiagnosticPageRequest,
) -> Result<WorkspaceDiagnosticPage, &'static str> {
    if !(1..=MAX_DIAGNOSTIC_PAGE_ROWS).contains(&request.limit) {
        return Err("diagnostic page limit must be between 1 and 256");
    }
    if request.cursor.is_some() && request.known_snapshot.is_some() {
        return Err("use a cursor or a known snapshot");
    }

    let excluded = request
        .open_uris
        .iter()
        .map(|uri| normalize_uri(uri))
        .collect::<BTreeSet<_>>();
    let open_versions = request
        .open_versions
        .iter()
        .map(|(uri, version)| (normalize_uri(uri), *version))
        .collect::<BTreeMap<_, _>>();
    let mut hash = DefaultHasher::new();
    excluded.hash(&mut hash);
    open_versions.hash(&mut hash);
    for cache in caches {
        cache.revision.hash(&mut hash);
    }
    let snapshot = format!("{:016x}", hash.finish());
    let is_unopened = |uri: &str| uri.starts_with("file://") && !excluded.contains(uri);
    if request.known_snapshot.as_deref() == Some(snapshot.as_str()) {
        return Ok(WorkspaceDiagnosticPage::Unchanged { snapshot });
    }
    let cursor = request.cursor.as_ref();
    let start = if let Some(cursor) = cursor {
        if cursor.snapshot != snapshot {
            return Ok(WorkspaceDiagnosticPage::Stale { snapshot });
        }
        let found = is_unopened(&cursor.uri)
            && diagnostics_for_uri(caches, &cursor.uri)
                .nth(cursor.marker_index)
                .is_some();
        if !found {
            return Err("invalid diagnostic page cursor");
        }
        Included(cursor.uri.as_str())
    } else {
        Unbounded
    };

    let counts = cursor.is_none().then(|| {
        let mut counts = WorkspaceDiagnosticCounts::default();
        for (uri, diagnostics) in caches.iter().flat_map(|cache| &cache.by_uri) {
            if !is_unopened(uri) {
                continue;
            }
            for (_, diagnostic) in navigable_diagnostics(diagnostics) {
                counts.record(diagnostic.severity);
            }
        }
        counts
    });
    let mut open_items = Vec::new();
    let open_counts = cursor.is_none().then(|| {
        let mut counts = WorkspaceDiagnosticCounts::default();
        let mut bytes = 0;
        for (uri, version) in open_versions {
            for diagnostic in caches
                .iter()
                .filter_map(|cache| cache.by_uri.get(&uri))
                .flatten()
                .filter(|diagnostic| {
                    diagnostic
                        .document_version
                        .is_none_or(|known| known == version)
                })
            {
                counts.record(diagnostic.severity);
                if open_items.len() < MAX_OPEN_DIAGNOSTIC_ROWS {
                    let size = uri.len() + diagnostic.payload_bytes();
                    if open_items.is_empty() || bytes + size <= OPEN_DIAGNOSTIC_TEXT_BUDGET {
                        open_items.push(WorkspaceDiagnosticEntry {
                            uri: uri.clone(),
                            diagnostic: diagnostic.clone(),
                        });
                        bytes += size;
                    }
                }
            }
        }
        counts
    });
    let mut items = Vec::new();
    let mut text_bytes = 0usize;
    let mut last_entry = None;
    let mut has_more = false;
    'files: for uri in diagnostic_resources(caches, start) {
        if !is_unopened(uri) {
            continue;
        }
        let skip = cursor
            .filter(|cursor| cursor.uri == uri)
            .map_or(0, |cursor| cursor.marker_index + 1);
        for (index, diagnostic) in diagnostics_for_uri(caches, uri).enumerate().skip(skip) {
            let entry_bytes = uri.len() + diagnostic.payload_bytes();
            let next_bytes = text_bytes.saturating_add(entry_bytes);
            // Keep a large diagnostic intact and give it its own page.
            if items.len() == request.limit
                || (!items.is_empty() && next_bytes > DIAGNOSTIC_PAGE_TEXT_BUDGET)
            {
                has_more = true;
                break 'files;
            }
            items.push(WorkspaceDiagnosticEntry {
                uri: uri.to_owned(),
                diagnostic: diagnostic.clone(),
            });
            text_bytes = next_bytes;
            last_entry = Some((uri, index));
        }
    }
    let next_cursor =
        last_entry
            .filter(|_| has_more)
            .map(|(uri, marker_index)| WorkspaceDiagnosticCursor {
                snapshot: snapshot.clone(),
                uri: uri.to_owned(),
                marker_index,
            });
    Ok(WorkspaceDiagnosticPage::Page {
        snapshot,
        items,
        open_items,
        open_counts,
        next_cursor,
        counts,
    })
}

#[cfg(test)]
mod page_tests {
    use super::*;
    use crate::DiagnosticCode;

    fn diagnostic(message: String) -> Diagnostic {
        Diagnostic {
            owner: None,
            severity: 1,
            line: 0,
            character: 3,
            end_line: Some(0),
            end_character: Some(9),
            document_version: None,
            workspace_config: None,
            action_data: None,
            message,
            source: Some("rustc".to_owned()),
            code: Some(DiagnosticCode::Text("E0308".to_owned())),
            tags: Vec::new(),
            related_information: Vec::new(),
        }
    }

    fn request(cursor: Option<WorkspaceDiagnosticCursor>) -> WorkspaceDiagnosticPageRequest {
        WorkspaceDiagnosticPageRequest {
            open_uris: Vec::new(),
            open_versions: BTreeMap::new(),
            limit: MAX_DIAGNOSTIC_PAGE_ROWS,
            cursor,
            known_snapshot: None,
        }
    }

    #[test]
    fn closing_a_document_rejects_a_late_version_without_discarding_current_markers() {
        let mut cache = DiagnosticCache::new();
        let uri = "file:///fixture/closed.rs";
        let mut marker = diagnostic("marker".to_owned());
        marker.document_version = Some(1);
        cache.publish(uri.to_owned(), Some(1), vec![marker.clone()]);
        cache.close(uri, 2);
        assert!(cache.by_uri.is_empty());
        assert_eq!(cache.retained_bytes, 0);

        cache.publish(uri.to_owned(), Some(1), vec![marker.clone()]);
        assert!(cache.by_uri.is_empty());
        marker.document_version = Some(2);
        cache.publish(uri.to_owned(), Some(2), vec![marker]);
        cache.close(uri, 2);
        assert_eq!(cache.by_uri[uri].len(), 1);
        cache.disconnect();
        assert!(cache.by_uri.is_empty());
        assert_eq!(cache.retained_bytes, 0);
    }

    #[test]
    fn pages_keep_large_diagnostics_intact_and_expire_on_cache_change() {
        let mut cache = DiagnosticCache::new();
        let uri = "file:///fixture/😀/same.rs";
        let mut large = diagnostic("x".repeat(DIAGNOSTIC_PAGE_TEXT_BUDGET + 1));
        large.owner = Some(cache.owner);
        let mut small = diagnostic("next marker".to_owned());
        small.owner = Some(cache.owner);
        cache.publish(uri.to_owned(), None, vec![large.clone(), small.clone()]);
        let revision = cache.revision;
        cache.publish(uri.to_owned(), None, vec![large.clone(), small.clone()]);
        assert_eq!(cache.revision, revision);
        let WorkspaceDiagnosticPage::Page {
            items,
            next_cursor: Some(cursor),
            counts: Some(counts),
            ..
        } = read_page(&[&cache], request(None)).unwrap()
        else {
            panic!("expected the first page");
        };
        assert_eq!(counts.errors, 2);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].diagnostic, large);
        let WorkspaceDiagnosticPage::Page {
            items,
            next_cursor: None,
            counts: None,
            ..
        } = read_page(&[&cache], request(Some(cursor.clone()))).unwrap()
        else {
            panic!("expected the final page");
        };
        assert_eq!(items[0].diagnostic, small);
        cache.discard(uri);
        assert!(matches!(
            read_page(&[&cache], request(Some(cursor.clone()))).unwrap(),
            WorkspaceDiagnosticPage::Stale { .. },
        ));
        assert!(matches!(
            read_page(&[&DiagnosticCache::new()], request(Some(cursor))).unwrap(),
            WorkspaceDiagnosticPage::Stale { .. },
        ));
    }
}
