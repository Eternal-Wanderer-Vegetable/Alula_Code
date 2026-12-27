"""Windows-only external terminal probe, run once per isolated test repository.

python -I -B <script> <absolute pywinpty install> credential|accept|discard|close
The caller supplies the GitTerminalSession environment and controls the UI.
"""

import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time


def require(condition):
    if not condition:
        raise RuntimeError


def kernel(name, result, *args):
    fn = getattr(ctypes.windll.kernel32, name)
    fn.argtypes = args
    fn.restype = result
    return fn


def in_console(mode):
    """Inside cmd.exe. Never send the credential response to the console."""
    import msvcrt

    console_mode = kernel("GetConsoleMode", wintypes.BOOL, wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD))
    for stream in (sys.stdin, sys.stdout, sys.stderr):
        require(stream.isatty() and console_mode(msvcrt.get_osfhandle(stream.fileno()), ctypes.byref(wintypes.DWORD())))
    git = shutil.which("git.exe")
    require(git and Path(git).is_absolute() and not Path(git).resolve().is_relative_to(Path.cwd()))
    if mode == "credential":
        # An empty helper list isolates this Askpass test from machine helpers.
        result = subprocess.run(
            [git, "-c", "credential.helper=", "credential", "fill"],
            input=b"protocol=https\nhost=terminal.example.invalid\nusername=sample\n\n",
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        require(result.returncode == 0)
        fields = result.stdout.splitlines()
        passwords = [line[9:] for line in fields if line.startswith(b"password=")]
        require(b"host=terminal.example.invalid" in fields and b"username=sample" in fields)
        require(len(passwords) == 1 and hashlib.sha256(passwords[0]).hexdigest() ==
                "89d70834f27f70f2039980f23f2c62fe2f5311055d1f4df61e06ac97c0d928db")
    else:
        result = subprocess.run([git, "commit", "-q"], stderr=subprocess.DEVNULL)
    code = result.returncode
    require((code == 0) == (mode in ("credential", "accept")))
    # Distinguish an expected Git failure from an interpreter or shell failure.
    print(f"PTY_GIT_DONE_{code}_END", flush=True)
    return code


class JobLimits(ctypes.Structure):
    # JOBOBJECT_EXTENDED_LIMIT_INFORMATION, including the trailing IO counters.
    _fields_ = [
        ("time_limits", ctypes.c_int64 * 2),
        ("flags", wintypes.DWORD),
        ("working_sets", ctypes.c_size_t * 2),
        ("process_limit", wintypes.DWORD),
        ("affinity", ctypes.c_size_t),
        ("priority", wintypes.DWORD),
        ("scheduling", wintypes.DWORD),
        ("io", ctypes.c_uint64 * 6),
        ("memory_limits", ctypes.c_size_t * 4),
    ]


def probe(dependencies, mode):
    require(dependencies.is_absolute())
    deps = dependencies.resolve(strict=True)
    require(not deps.is_relative_to(Path.cwd()) and not deps.is_relative_to(Path(__file__).resolve().parents[4]))
    sys.path.insert(0, str(deps))
    from winpty import Backend, PTY

    handle, dword, boolean = wintypes.HANDLE, wintypes.DWORD, wintypes.BOOL
    create = kernel("CreateJobObjectW", handle, ctypes.c_void_p, wintypes.LPCWSTR)
    configure = kernel("SetInformationJobObject", boolean, handle, ctypes.c_int, ctypes.c_void_p, dword)
    assign = kernel("AssignProcessToJobObject", boolean, handle, handle)
    open_process = kernel("OpenProcess", handle, dword, boolean, dword)
    close = kernel("CloseHandle", boolean, handle)
    job = create(None, None)
    require(job)
    try:
        limits = JobLimits(flags=0x2000)  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        require(configure(job, 9, ctypes.byref(limits), ctypes.sizeof(limits)))
        env = os.environ.copy()
        env["PROBE_PYTHON"] = sys.executable
        env["PROBE_SCRIPT"] = str(Path(__file__).resolve())
        block = "\0".join(f"{key}={value}" for key, value in sorted(env.items())) + "\0"
        cmd = Path(env["SYSTEMROOT"]) / "System32" / "cmd.exe"
        # Wait until cmd belongs to the job before it can launch descendants.
        command = (' /d /q /v:off /s /c "set /p "PROBE_BARRIER=PTY_GIT_READY" && '
                   '"%PROBE_PYTHON%" -I -B "%PROBE_SCRIPT%" --inside ' + mode + '"')
        deadline = time.monotonic() + 120
        pty = PTY(120, 30, backend=Backend.ConPTY)
        require(pty.spawn(str(cmd), cmdline=command, cwd=os.getcwd(), env=block))
        process = open_process(0x0101, False, pty.pid)  # SET_QUOTA | TERMINATE
        require(process)
        try:
            require(assign(job, process))
        finally:
            close(process)
        tail = ""
        ready = False
        while time.monotonic() < deadline:
            tail = (tail + pty.read(blocking=False))[-512:]
            if not ready and "PTY_GIT_READY" in tail:
                pty.write("x\r")
                ready = True
            if not pty.isalive() and pty.iseof():
                break
            time.sleep(0.02)
        else:
            raise TimeoutError
        code = pty.get_exitstatus()
        require(ready and re.findall(r"PTY_GIT_DONE_(\d+)_END", tail) == [str(code)])
        report = {"mode": mode, "tty": True, "gitExit": code}
        if mode == "credential":
            report["credentialMatched"] = True
        return report
    finally:
        close(job)


def main():
    require(os.name == "nt" and sys.flags.isolated and sys.dont_write_bytecode)
    require(len(sys.argv) == 3 and sys.argv[2] in {"credential", "accept", "discard", "close"})
    require(Path(".git").is_dir() and os.environ.get("GIT_TERMINAL_PROMPT") == "0")
    require(not os.environ.get("GIT_DIR") and not os.environ.get("GIT_WORK_TREE"))
    mode = sys.argv[2]
    require(os.environ.get("GIT_ASKPASS" if mode == "credential" else "GIT_EDITOR"))
    if sys.argv[1] == "--inside":
        return in_console(mode)
    print(json.dumps(probe(Path(sys.argv[1]), mode), separators=(",", ":")), flush=True)
    return 0


if __name__ == "__main__":
    try:
        status = main()
    except BaseException:
        # Avoid emitting command lines, environment values, helper output or paths.
        status = 125
    sys.exit(status)
