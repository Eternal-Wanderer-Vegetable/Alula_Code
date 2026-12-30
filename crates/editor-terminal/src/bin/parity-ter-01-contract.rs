//! Run directly in a terminal. Type text, :size, or :exit N (0..=255).
use std::io::{self, BufRead, IsTerminal, Read, Write};
use std::process::ExitCode;

#[cfg(windows)]
fn dimensions() -> Option<(u16, u16)> {
    use windows_sys::Win32::System::Console::{
        GetConsoleScreenBufferInfo, GetStdHandle, CONSOLE_SCREEN_BUFFER_INFO, STD_OUTPUT_HANDLE,
    };
    let mut info = CONSOLE_SCREEN_BUFFER_INFO::default();
    // SAFETY: the console owns the borrowed standard handle. This API writes
    // one structure and returns zero for a redirected or unavailable handle.
    if unsafe { GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &mut info) } == 0 {
        return None;
    }
    let rect = info.srWindow;
    Some((
        (rect.Right - rect.Left + 1) as u16,
        (rect.Bottom - rect.Top + 1) as u16,
    ))
}

#[cfg(unix)]
fn dimensions() -> Option<(u16, u16)> {
    let mut size = std::mem::MaybeUninit::<libc::winsize>::uninit();
    // SAFETY: TIOCGWINSZ initializes the supplied winsize on success.
    unsafe {
        if libc::ioctl(libc::STDOUT_FILENO, libc::TIOCGWINSZ, size.as_mut_ptr()) != 0 {
            return None;
        }
        let size = size.assume_init();
        Some((size.ws_col, size.ws_row))
    }
}

fn size(out: &mut impl Write) -> io::Result<()> {
    match dimensions() {
        Some((cols, rows)) => writeln!(out, "cols={cols} rows={rows}"),
        None => writeln!(out, "size=unavailable"),
    }
}

fn main() -> io::Result<ExitCode> {
    let mut input = io::stdin().lock();
    // A launcher such as Git Bash can pass down an ignore-Ctrl+C flag.
    // Only the interactive fixture opts back in, never the host process.
    #[cfg(windows)]
    if input.is_terminal() {
        // SAFETY: NULL restores default handling without installing a callback.
        if unsafe { windows_sys::Win32::System::Console::SetConsoleCtrlHandler(None, 0) } == 0 {
            return Err(io::Error::last_os_error());
        }
    }
    let mut out = io::stdout().lock();
    writeln!(
        out,
        "tty stdin={} stdout={} stderr={}",
        input.is_terminal(),
        out.is_terminal(),
        io::stderr().is_terminal()
    )?;
    writeln!(out, "cwd={}", std::env::current_dir()?.display())?;
    writeln!(
        out,
        "sentinel={}",
        std::env::var("ALULA_TER_SENTINEL").unwrap_or_default()
    )?;
    size(&mut out)?;
    let mut line = Vec::new();
    let code = loop {
        out.flush()?;
        line.clear();
        if input.by_ref().take(8193).read_until(b'\n', &mut line)? == 0 {
            break 0;
        }
        if line.len() > 8192 {
            writeln!(out, "error=line-too-long")?;
            break 2;
        }
        if line.last() == Some(&b'\n') {
            line.pop();
        }
        if line.last() == Some(&b'\r') {
            line.pop();
        }
        if line == b":size" {
            size(&mut out)?;
        } else if let Some(value) = line.strip_prefix(b":exit ") {
            if let Some(code) = std::str::from_utf8(value)
                .ok()
                .and_then(|v| v.parse::<u8>().ok())
            {
                break code;
            }
            writeln!(out, "error=exit-code")?;
        } else {
            out.write_all(b"echo=")?;
            out.write_all(&line)?;
            writeln!(out)?;
        }
    };
    writeln!(out, "exit={code}")?;
    out.flush()?;
    Ok(ExitCode::from(code))
}
