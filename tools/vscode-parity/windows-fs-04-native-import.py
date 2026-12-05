"""Drive actual OLE file drops and auxiliary tab drags against the Release probe."""

import argparse
import ctypes
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

import win32api as api
import win32con as con
import win32gui as gui
import win32process as process


OLE_SOURCE = """
param([string]$Path)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$form = [Windows.Forms.Form]::new()
$form.Text = 'FS-04 OLE Source'
$form.ClientSize = [Drawing.Size]::new(240, 140)
$label = [Windows.Forms.Label]::new()
$label.Text = 'Drag resource'
$label.Dock = [Windows.Forms.DockStyle]::Fill
$label.Add_MouseDown({
    if ($_.Button -ne [Windows.Forms.MouseButtons]::Left) { return }
    $dragPath = [IO.File]::ReadAllText($Path)
    $data = [Windows.Forms.DataObject]::new()
    $data.SetData([Windows.Forms.DataFormats]::FileDrop, [string[]]@($dragPath))
    [void]$label.DoDragDrop($data, [Windows.Forms.DragDropEffects]::Copy)
})
$form.Controls.Add($label)
[Windows.Forms.Application]::Run($form)
"""


def wait_for(check, label, seconds=12):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            value = check()
            if value:
                return value
        except (OSError, KeyError, ValueError, StopIteration):
            pass
        time.sleep(0.10)
    raise AssertionError(f"Timed out: {label}")


def window_for(pid, *, excluding=None, title=None):
    found = []

    def collect(hwnd, _):
        if (hwnd != excluding and gui.IsWindowVisible(hwnd)
                and process.GetWindowThreadProcessId(hwnd)[1] == pid
                and (title is None or title in gui.GetWindowText(hwnd))):
            found.append(hwnd)

    gui.EnumWindows(collect, None)
    return found[0] if found else None


def activate(hwnd):
    if gui.GetForegroundWindow() == hwnd:
        return
    try:
        gui.SetForegroundWindow(hwnd)
    except Exception:
        api.keybd_event(con.VK_MENU, 0, 0, 0)
        api.keybd_event(con.VK_MENU, 0, con.KEYEVENTF_KEYUP, 0)
        gui.SetForegroundWindow(hwnd)
    wait_for(lambda: gui.GetForegroundWindow() == hwnd, "foreground window")


def press(*keys):
    for key in keys:
        api.keybd_event(key, 0, 0, 0)
    for key in reversed(keys):
        api.keybd_event(key, 0, con.KEYEVENTF_KEYUP, 0)


def click(hwnd, point, *, right=False):
    activate(hwnd)
    api.SetCursorPos(point)
    time.sleep(0.10)
    down = con.MOUSEEVENTF_RIGHTDOWN if right else con.MOUSEEVENTF_LEFTDOWN
    up = con.MOUSEEVENTF_RIGHTUP if right else con.MOUSEEVENTF_LEFTUP
    api.mouse_event(down, 0, 0, 0, 0)
    time.sleep(0.05)
    api.mouse_event(up, 0, 0, 0, 0)


def drag(source_window, start, target_window, end, *, cancel=False):
    activate(source_window)
    assert gui.GetAncestor(gui.WindowFromPoint(start), 2) == source_window, start
    assert gui.GetAncestor(gui.WindowFromPoint(end), 2) == target_window, end
    api.SetCursorPos(start)
    time.sleep(0.10)
    api.mouse_event(con.MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
    try:
        for step in range(1, 22):
            api.SetCursorPos(tuple(round(a + (b - a) * step / 21)
                                   for a, b in zip(start, end)))
            time.sleep(0.035)
        time.sleep(0.30)
        if cancel:
            press(con.VK_ESCAPE)
            time.sleep(0.25)
    finally:
        api.mouse_event(con.MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    build_hashes = {
        name: hashlib.sha256(path.read_bytes()).hexdigest()
        for name, path in {
            "runner": exe,
            "dartAot": exe.parent / "data/app.so",
            "core": exe.parent / "alula_core.dll",
        }.items()
    }
    preset = json.loads((Path(__file__).parent / "fixtures/fs-04/native-import.json")
                        .read_text(encoding="utf-8"))
    ctypes.windll.user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    cursor = api.GetCursorPos()
    records = []

    with tempfile.TemporaryDirectory(prefix="alula-fs04-native-") as temp:
        profile = Path(temp)
        target = profile / "destination"
        nested = target / "nested"
        nested.mkdir(parents=True)
        marker = nested / "marker.txt"
        marker.write_bytes(b"marker")
        source = profile / "source"
        source.mkdir()
        text = source / preset["file"]
        original = preset["text"].encode("utf-8")
        text.write_bytes(original)
        folder = source / preset["folder"]
        (folder / "empty").mkdir(parents=True)
        (folder / "data.bin").write_bytes(bytes([0, 255]))
        cross = source / "cross-window.txt"
        cross.write_bytes(b"cross window saved\r\n")
        path_instruction = profile / "drag-path.txt"
        launcher = profile / "ole-source.ps1"
        launcher.write_text(OLE_SOURCE, encoding="utf-8")
        child_env = {**os.environ, "ALULA88_PROFILE": temp}

        def snapshot(which="main"):
            return json.loads((profile / f"{which}.json").read_text(encoding="utf-8"))

        def active(which="main"):
            return next((doc for doc in snapshot(which)["docs"] if doc["focused"]), None)

        def point(hwnd, kind, value, which="main"):
            state = wait_for(lambda: snapshot(which) if value in snapshot(which)[kind] else None, value)
            x, y, width, height = state[kind][value]
            dpr = state["dpr"]
            return gui.ClientToScreen(hwnd, (round((x + width / 2) * dpr),
                                              round((y + height / 2) * dpr)))

        def row(path):
            prefix = "explorer-native-drop-"
            if not path:
                return point(main_window, "keys", prefix)
            def matching_row():
                for key in snapshot()["keys"]:
                    if key.startswith(prefix) and key != prefix:
                        candidate = Path(key.removeprefix(prefix))
                        if candidate.exists() and candidate.samefile(path):
                            return key
                return None
            key = wait_for(matching_row, str(path))
            return point(main_window, "keys", key)

        def label(value):
            return point(main_window, "texts", value)

        def record(name, **details):
            records.append({"name": name, **details})
            print(f"PASS {name}", flush=True)

        def sha256(path):
            return hashlib.sha256(path.read_bytes()).hexdigest()

        alula = subprocess.Popen([str(exe)], cwd=exe.parent, env=child_env)
        ole = subprocess.Popen(["powershell.exe", "-NoProfile", "-STA",
                                "-ExecutionPolicy", "Bypass", "-File", str(launcher),
                                str(path_instruction)], creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            wait_for(snapshot, "Alula probe readiness")
            main_window = wait_for(lambda: window_for(alula.pid), "Alula")
            ole_window = wait_for(lambda: window_for(ole.pid, title="FS-04 OLE Source"), "OLE source")
            width = api.GetSystemMetrics(0)
            height = api.GetSystemMetrics(1)
            assert width >= 1200 and height >= 650, (width, height)
            gui.MoveWindow(main_window, 390, 30, min(1080, width - 400), min(800, height - 60), True)
            gui.MoveWindow(ole_window, 25, 100, 270, 170, True)
            time.sleep(0.5)

            def drop(path, destination, *, cancel=False):
                path_instruction.write_text(str(path), encoding="utf-8")
                drag(ole_window, gui.ClientToScreen(ole_window, (80, 55)),
                     main_window, destination, cancel=cancel)

            click(main_window, row(nested))
            copy = nested / text.name
            drop(text, row(marker), cancel=True)
            time.sleep(0.40)
            assert not copy.exists() and text.read_bytes() == original
            record("Escape cancels native drag", sourceSha256=sha256(text),
                   destinationExists=copy.exists())

            drop(text, row(marker))
            imported = wait_for(lambda: active() if active()
                                and active()["committed"] == "source 😀\n" else None,
                                "import and editor focus")
            assert copy.read_bytes() == original and text.read_bytes() == original
            assert gui.GetForegroundWindow() == main_window
            record("file-row import and editor focus", sourceSha256=sha256(text),
                   destinationSha256=sha256(copy), focusedDocument=imported["id"])
            action = f"editor-tab-close-action-editor-{imported['id']}"
            click(main_window, point(main_window, "keys", action))
            wait_for(lambda: action not in snapshot()["keys"], "close imported editor")

            replacement = b"replacement\r\n"
            text.write_bytes(replacement)
            drop(text, row(nested))
            label("替换")
            assert copy.read_bytes() == original
            activate(main_window)
            press(con.VK_ESCAPE)
            wait_for(lambda: "替换" not in snapshot()["texts"], "close overwrite dialog")
            assert copy.read_bytes() == original and text.read_bytes() == replacement
            wait_for(lambda: any("explorer-tree-focus" in entry
                                 for entry in snapshot()["focusPath"]), "Explorer receives focus")
            record("Escape cancels overwrite and restores Explorer focus",
                   sourceSha256=sha256(text), destinationSha256=sha256(copy))

            drop(text, row(nested))
            click(main_window, label("替换"))
            wait_for(lambda: active() and active()["committed"] == "replacement\n", "replacement focus")
            assert copy.read_bytes() == replacement and text.read_bytes() == replacement
            record("confirmed overwrite and editor focus", sourceSha256=sha256(text),
                   destinationSha256=sha256(copy), focusedDocument=active()["id"])

            drop(folder, row(nested))
            child = nested / folder.name / "data.bin"
            wait_for(child.is_file, "recursive copy")
            assert child.read_bytes() == (folder / "data.bin").read_bytes()
            assert not list((child.parent / "empty").iterdir())
            record("directory copy preserves binary and empty directory",
                   sourceSha256=sha256(folder / "data.bin"), destinationSha256=sha256(child))

            drop(cross, point(main_window, "keys", "editor-body-drop-editor"))
            active_source = wait_for(lambda: active() if active()
                                     and active()["committed"] == "cross window saved\n" else None,
                                     "editor-area opens original")
            assert not (nested / cross.name).exists()
            record("editor drop opens source in place", sourceSha256=sha256(cross),
                   focusedDocument=active_source["id"])
            tab = f"editor-tab-label-editor-{active_source['id']}"
            click(main_window, point(main_window, "keys", tab), right=True)
            click(main_window, label("在新窗口打开"))
            aux = wait_for(lambda: window_for(alula.pid, excluding=main_window, title=cross.name),
                           "auxiliary window")
            gui.MoveWindow(aux, 20, 100, 350, 420, True)
            click(aux, point(aux, "keys", "rust-bounded-text-input", "aux"))
            wait_for(lambda: active("aux"), "auxiliary editor focus")
            press(con.VK_CONTROL, con.VK_END)
            press(con.VK_BACK)
            dirty = wait_for(lambda: active("aux") if active("aux")
                             and active("aux")["committed"] == "cross window saved" else None,
                             "unsaved text in auxiliary window")
            aux_tab = wait_for(lambda: next((key for key in snapshot("aux")["keys"]
                                            if key.startswith("auxiliary-editor-tab-label")), None),
                               "auxiliary tab")
            drag(aux, point(aux, "keys", aux_tab, "aux"), main_window, row(nested))
            copied = nested / cross.name
            wait_for(lambda: copied.is_file() and active()
                     and active()["committed"] == "cross window saved\n", "cross-window copy and focus")
            assert copied.read_bytes() == cross.read_bytes() == b"cross window saved\r\n"
            retained = wait_for(lambda: next((doc for doc in snapshot("aux")["docs"]
                                              if doc["id"] == dirty["id"]), None),
                                "auxiliary source remains open")
            assert (retained["id"], retained["committed"]) == (dirty["id"], dirty["committed"])
            record("auxiliary tab copies saved bytes and retains dirty source",
                   sourceDocument=retained["id"], unsavedText=retained["committed"],
                   sourceSha256=sha256(cross), destinationSha256=sha256(copied))
            gui.MoveWindow(aux, 20, height - 60, 350, 420, True)

            drop(folder, row(""))
            label("添加到工作区")
            activate(main_window)
            press(con.VK_ESCAPE)
            wait_for(lambda: "添加到工作区" not in snapshot()["texts"], "cancel root import")
            assert not (target / folder.name).exists()
            record("Escape cancels folder choice")

            drop(folder, row(""))
            click(main_window, label("添加到工作区"))
            row(folder)
            assert not (target / folder.name).exists()
            record("folder becomes a workspace root without copying")
        except BaseException:
            for name in ("main", "aux"):
                try:
                    print(json.dumps(snapshot(name), ensure_ascii=True), flush=True)
                except (OSError, ValueError):
                    pass
            raise
        finally:
            api.SetCursorPos(cursor)
            for child_process in (ole, alula):
                if child_process.poll() is None:
                    child_process.terminate()
                child_process.wait(timeout=10)
            args.output.write_text(json.dumps({
                "platform": f"Windows {sys.getwindowsversion().build}",
                "releaseBuildSha256": build_hashes,
                "records": records,
            }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
