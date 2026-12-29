# Contributing to Alula Code

Bug reports, feature proposals, documentation corrections, and code changes are
welcome. Please follow the project's [Code of Conduct](CODE_OF_CONDUCT.md).
Use the private reporting channel for suspected vulnerabilities.
[Security policy](SECURITY.md).

## Open an issue

Search existing issues and pull requests first. If you find an existing report,
add any new reproduction details there. For a new issue, choose the form that
matches your report. Discuss large changes in an issue before starting work.
[Issue chooser](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/new/choose).

## Set up and validate your change

Follow the setup instructions for your operating system. From the repository
root, build the Rust shared library before starting Flutter or running tests
that use the core. Use `bash scripts/build_core.sh` on Linux or macOS and
`.\scripts\build_core.ps1` in Windows PowerShell. [Run from source](README.md#run-from-source).

Use `app/` for Flutter workbench and Dart FFI changes. Keep the Rust editor core
in `crates/` free of GUI dependencies. Offsets and lengths crossing the FFI use
UTF-16 code units. For ABI changes, update both sides and the version handshake
together. Cover emoji surrogate pairs, CRLF, and BOM when changing the protocol
or text diff behavior.

For code changes, run the checks below from the repository root. `bash init.sh`
runs Rust workspace tests and Clippy, builds the core, then runs Flutter tests.
On Windows, use Git Bash for `init.sh` or run the individual checks in
PowerShell with the Windows build script. [Repository checks](AGENTS.md).

```bash
cargo fmt --check
bash init.sh
(cd app && flutter analyze)
```

For documentation changes, check the rendered Markdown and follow the links
you added or changed.

## Open a pull request

Create a branch from `main` and keep the PR focused on one change. Write commit
subjects and bodies in English. Keep [AGENTS.md](AGENTS.md) and
[CLAUDE.md](CLAUDE.md) identical when updating project instructions. Link the
related issue when there is one. Describe the user-visible result and record
the commands you ran, their outcomes, and any platform coverage gaps. Include
screenshots or a short capture when they help reviewers assess a UI change.
For performance changes, include measurements against the relevant baseline.
