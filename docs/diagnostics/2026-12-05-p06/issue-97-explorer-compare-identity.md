# Issue #97 — Explorer Compare identity revalidation

Date: 2026-12-05
Scope: P06 / FS-08, comparing the selected Explorer resource with the next target.

## Result

`_selectExplorerFileForCompare` now clears an existing compare source as soon as a new select action is invoked. If the new target is unreadable (for example, a binary file), the failed attempt no longer leaves the previous source active in the context menu. This matches Code-OSS's replacement behavior for the pending compare resource.

The regression fixture uses two roots with same-name `same.rs` files, different contents, and a read-only original. It verifies the diff panes resolve the exact paths and contents, then attempts to reselect a binary file and checks that Compare with Selected is no longer offered for the other resource. The shared FS-08 fixture and pinned desktop script also cover Select for Compare + Compare with Selected and Compare Selected for same-name files.

## Evidence

- `E:\flutter\bin\flutter.bat test --no-pub test/workbench_explorer_compare_test.dart`: 14 passed.
- `E:\flutter\bin\flutter.bat test --no-pub test/parity_fs_08_path_actions_test.dart`: 2 passed.
- `python tools/vscode-parity/parity-fs-08.py E:\_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`: all five checks passed, including both compare flows and path operations.
- `E:\flutter\bin\flutter.bat analyze --no-pub`: no issues found.
- `cargo fmt --check`: passed.
- `cargo clippy --workspace --all-targets -- -D warnings`: passed.
- `cargo test --workspace`: passed during the repository fast baseline.
- `scripts/build_core.ps1`: built the Windows core; ABI 60 FFI probe passed.
- Full `E:\flutter\bin\flutter.bat test --no-pub`: 2,371 passed, 6 skipped, 11 failed. Failures include LSP/FFI tests whose expected fixture executables are absent from `target\debug` (for example, `async_completion_fake_lsp.exe`); this does not overlap Explorer Compare. Treat the full repository Flutter gate as not green.

## Reference and coverage boundary

Reference checkout: Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`, Windows desktop. It verifies exact resource identity and diff ordering for same-name paths, including a read-only original. Local widget tests cover the binary reselect failure. macOS/Linux native desktop parity and disappeared-file dialog/cancellation behavior were not exercised by this issue slice.

Reference scripts: `tools/vscode-parity/parity-fs-08.py`; shared data: `tools/vscode-parity/fixtures/fs-08/path-actions.json`.
