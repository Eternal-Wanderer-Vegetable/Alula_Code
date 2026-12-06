# Issue #98: Timeline view and provider paging

## Scope

P06 FS-17 / feat-591 adds a collapsible Timeline section to Explorer and a reusable provider-driven view model. Providers load independently with their own cursor, errors and retry state. The view merges entries by descending timestamp with deterministic provider and item ordering, supports per-provider filtering, refresh, selection, paging, empty states and resource switches. A new resource or refresh generation discards stale replies. Each provider retains at most 500 entries by default; reaching the cap is shown in the view.

This issue provides the Timeline host and deterministic provider fixture. Git history and Local History integrations remain their separately tracked follow-up slices.

## Reference

The pinned Code-OSS reference is commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`. Its [`TimelinePane`](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/timeline/browser/timelinePane.ts) manages independent sources, merge, refresh and per-source paging. The [Git timeline provider](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/timelineProvider.ts) accepts a page limit and returns a cursor.

## Implementation

- `app/lib/workbench/timeline_view.dart`: provider contract, per-source state, stale-response guards, bounded cache, merge and Timeline UI.
- `app/lib/workbench/workbench_page.dart`: mounts Timeline below the Explorer tree for the active resource.
- `app/test/timeline_view_test.dart`: deterministic providers cover independent paging, stale resource replies, refresh ordering and selection, source filters, bounded retention and rendered actions.

## Validation

Validated in the isolated `codex/issue-98-timeline` worktree on WSL2 Linux against `origin/main` `9c827d309ff1aeeee5902dc41a7699160068cf6c`.

- `flutter test --no-pub test/timeline_view_test.dart`: 6 passed.
- `flutter analyze --no-pub`: no issues.
- Full `bash init.sh`: Rust formatting, workspace tests, clippy, Linux core build, Flutter analysis and full Flutter suite passed; Flutter reported 2,390 passed and 4 skipped.
- Existing `activity_bar_focus_test.dart` regression passed alongside the Timeline tests.
- Draft [PR #147](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/147) closes Issue #98. Exact-head `b6502b728665c67940ac9b879f1fa6606d4e6805` passed all hosted checks in [CI run 47544891692](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47544891692): Flutter analyze/test and four shards, Windows/Linux Rust, Flutter native test dependencies and Repository Harness Validation.

Native Windows/macOS GUI behavior and concrete Git/Local History providers are outside this slice and are not claimed as validated here.
