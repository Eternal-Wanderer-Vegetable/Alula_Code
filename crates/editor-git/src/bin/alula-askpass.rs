#![cfg_attr(windows, windows_subsystem = "windows")]

fn main() -> std::process::ExitCode {
    if editor_git::run_helper().is_ok() {
        std::process::ExitCode::SUCCESS
    } else {
        // Neither the prompt nor any part of the response is a diagnostic.
        std::process::ExitCode::FAILURE
    }
}
