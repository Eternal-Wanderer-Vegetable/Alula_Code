"""Exercise alula_git_probe in an isolated process with no system Git fallback.

Run after scripts/build_core.sh with python tools/vscode-parity/fixtures/git-01/probe.py.
"""

import ctypes as c
import json
import os
import shutil
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

if not __debug__:
    raise RuntimeError("Run without -O so assertions are enabled")
here = Path(__file__).resolve().parent
native = here.parents[3] / "app" / "native"
dll = native / ("alula_core.dll" if os.name == "nt" else "libalula_core.so")
if not dll.is_file() and os.name != "nt":
    dll = native / "libalula_core.dylib"
system_git = Path(shutil.which("git") or "").absolute()
assert system_git.is_file()
scratch = tempfile.TemporaryDirectory(prefix="git fixture 中文 😀 ")
fixtures = Path(scratch.name)
core = c.CDLL(str(dll.resolve()))
core.alula_abi_version.restype = c.c_uint32
assert core.alula_abi_version() >= 118
probe = core.alula_git_probe
probe.argtypes = [c.c_char_p]
probe.restype = c.c_void_p
core.alula_string_free.argtypes = [c.c_void_p]
core.alula_string_free.restype = None


def call(action, **fields):
    data = json.dumps(dict(action=action, **fields), ensure_ascii=False).encode()
    ptr = probe(data)
    try:
        result = json.loads(c.string_at(ptr))
    finally:
        core.alula_string_free(ptr)
    assert result["ok"], result
    return result


def check(expected, *paths, enabled=True, excluded=()):
    ticket = call("begin")["ticket"]
    result = call(
        "run",
        ticket=ticket,
        enabled=enabled,
        paths=list(map(str, paths)),
        excludedRoots=list(map(str, excluded)),
    )
    print(expected, result)
    assert result["status"] == expected
    return result


def tool(name):
    return fixtures / (name + (".exe" if os.name == "nt" else ""))


subprocess.run(["rustc", here / "fixture.rs", "-o", tool("custom")], check=True)
for name in ["old", "windows", "malformed", "failed", "oversize", "slow"]:
    shutil.copy(tool("custom"), tool(name))
os.environ["FIXTURE_GIT"] = str(system_git)
for key in ["ProgramW6432", "ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA"]:
    os.environ.pop(key, None)
os.environ["PATH"] = ""
check("disabled", tool("slow"), enabled=False)
check("missing")
check("missing", tool("missing"))
check("unusable", fixtures)
check("unusable", tool("failed"))
check("unusable", tool("malformed"))
check("unusable", tool("oversize"))
check("unusable", tool("custom"), excluded=[fixtures])
assert check("legacy", tool("old"))["version"] == "1.9.5"
if os.name == "nt":
    check("windowsWarning", tool("windows"))
assert check("ready", tool("missing"), tool("custom"))["path"] == str(tool("custom"))
start = time.monotonic()
check("timeout", tool("slow"))
assert time.monotonic() - start < 6
ticket = call("begin")["ticket"]
with ThreadPoolExecutor() as pool:
    f = pool.submit(
        call,
        "run",
        ticket=ticket,
        paths=[str(tool("slow"))],
        enabled=True,
        excludedRoots=[],
    )
    time.sleep(0.4)
    call("cancel", ticket=ticket)
    assert f.result(timeout=1)["status"] == "cancelled"
os.environ["PATH"] = str(system_git.parent)
assert check("ready", tool("failed"))["fallback"]
assert Path(check("ready")["path"]).samefile(system_git)
scratch.cleanup()
print("passed")
