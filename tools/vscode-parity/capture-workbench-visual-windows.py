"""Capture the six Issue #26 states from isolated native Windows windows."""

import argparse
from hashlib import sha256
import ctypes
import json
import os
from pathlib import Path
import platform
import socket
import subprocess
import tempfile
import time
from urllib.request import urlopen
import winreg

from PIL import ImageGrab
from playwright.sync_api import sync_playwright
import win32api
import win32con
import win32gui
import win32process


REFERENCE_COMMIT = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
WIDE = (1200, 760)
NARROW = (680, 600)
AUXILIARY = (780, 560)
USER32 = ctypes.windll.user32


def wait_for(probe, description, seconds=30):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(0.15)
    raise RuntimeError(f"Timed out waiting for {description}")


def owned_windows(pid, window_class):
    result = []

    def visit(hwnd, _):
        if (win32process.GetWindowThreadProcessId(hwnd)[1] == pid
                and win32gui.IsWindowVisible(hwnd)
                and win32gui.GetClassName(hwnd) == window_class):
            result.append(hwnd)

    win32gui.EnumWindows(visit, None)
    return result


def client(hwnd):
    x, y = win32gui.ClientToScreen(hwnd, (0, 0))
    _, _, width, height = win32gui.GetClientRect(hwnd)
    return x, y, x + width, y + height


def key(*keys):
    for code in keys:
        win32api.keybd_event(code, win32api.MapVirtualKey(code, 0), 0, 0)
    time.sleep(0.06)
    for code in reversed(keys):
        win32api.keybd_event(code, win32api.MapVirtualKey(code, 0), win32con.KEYEVENTF_KEYUP, 0)
    time.sleep(0.13)


def focus(hwnd):
    if win32gui.GetForegroundWindow() != hwnd:
        try:
            win32gui.SetForegroundWindow(hwnd)
        except win32gui.error:
            key(win32con.VK_MENU)
            win32gui.SetForegroundWindow(hwnd)
    wait_for(lambda: win32gui.GetForegroundWindow() == hwnd, "owned foreground window", 3)


def click_logical(hwnd, x, y):
    focus(hwnd)
    left, top, right, bottom = client(hwnd)
    dpr = USER32.GetDpiForWindow(hwnd) / 96
    point = (left + round(x * dpr), top + round(y * dpr))
    if (not (left <= point[0] < right and top <= point[1] < bottom)
            or win32gui.GetAncestor(win32gui.WindowFromPoint(point), 2) != hwnd):
        raise RuntimeError(f"Click would leave the test window: {point}")
    win32api.SetCursorPos(point)
    time.sleep(0.12)
    win32api.mouse_event(win32con.MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
    win32api.mouse_event(win32con.MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
    time.sleep(0.3)


def type_ascii(hwnd, value):
    for char in value:
        assert win32gui.GetForegroundWindow() == hwnd
        scan = win32api.VkKeyScan(char)
        if scan < 0 or scan >> 8 not in (0, 1):
            raise ValueError(f"Input requires a US-compatible keyboard mapping: {char!r}")
        if scan >> 8:
            key(win32con.VK_SHIFT, scan & 255)
        else:
            key(scan & 255)


def resize(hwnd, logical):
    if USER32.IsZoomed(hwnd) or win32gui.IsIconic(hwnd):
        win32gui.ShowWindow(hwnd, win32con.SW_RESTORE)
    dpr = USER32.GetDpiForWindow(hwnd) / 96
    width, height = (round(value * dpr) for value in logical)
    for _ in range(3):
        x, y, right, bottom = client(hwnd)
        l, t, r, b = win32gui.GetWindowRect(hwnd)
        win32gui.MoveWindow(hwnd, 60, 60, r - l + width - (right - x),
                           b - t + height - (bottom - y), True)
        time.sleep(0.35)
        x, y, right, bottom = client(hwnd)
        if (right - x, bottom - y) == (width, height):
            return
    raise RuntimeError(f"Cannot resize client {client(hwnd)} to {logical} at {dpr}")


def capture(output, state, side, hwnd, page=None):
    focus(hwnd)
    win32api.SetCursorPos((5, 5))
    if page:
        page.mouse.move(-1, -1)
    time.sleep(0.7)
    x, y, r, b = client(hwnd)
    for px, py in ((x + 4, y + 4), (r - 5, y + 4), (x + 4, b - 5), (r - 5, b - 5),
                   ((x + r) // 2, (y + b) // 2)):
        top = win32gui.GetAncestor(win32gui.WindowFromPoint((px, py)), 2)
        if top != hwnd:
            raise RuntimeError(f"Owned window is obscured at {(px, py)}")
    path = output / f"{state}.{side}.png"
    ImageGrab.grab(bbox=(x, y, r, b), all_screens=True).convert("RGB").save(path)
    result = {
        "clientPixels": [r - x, b - y],
        "dpi": USER32.GetDpiForWindow(hwnd),
        "title": win32gui.GetWindowText(hwnd),
        "sha256": sha256(path.read_bytes()).hexdigest(),
    }
    if page:
        result["renderer"] = page.evaluate("""() => {
          const selectors = {
            title: '.part.titlebar', status: '.part.statusbar',
            activity: '.part.activitybar', sidebar: '.part.sidebar',
            editor: '.part.editor', tabs: '.tabs-container',
            breadcrumbs: '.breadcrumbs-control', lines: '.monaco-editor .view-lines',
            picker: '.quick-input-widget',
            pickerRow: '.quick-input-list .monaco-list-row:not(.quick-input-list-separator)',
          };
          const snapshot = selector => {
            const el = document.querySelector(selector);
            if (!el?.checkVisibility()) return null;
            const {left, top, right, bottom, width, height} = el.getBoundingClientRect();
            if (!width || !height) return null;
            const style = getComputedStyle(el);
            return {box: [left, top, right, bottom], font: style.fontFamily,
              fontSize: style.fontSize, background: style.backgroundColor};
          };
          return {dpr: devicePixelRatio, viewport: [innerWidth, innerHeight],
            language: navigator.language,
            classes: document.querySelector('.monaco-workbench')?.className,
            lineText: document.querySelector('.view-line')?.textContent,
            sidebarRight: document.querySelector('.part.sidebar')?.classList.contains('right'),
            pickerValue: document.querySelector('.quick-input-widget input')?.value,
            boxes: Object.fromEntries(Object.entries(selectors).map(([id, s]) => [id, snapshot(s)]))};
        }""")
    print(f"Captured {path.name} {result['clientPixels']} at {result['dpi']} DPI", flush=True)
    return result


def windows_environment(temp):
    env = dict(os.environ)
    for name, directory in {"HOME": temp, "USERPROFILE": temp, "APPDATA": temp / "Roaming",
                            "LOCALAPPDATA": temp / "Local"}.items():
        directory.mkdir(parents=True, exist_ok=True)
        env[name] = str(directory)
    return env


def close_process(process):
    if process.poll() is None:
        for window_class in ("FLUTTER_RUNNER_WIN32_WINDOW", "Chrome_WidgetWin_1"):
            for hwnd in owned_windows(process.pid, window_class):
                win32gui.PostMessage(hwnd, win32con.WM_CLOSE, 0, 0)
        try:
            process.wait(6)
        except subprocess.TimeoutExpired:
            subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                           capture_output=True, check=False)


def exercise_client_caption(hwnd):
    dpi_scale = USER32.GetDpiForWindow(hwnd) / 96

    def click_from_right(offset):
        left, _, right, _ = client(hwnd)
        click_logical(hwnd, (right - left) / dpi_scale - offset, 17)

    click_from_right(115)
    wait_for(lambda: win32gui.IsIconic(hwnd), "caption minimized window", 4)
    win32gui.ShowWindow(hwnd, win32con.SW_RESTORE)
    wait_for(lambda: not win32gui.IsIconic(hwnd), "system restored minimized window", 4)
    click_from_right(69)
    wait_for(lambda: USER32.IsZoomed(hwnd), "caption maximized window", 4)
    click_from_right(69)
    wait_for(lambda: not USER32.IsZoomed(hwnd), "caption restored maximized window", 4)
    return ["minimize", "system restore", "maximize", "caption restore"]


def collect_alula(exe, temp, workspace, output, results, *, verify_caption=False):
    env = windows_environment(temp / "alula-home")
    overrides = Path(env["HOME"]) / ".alula"
    overrides.mkdir()
    bindings = [{"key": key_name, "command": command} for key_name, command in (
        ("f6", "workbench.action.moveEditorToNewWindow"),
        ("f7", "workbench.action.toggleSidebarPosition"),
        ("f8", "file.openFolder"),
    )]
    (overrides / "keybindings.json").write_text(json.dumps(bindings), encoding="utf-8")

    def saved_session():
        try:
            journal = json.loads((overrides / "session.json").read_text(encoding="utf-8"))
        except (FileNotFoundError, json.JSONDecodeError):
            return {}
        return journal.get("payload", journal)

    with (output / "alula-run.log").open("wb") as log:
        process = subprocess.Popen([str(exe)], cwd=exe.parent, env=env, stdout=log, stderr=log)
        try:
            main = wait_for(lambda: next(iter(owned_windows(process.pid, "FLUTTER_RUNNER_WIN32_WINDOW")), None),
                            "Alula main window", 45)

            def snap(state, hwnd=main):
                results[state] = capture(output, state, "alula", hwnd)

            resize(main, WIDE)
            focus(main)
            USER32.LoadKeyboardLayoutW.restype = ctypes.c_void_p
            english = USER32.LoadKeyboardLayoutW("00000409", 0)
            if english:
                win32gui.PostMessage(main, win32con.WM_INPUTLANGCHANGEREQUEST, 0, english)
                time.sleep(0.15)
            key(win32con.VK_CONTROL, ord("W"))
            snap("empty")
            key(win32con.VK_F8)
            key(win32con.VK_CONTROL, ord("A"))
            type_ascii(main, str(workspace))
            click_logical(main, 809, 440)
            wait_for(lambda: saved_session().get("workspace") == str(workspace), "Alula fixture workspace", 10)
            key(win32con.VK_CONTROL, ord("P"))
            type_ascii(main, "sample")
            time.sleep(0.7)
            key(win32con.VK_RETURN)
            wait_for(lambda: "sample.txt" in json.dumps(saved_session()), "Alula sample.txt tab", 10)
            snap("project")
            resize(main, NARROW)
            snap("narrow")
            resize(main, WIDE)
            key(win32con.VK_F7)
            snap("layout")
            key(win32con.VK_F7)
            key(win32con.VK_CONTROL, ord("P"))
            type_ascii(main, "sample")
            snap("picker")
            key(win32con.VK_ESCAPE)
            key(win32con.VK_F6)
            aux = wait_for(lambda: next(iter(owned_windows(process.pid, "FLUTTER_MULTI_WINDOW_WIN32_WINDOW")), None),
                           "Alula auxiliary window")
            resize(aux, AUXILIARY)
            snap("auxiliary", aux)
            if verify_caption:
                results["auxiliary"]["captionActions"] = exercise_client_caption(aux)
                left, _, right, _ = client(aux)
                width = (right - left) * 96 / USER32.GetDpiForWindow(aux)
                click_logical(aux, width - 153, 17)
                wait_for(lambda: win32gui.GetWindowLong(aux, win32con.GWL_EXSTYLE) & win32con.WS_EX_TOPMOST,
                         "auxiliary pinned", 4)
                click_logical(aux, width - 153, 17)
                wait_for(lambda: not win32gui.GetWindowLong(aux, win32con.GWL_EXSTYLE) & win32con.WS_EX_TOPMOST,
                         "auxiliary unpinned", 4)
                click_logical(aux, width - 23, 17)
                wait_for(lambda: not win32gui.IsWindow(aux), "auxiliary closed", 12)
                wait_for(lambda: "sample.txt" in win32gui.GetWindowText(main), "document back in main window", 12)
                results["auxiliary"]["captionActions"] += ["pin", "unpin", "close", "return document"]

                results["project"]["captionActions"] = exercise_client_caption(main)
                left, _, right, _ = client(main)
                click_logical(main, (right - left) * 96 / USER32.GetDpiForWindow(main) - 23, 17)
                wait_for(lambda: not win32gui.IsWindow(main), "main window closed", 12)
                results["project"]["captionActions"].append("close")
        finally:
            close_process(process)


def collect_reference(reference, temp, workspace, output, results):
    user_data = temp / "reference-profile"
    user = user_data / "User"
    user.mkdir(parents=True)
    settings = {"workbench.colorTheme": "Dark Modern", "workbench.startupEditor": "none",
                "window.zoomLevel": 0, "window.titleBarStyle": "custom", "window.restoreWindows": "none",
                "editor.fontFamily": "monospace", "files.autoSave": "off", "telemetry.telemetryLevel": "off",
                "chat.disableAIFeatures": True, "workbench.welcomePage.experimentalOnboarding": False,
                "security.workspace.trust.enabled": False,
                "workbench.secondarySideBar.defaultVisibility": "hidden"}
    bindings = [{"key": "f6", "command": "workbench.action.moveEditorToNewWindow"},
                {"key": "f7", "command": "workbench.action.toggleSidebarPosition"}]
    for name, data in (("settings", settings), ("keybindings", bindings)):
        (user / f"{name}.json").write_text(json.dumps(data), encoding="utf-8")
    exe = reference / ".build" / "electron" / "Code - OSS.exe"
    with socket.socket() as lock:
        lock.bind(("127.0.0.1", 0))
        port = lock.getsockname()[1]
    endpoint = f"http://127.0.0.1:{port}"
    env = windows_environment(temp / "reference-home")
    env.update(NODE_ENV="development", VSCODE_DEV="1", VSCODE_CLI="1")
    args = [str(exe), str(reference), "--new-window", "--locale=en", "--disable-workspace-trust",
            "--disable-updates", "--skip-release-notes",
            f"--user-data-dir={user_data}", f"--extensions-dir={temp / 'reference-extensions'}",
            f"--remote-debugging-port={port}", "--remote-debugging-address=127.0.0.1"]

    def cdp_started():
        try:
            with urlopen(endpoint + "/json/version", timeout=1) as response:
                return response.status == 200
        except OSError:
            return False

    with (output / "code-oss-run.log").open("wb") as log:
        process = subprocess.Popen(args, cwd=reference, env=env, stdout=log, stderr=log)
        try:
            wait_for(cdp_started, "Code-OSS renderer endpoint", 50)
            with sync_playwright() as playwright:
                browser = playwright.chromium.connect_over_cdp(endpoint, no_defaults=True)
                targets = browser.new_browser_cdp_session()

                def pages():
                    targets.send("Target.getTargets")
                    return [p for c in browser.contexts for p in c.pages]

                page = wait_for(lambda: next((p for p in pages() if "workbench" in p.url), None),
                                "Code-OSS main renderer")
                page.locator(".part.statusbar").wait_for()
                windows = lambda: owned_windows(process.pid, "Chrome_WidgetWin_1")
                main = wait_for(lambda: next((hwnd for hwnd in windows() if win32gui.GetWindowText(hwnd)), None),
                                "Code-OSS main window")

                def snap(state, hwnd=main, renderer=page):
                    results[state] = capture(output, state, "code-oss", hwnd, renderer)

                resize(main, WIDE)
                page.locator(".tabs-container .tab").first.wait_for(state="hidden")
                focus(main)
                key(win32con.VK_CONTROL, win32con.VK_SHIFT, ord("E"))
                page.locator(".part.sidebar").wait_for()
                snap("empty")
                subprocess.Popen([str(exe), str(reference), "--reuse-window", f"--user-data-dir={user_data}",
                                  str(workspace)], cwd=reference, env=env,
                                 stdout=log, stderr=log)
                sample = page.locator('.explorer-folders-view').get_by_text('sample.txt', exact=True)
                sample.dblclick(timeout=45000)
                page.locator('.tabs-container .tab.active[aria-label*="sample.txt"]').wait_for()
                page.locator(".view-line").filter(has_text="Sample workspace").first.wait_for()
                snap("project")
                resize(main, NARROW)
                snap("narrow")
                resize(main, WIDE)
                focus(main)
                key(win32con.VK_F7)
                page.locator(".part.sidebar.right").wait_for()
                snap("layout")
                key(win32con.VK_F7)
                page.locator(".part.sidebar.left").wait_for()
                key(win32con.VK_CONTROL, ord("P"))
                page.locator(".quick-input-widget input:visible").fill("sample")
                page.locator(".quick-input-list .monaco-list-row").get_by_text("sample", exact=False).first.wait_for()
                snap("picker")
                key(win32con.VK_ESCAPE)
                page.locator('.tabs-container .tab.active[aria-label*="sample.txt"]').wait_for()
                page.locator(".view-line").filter(has_text="Sample workspace").first.click()
                previous_pages = set(pages())
                key(win32con.VK_F6)
                child = wait_for(lambda: next((p for p in pages() if p not in previous_pages), None),
                                 "Code-OSS auxiliary renderer")
                child.locator(".monaco-editor").wait_for()
                aux = wait_for(lambda: next((hwnd for hwnd in windows() if hwnd != main
                                            and "sample.txt" in win32gui.GetWindowText(hwnd)), None),
                               "Code-OSS auxiliary window")
                resize(aux, AUXILIARY)
                snap("auxiliary", aux, child)
        finally:
            close_process(process)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--alula", type=Path, required=True, help="Alula Windows release executable")
    parser.add_argument("--reference", type=Path, required=True, help="Built pinned Code-OSS checkout")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--side", choices=("both", "alula", "code-oss"), default="both")
    parser.add_argument("--verify-alula-caption", action="store_true",
                        help="Click the main and auxiliary client window controls after capturing all six states")
    args = parser.parse_args()
    USER32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    USER32.SetThreadDpiAwarenessContext.restype = ctypes.c_void_p
    USER32.SetThreadDpiAwarenessContext(ctypes.c_void_p(-4))
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    ref = args.reference.resolve()
    reference_commit = subprocess.check_output(["git", "-C", str(ref), "rev-parse", "HEAD"], text=True).strip()
    assert reference_commit == REFERENCE_COMMIT
    assert not subprocess.check_output(["git", "-C", str(ref), "status", "--short", "-uno"], text=True).strip()
    fixture = Path(__file__).resolve().parents[2] / "app" / "build"
    fixture.mkdir(parents=True, exist_ok=True)
    os_theme_path = r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, os_theme_path) as theme:
        apps_use_light_theme, _ = winreg.QueryValueEx(theme, "AppsUseLightTheme")
    original_pointer = win32api.GetCursorPos()
    original_foreground = win32gui.GetForegroundWindow()
    try:
        with tempfile.TemporaryDirectory(prefix="visual-26-", dir=fixture, ignore_cleanup_errors=True) as directory:
            temp = Path(directory)
            workspace = temp / "visual-fixture"
            workspace.mkdir()
            (workspace / "sample.txt").write_bytes(b"Sample workspace\nSecond line\n")
            (workspace / "notes.txt").write_bytes(b"Notes for the visual fixture.\n")
            captures = [("alula", collect_alula, args.alula.resolve()), ("code-oss", collect_reference, ref)]
            for side, collect, application in captures:
                if args.side not in (side, "both"):
                    continue
                results = {"referenceCommit": reference_commit,
                           "alulaCommit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                           "alulaExeSha256": sha256(args.alula.read_bytes()).hexdigest() if side == "alula" else None,
                           "referenceElectronSha256": sha256((ref / ".build/electron/Code - OSS.exe").read_bytes()).hexdigest(),
                           "os": platform.platform(), "osThemeAppsUseLightTheme": apps_use_light_theme,
                           "desktopPixels": [USER32.GetSystemMetrics(0), USER32.GetSystemMetrics(1)],
                           "fixtureSha256": {p.name: sha256(p.read_bytes()).hexdigest() for p in sorted(workspace.iterdir())},
                           "captures": {}}
                try:
                    if side == "alula":
                        collect(application, temp, workspace, output, results["captures"],
                                verify_caption=args.verify_alula_caption)
                    else:
                        collect(application, temp, workspace, output, results["captures"])
                finally:
                    results["fixtureUnchanged"] = all(
                        sha256((workspace / name).read_bytes()).hexdigest() == before
                        for name, before in results["fixtureSha256"].items())
                    (output / f"{side}-capture.json").write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
    finally:
        win32api.SetCursorPos(original_pointer)
        if original_foreground and win32gui.IsWindow(original_foreground):
            try:
                win32gui.SetForegroundWindow(original_foreground)
            except win32gui.error:
                pass


if __name__ == "__main__":
    main()
