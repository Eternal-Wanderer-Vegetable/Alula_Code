use std::{
    io,
    process::{Child, Command},
};

#[cfg(unix)]
pub(crate) struct ProcessScope(u32);

#[cfg(unix)]
impl ProcessScope {
    pub(crate) fn prepare(command: &mut Command) {
        use std::os::unix::process::CommandExt;
        command.process_group(0);
    }

    pub(crate) fn attach(child: &Child) -> io::Result<Self> {
        Ok(Self(child.id()))
    }

    pub(crate) fn terminate(self) -> io::Result<()> {
        // The group was created for this owned child at spawn. It can still
        // have members even after the root has exited.
        if unsafe { libc::killpg(self.0 as libc::pid_t, libc::SIGKILL) } == 0 {
            return Ok(());
        }
        let error = io::Error::last_os_error();
        if error.raw_os_error() == Some(libc::ESRCH) {
            return Ok(());
        }
        Err(error)
    }
}

#[cfg(windows)]
pub(crate) struct ProcessScope(std::os::windows::io::OwnedHandle);

#[cfg(windows)]
impl ProcessScope {
    pub(crate) fn prepare(_command: &mut Command) {}

    pub(crate) fn attach(child: &Child) -> io::Result<Self> {
        use std::os::windows::io::AsRawHandle;
        use windows_sys::Win32::System::JobObjects::AssignProcessToJobObject;

        let handle = windows_kill_on_close_job()?;
        // SAFETY: both handles remain owned throughout the assignment.
        if unsafe { AssignProcessToJobObject(handle.as_raw_handle(), child.as_raw_handle()) } == 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(Self(handle))
    }

    pub(crate) fn terminate(self) -> io::Result<()> {
        drop(self.0);
        Ok(())
    }
}

/// Return a non-inheritable job for an owner that launches with CreateProcessW.
/// Keep it until the root exits so closing it reaps even orphaned descendants.
#[cfg(windows)]
pub fn windows_kill_on_close_job() -> io::Result<std::os::windows::io::OwnedHandle> {
    use std::mem::size_of;
    use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
    use std::ptr::null;
    use windows_sys::Win32::System::JobObjects::{
        CreateJobObjectW, JobObjectExtendedLimitInformation, SetInformationJobObject,
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
    };

    // The handle is created without inheritance. Its final close reaps
    // descendants, including when the root has already stopped.
    let handle = unsafe { CreateJobObjectW(null(), null()) };
    if handle.is_null() {
        return Err(io::Error::last_os_error());
    }
    let handle = unsafe { OwnedHandle::from_raw_handle(handle) };
    let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if unsafe {
        SetInformationJobObject(
            handle.as_raw_handle(),
            JobObjectExtendedLimitInformation,
            (&limits as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
            size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
        )
    } == 0
    {
        return Err(io::Error::last_os_error());
    }
    Ok(handle)
}
