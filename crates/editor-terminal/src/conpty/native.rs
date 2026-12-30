//! Win32 resource ownership. No static imports of the optional ConPTY exports.
use super::Launch;
use crate::GridSize;
use std::ffi::{c_void, OsStr, OsString};
use std::fs::File;
use std::io;
use std::mem::{size_of, transmute};
use std::os::windows::ffi::OsStrExt;
use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::ptr::{null, null_mut};
use std::sync::Arc;
use windows_sys::Win32::Foundation::{HANDLE, WAIT_OBJECT_0, WAIT_TIMEOUT};
use windows_sys::Win32::System::{
    Console::{COORD, HPCON},
    LibraryLoader::{GetModuleHandleW, GetProcAddress},
    Pipes::CreatePipe,
    Threading::*,
};

pub(super) fn active_processes(job: &OwnedHandle) -> io::Result<u32> {
    use windows_sys::Win32::System::JobObjects::{
        JobObjectBasicAccountingInformation, QueryInformationJobObject,
        JOBOBJECT_BASIC_ACCOUNTING_INFORMATION,
    };
    let mut info = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION::default();
    // SAFETY: the borrowed handle stays live and the output matches the
    // requested class in both type and byte length. ReturnLength is optional.
    if unsafe {
        QueryInformationJobObject(
            job.as_raw_handle(),
            JobObjectBasicAccountingInformation,
            (&raw mut info).cast(),
            size_of::<JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>() as u32,
            null_mut(),
        )
    } == 0
    {
        return Err(io::Error::last_os_error());
    }
    Ok(info.ActiveProcesses)
}

/// Resolve just the basename of a single companion for ignoreProcessNames.
/// Any uncertainty (including a changing job) keeps confirmation enabled.
pub(super) fn single_child_name(job: &OwnedHandle, shell: u32) -> Option<String> {
    use windows_sys::Win32::System::JobObjects::{
        IsProcessInJob, JobObjectBasicProcessIdList, QueryInformationJobObject,
    };
    // JOBOBJECT_BASIC_PROCESS_ID_LIST with two ULONG_PTR entries.
    #[repr(C)]
    #[derive(Default)]
    struct Pair {
        assigned: u32,
        written: u32,
        ids: [usize; 2],
    }
    let mut pair = Pair::default();
    // SAFETY: Pair has the Win32 layout and is writable for the supplied length.
    if unsafe {
        QueryInformationJobObject(
            job.as_raw_handle(),
            JobObjectBasicProcessIdList,
            (&raw mut pair).cast(),
            size_of::<Pair>() as u32,
            null_mut(),
        )
    } == 0
        || pair.assigned != 2
        || pair.written != 2
        || !pair.ids.contains(&(shell as usize))
    {
        return None;
    }
    let id = pair.ids.into_iter().find(|id| *id != shell as usize)?;
    // SAFETY: the returned non-null process handle is owned exactly once.
    let raw = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, id.try_into().ok()?) };
    if raw.is_null() {
        return None;
    }
    let process = unsafe { OwnedHandle::from_raw_handle(raw) };
    let mut member = 0;
    let mut name = [0u16; 1024];
    let mut size = name.len() as u32;
    // SAFETY: handles remain live, both outputs have the requested capacities.
    if unsafe { IsProcessInJob(process.as_raw_handle(), job.as_raw_handle(), &mut member) } == 0
        || member == 0
        || unsafe {
            QueryFullProcessImageNameW(process.as_raw_handle(), 0, name.as_mut_ptr(), &mut size)
        } == 0
    {
        return None;
    }
    let path = String::from_utf16(&name[..size as usize]).ok()?;
    std::path::Path::new(&path)
        .file_stem()?
        .to_str()
        .map(str::to_owned)
}

type Create = unsafe extern "system" fn(COORD, HANDLE, HANDLE, u32, *mut HPCON) -> i32;
type Resize = unsafe extern "system" fn(HPCON, COORD) -> i32;
type Close = unsafe extern "system" fn(HPCON);

pub(super) struct Api {
    create: Create,
    resize: Resize,
    close: Close,
}

impl Api {
    pub fn load() -> io::Result<Self> {
        // SAFETY: kernel32 stays loaded for the life of the process. Each
        // signature matches its corresponding Win32 Console export.
        unsafe {
            let kernel = GetModuleHandleW(windows_sys::core::w!("kernel32.dll"));
            if kernel.is_null() {
                return Err(io::Error::last_os_error());
            }
            let get = |name| GetProcAddress(kernel, name).ok_or(io::ErrorKind::Unsupported);
            Ok(Self {
                create: transmute::<unsafe extern "system" fn() -> isize, Create>(get(
                    c"CreatePseudoConsole".as_ptr().cast(),
                )?),
                resize: transmute::<unsafe extern "system" fn() -> isize, Resize>(get(
                    c"ResizePseudoConsole".as_ptr().cast(),
                )?),
                close: transmute::<unsafe extern "system" fn() -> isize, Close>(get(
                    c"ClosePseudoConsole".as_ptr().cast(),
                )?),
            })
        }
    }
}

fn coord(size: GridSize) -> io::Result<COORD> {
    let signed = |n| i16::try_from(n).map_err(|_| io::ErrorKind::InvalidInput);
    Ok(COORD {
        X: signed(size.cols.get())?,
        Y: signed(size.rows.get())?,
    })
}

fn check(hr: i32) -> io::Result<()> {
    if hr >= 0 {
        Ok(())
    } else if hr as u32 >> 16 == 0x8007 {
        Err(io::Error::from_raw_os_error(hr & 0xffff))
    } else {
        Err(io::Error::other(format!("ConPTY HRESULT {hr:#x}")))
    }
}

fn pipe() -> io::Result<(File, File)> {
    let (mut read, mut write) = (null_mut(), null_mut());
    // SAFETY: valid out pointers, synchronous, non-inheritable pipe. Transfer
    // the two newly owned handles into separate File instances exactly once.
    unsafe {
        if CreatePipe(&mut read, &mut write, null(), 0) == 0 {
            return Err(io::Error::last_os_error());
        }
        Ok((File::from_raw_handle(read), File::from_raw_handle(write)))
    }
}

pub(super) struct Console {
    api: Api,
    handle: HPCON,
}

impl Console {
    pub fn open(api: Api, size: GridSize) -> io::Result<(Self, File, File)> {
        let size = coord(size)?;
        let (input, writer) = pipe()?;
        let (reader, output) = pipe()?;
        let mut handle = 0;
        // SAFETY: both PTY-side handles are valid for the duration of the
        // call. The console takes its own references before we release ours.
        check(unsafe {
            (api.create)(
                size,
                input.as_raw_handle(),
                output.as_raw_handle(),
                0,
                &mut handle,
            )
        })?;
        Ok((Self { api, handle }, writer, reader))
    }

    pub fn resize(&mut self, size: GridSize) -> io::Result<()> {
        // SAFETY: exclusive access serializes resize against console teardown.
        check(unsafe { (self.api.resize)(self.handle, coord(size)?) })
    }

    pub fn start(&self, launch: &Launch<'_>, job: &OwnedHandle) -> io::Result<Child> {
        if !launch.executable.is_absolute() || !launch.cwd.is_absolute() {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        let app = wide(launch.executable.as_os_str())?;
        let cwd = wide(launch.cwd.as_os_str())?;
        let mut cmd = OsString::from("\"");
        cmd.push(launch.executable);
        cmd.push("\" ");
        cmd.push(launch.command_tail);
        let mut cmd = wide(&cmd)?;
        let environment = launch.environment.map(environment_block).transpose()?;
        let mut bytes = 0;
        // Assign at creation so even an immediately forking shell cannot
        // escape supervision. The list borrows this storage until attrs drops.
        let jobs = [job.as_raw_handle()];
        // SAFETY: probe the required size, then supply aligned backing memory
        // that outlives the attribute list and the CreateProcessW call.
        unsafe {
            InitializeProcThreadAttributeList(null_mut(), 2, 0, &mut bytes);
            if bytes == 0 {
                return Err(io::Error::last_os_error());
            }
            let mut storage = vec![0usize; bytes.div_ceil(size_of::<usize>())];
            let ptr = storage.as_mut_ptr().cast();
            if InitializeProcThreadAttributeList(ptr, 2, 0, &mut bytes) == 0 {
                return Err(io::Error::last_os_error());
            }
            let attrs = Attributes(ptr);
            if UpdateProcThreadAttribute(
                attrs.0,
                0,
                PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE as usize,
                self.handle as *const c_void,
                size_of::<HPCON>(),
                null_mut(),
                null(),
            ) == 0
            {
                return Err(io::Error::last_os_error());
            }
            if UpdateProcThreadAttribute(
                attrs.0,
                0,
                PROC_THREAD_ATTRIBUTE_JOB_LIST as usize,
                jobs.as_ptr().cast(),
                size_of::<HANDLE>(),
                null_mut(),
                null(),
            ) == 0
            {
                return Err(io::Error::last_os_error());
            }
            let info = STARTUPINFOEXW {
                StartupInfo: STARTUPINFOW {
                    cb: size_of::<STARTUPINFOEXW>() as u32,
                    // Prevent Windows from duplicating redirected parent stdio
                    // into the console client (microsoft/terminal#11276).
                    dwFlags: STARTF_USESTDHANDLES,
                    ..Default::default()
                },
                lpAttributeList: attrs.0,
            };
            let mut process = PROCESS_INFORMATION::default();
            if CreateProcessW(
                app.as_ptr(),
                cmd.as_mut_ptr(),
                null(),
                null(),
                0,
                EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT,
                // Owned, double-NUL-terminated UTF-16 storage lives through
                // CreateProcessW. A null pointer alone requests inheritance.
                environment
                    .as_ref()
                    .map_or(null(), |block| block.as_ptr().cast()),
                cwd.as_ptr(),
                &info.StartupInfo,
                &mut process,
            ) == 0
            {
                return Err(io::Error::last_os_error());
            }
            drop(OwnedHandle::from_raw_handle(process.hThread));
            Ok(Child {
                pid: process.dwProcessId,
                handle: Arc::new(OwnedHandle::from_raw_handle(process.hProcess)),
            })
        }
    }
}

fn environment_block(entries: &std::collections::BTreeMap<String, String>) -> io::Result<Vec<u16>> {
    let invalid = io::ErrorKind::InvalidInput;
    let mut sorted = std::collections::BTreeMap::new();
    let mut size = 1usize;
    for (key, value) in entries {
        if key.is_empty() || key.contains(['=', '\0']) || value.contains('\0') {
            return Err(invalid.into());
        }
        size += key.encode_utf16().count() + value.encode_utf16().count() + 2;
        if size > 96 * 1024 || sorted.insert(key.to_uppercase(), (key, value)).is_some() {
            return Err(invalid.into());
        }
    }
    let mut block = Vec::with_capacity(size.max(2));
    for (key, value) in sorted.into_values() {
        block.extend(key.encode_utf16());
        block.push(b'=' as u16);
        block.extend(value.encode_utf16());
        block.push(0);
    }
    if block.is_empty() {
        block.push(0);
    }
    block.push(0);
    Ok(block)
}

fn wide(s: &OsStr) -> io::Result<Vec<u16>> {
    let mut buf: Vec<_> = s.encode_wide().collect();
    if buf.contains(&0) {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    buf.push(0);
    Ok(buf)
}

struct Attributes(LPPROC_THREAD_ATTRIBUTE_LIST);
impl Drop for Attributes {
    fn drop(&mut self) {
        // SAFETY: only constructed after successful initialization.
        unsafe { DeleteProcThreadAttributeList(self.0) }
    }
}

impl Drop for Console {
    fn drop(&mut self) {
        // SAFETY: unique owner of a successfully created HPCON.
        unsafe { (self.api.close)(self.handle) }
    }
}

pub(super) struct Child {
    pub pid: u32,
    pub handle: Arc<OwnedHandle>,
}

impl Child {
    pub fn terminate(&self) -> io::Result<()> {
        let handle = self.handle.as_raw_handle();
        // SAFETY: the handle remains owned and points to our child process.
        unsafe {
            if WaitForSingleObject(handle, 0) == WAIT_TIMEOUT && TerminateProcess(handle, 1) == 0 {
                let error = io::Error::last_os_error();
                if WaitForSingleObject(handle, 0) != WAIT_OBJECT_0 {
                    return Err(error);
                }
            }
        }
        Ok(())
    }
}

impl Drop for Child {
    fn drop(&mut self) {
        let _ = self.terminate();
    }
}

pub(super) fn wait(handle: &OwnedHandle) -> io::Result<u32> {
    let mut code = 0;
    // SAFETY: wait on a live process handle and only read its code once signaled.
    unsafe {
        if WaitForSingleObject(handle.as_raw_handle(), INFINITE) != WAIT_OBJECT_0
            || GetExitCodeProcess(handle.as_raw_handle(), &mut code) == 0
        {
            return Err(io::Error::last_os_error());
        }
    }
    Ok(code)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn invalid_handle_hresult_is_preserved() {
        assert_eq!(
            check(0x80070006u32 as i32).unwrap_err().raw_os_error(),
            Some(6)
        );
    }
}

#[cfg(test)]
mod environment_tests {
    use super::environment_block;
    use std::collections::BTreeMap;

    #[test]
    fn parity_ter_08_env_block_preserves_utf16_and_explicit_empty() {
        assert_eq!(environment_block(&BTreeMap::new()).unwrap(), [0, 0]);
        let entries = BTreeMap::from([
            ("Z".into(), "x=y".into()),
            ("apple".into(), "\u{feff}👩🏾‍💻e\u{301}\r\n".into()),
            ("EMPTY".into(), String::new()),
        ]);
        let block = environment_block(&entries).unwrap();
        assert_eq!(
            String::from_utf16(&block).unwrap(),
            "apple=\u{feff}👩🏾‍💻e\u{301}\r\n\0EMPTY=\0Z=x=y\0\0"
        );
    }

    #[test]
    fn parity_ter_08_env_invalid_or_ambiguous_never_falls_back() {
        for (key, value) in [
            ("", "v"),
            ("a=b", "v"),
            ("p\0q", "v"),
            ("k", "v\0x"),
            ("PATH", "x"),
        ] {
            let input = BTreeMap::from([
                ("Path".into(), "ok".into()),
                (key.to_owned(), value.to_owned()),
            ]);
            assert!(environment_block(&input).is_err());
        }
        assert!(environment_block(&BTreeMap::from([("k".into(), "a".repeat(96 * 1024))])).is_err());
    }
}
