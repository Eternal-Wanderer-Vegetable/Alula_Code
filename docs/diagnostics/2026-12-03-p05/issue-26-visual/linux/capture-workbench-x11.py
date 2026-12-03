"""Capture the six Issue #26 scenarios on an isolated Linux X11 display."""

import argparse
from contextlib import contextmanager
from hashlib import sha256
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
import time


WIDE = (1200, 760)
NARROW = (680, 600)
AUXILIARY = (780, 560)
CAPTURE = Path(__file__).with_name("capture-x11.py")
FIXTURE = {"sample.txt": b"Sample workspace\nSecond line\n",
           "notes.txt": b"Notes for the visual fixture.\n"}
BINDINGS = [
    {"key": "f6", "command": "workbench.action.moveEditorToNewWindow"},
    {"key": "f7", "command": "workbench.action.toggleSidebarPosition"},
]
REFERENCE_SETTINGS = {
    "workbench.colorTheme": "Dark Modern",
    "workbench.startupEditor": "none",
    "workbench.secondarySideBar.defaultVisibility": "hidden",
    "window.titleBarStyle": "custom",
    "window.zoomLevel": 0,
    "window.restoreWindows": "none",
    "editor.fontFamily": "monospace",
    "security.workspace.trust.enabled": False,
    "files.autoSave": "off",
    "telemetry.telemetryLevel": "off",
    "chat.disableAIFeatures": True,
    "workbench.welcomePage.experimentalOnboarding": False,
}
REFERENCE_SNAPSHOT = """
(() => {
    const selectors = {
        title: '.part.titlebar',
        activity: '.part.activitybar',
        sidebar: '.part.sidebar',
        secondarySidebar: '.part.auxiliarybar',
        status: '.part.statusbar',
        editor: '.part.editor',
        tabs: '.tabs-container',
        breadcrumbs: '.breadcrumbs-control',
        lines: '.monaco-editor .view-lines',
        picker: '.quick-input-widget',
        pickerRow: '.quick-input-list .monaco-list-row:not(.quick-input-list-separator)'
    };
    function box(selector) {
        const el = document.querySelector(selector);
        if (!el?.checkVisibility()) return null;
        const {left, top, right, bottom, width, height} = el.getBoundingClientRect();
        if (!width || !height) return null;
        const style = getComputedStyle(el);
        return {box: [left, top, right, bottom], font: style.fontFamily,
                fontSize: style.fontSize, background: style.backgroundColor};
    }
    return {
        dpr: devicePixelRatio, viewport: [innerWidth, innerHeight], language: navigator.language,
        title: document.title, classes: document.querySelector('.monaco-workbench')?.className,
        lineText: document.querySelector('.view-line')?.textContent,
        sidebarRight: document.querySelector('.part.sidebar')?.classList.contains('right'),
        pickerValue: document.querySelector('.quick-input-widget input')?.value,
        welcome: Boolean(document.querySelector('.gettingStartedContainer')?.checkVisibility()),
        visibleDialogs: [...document.querySelectorAll('.monaco-dialog-box')]
            .filter(x => x.checkVisibility()).map(x => x.innerText),
        boxes: Object.fromEntries(Object.entries(selectors).map(([key, selector]) => [key, box(selector)]))
    };
})()
"""
QUERY_RENDERERS = """
const endpoint = process.argv[1];
const expression = process.argv[2];
const targets = await (await fetch(endpoint + '/json/list')).json();
const results = await Promise.all(targets.filter(t => t.type === 'page').map(t =>
    new Promise((resolve, reject) => {
        const websocket = new WebSocket(t.webSocketDebuggerUrl);
        const timer = setTimeout(() => { websocket.close(); reject(new Error('CDP timeout')); }, 3000);
        websocket.addEventListener('open', () => websocket.send(JSON.stringify({
            id: 1, method: 'Runtime.evaluate', params: {expression, returnByValue: true}
        })));
        websocket.addEventListener('message', ({data}) => {
            const message = JSON.parse(data);
            if (message.id !== 1) return;
            clearTimeout(timer);
            websocket.close();
            resolve({id: t.id, ...message.result?.result?.value});
        });
        websocket.addEventListener('error', error => { clearTimeout(timer); reject(error); });
    })
));
console.log(JSON.stringify(results));
"""


def output(args, env, timeout=8):
    return subprocess.check_output(args, text=True, env=env, timeout=timeout,
                                   stderr=subprocess.PIPE).strip()


@contextmanager
def launched(args, log, env=None, cwd=None):
    with log.open("w", encoding="utf-8") as stream:
        process = subprocess.Popen(args, cwd=cwd, env=env, stdout=stream,
                                   stderr=subprocess.STDOUT, start_new_session=True)
        try:
            yield process
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait(5)


def wait_for(value, description, timeout=40):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            result = value()
            if result:
                return result
        except (subprocess.SubprocessError, OSError):
            pass
        time.sleep(0.3)
    raise TimeoutError(description)


def xdo(env, *args):
    return output(["xdotool", *map(str, args)], env)


def windows(env, process):
    return xdo(env, "search", "--onlyvisible", "--pid", process.pid).splitlines()


def size(env, window, width, height):
    xdo(env, "windowactivate", "--sync", window)
    xdo(env, "windowmove", window, 60, 60)
    xdo(env, "windowsize", "--sync", window, width, height)


def key(env, *keys):
    xdo(env, "key", "--clearmodifiers", *keys)


def type_text(env, text):
    xdo(env, "type", "--clearmodifiers", "--delay", 25, "--", text)


def capture(env, out, side, state, window, dimensions, results, renderer=None):
    xdo(env, "windowactivate", "--sync", window)
    xdo(env, "mousemove", 12, 12)
    time.sleep(0.7)
    target = out / f"{state}.{side}.png"
    output([sys.executable, CAPTURE, window, *map(str, dimensions), target], env)
    result = {"clientPixels": dimensions, "dpi": 96, "window": window,
              "title": xdo(env, "getwindowname", window), "pngSha256": sha256(target.read_bytes()).hexdigest()}
    if renderer:
        state_info = renderer()
        if state_info.get("visibleDialogs") or state_info.get("viewport") != list(dimensions):
            raise RuntimeError(f"Unexpected reference state: {state_info}")
        result["renderer"] = state_info
    results[state] = result
    print(f"Captured {target.name} at {dimensions[0]} x {dimensions[1]}", flush=True)


def run_reference(exe, root, setup, workspace, out, env, results, only_empty):
    profile = setup / "reference-profile"
    user = profile / "User"
    user.mkdir(parents=True)
    for name, data in [("settings", REFERENCE_SETTINGS), ("keybindings", BINDINGS)]:
        (user / f"{name}.json").write_text(json.dumps(data), encoding="utf-8")
    env = dict(env, VSCODE_DEV="1", VSCODE_CLI="1", NODE_ENV="development")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    endpoint = f"http://127.0.0.1:{port}"
    params = [exe, ".", "--no-sandbox", "--disable-gpu", "--ozone-platform=x11", "--disable-dev-shm-usage",
              "--no-proxy-server", "--force-device-scale-factor=1", "--disable-extension=vscode.vscode-api-tests",
              "--disable-updates", "--disable-workspace-trust", "--skip-release-notes", "--locale=en",
              f"--user-data-dir={profile}", f"--extensions-dir={setup / 'extensions'}"]
    with launched([*params, f"--remote-debugging-port={port}", "--new-window"],
                  out / "code-oss-run.log", env, root) as process:
        def query(predicate, description):
            def matching():
                data = output(["node", "--input-type=module", "-e", QUERY_RENDERERS,
                               endpoint, REFERENCE_SNAPSHOT], env)
                return next((item for item in json.loads(data) if predicate(item)), None)
            return wait_for(matching, description, 65)

        initial = query(lambda item: not item.get("welcome") and item.get("boxes", {}).get("status"),
                        "Code-OSS empty workbench")
        main_id = initial["id"]
        main = wait_for(lambda: next((w for w in windows(env, process)
                                      if "Code - OSS" in xdo(env, "getwindowname", w)), None),
                        "Code-OSS native main window")

        def snap(state, dimensions=WIDE, window=main, renderer_id=main_id):
            capture(env, out, "code-oss", state, window, dimensions, results,
                    lambda: query(lambda item: item["id"] == renderer_id, state))

        size(env, main, *WIDE)
        if not initial["boxes"]["sidebar"]:
            key(env, "ctrl+shift+e")
            query(lambda item: item["id"] == main_id and item.get("boxes", {}).get("sidebar"),
                  "reference Explorer in empty workbench")
        snap("empty")
        if only_empty:
            return
        with launched([*params, "--reuse-window", workspace, workspace / "sample.txt"],
                      setup / "open-reference.log", env, root):
            query(lambda item: "Sample" in (item.get("lineText") or ""), "reference sample.txt")
        snap("project")
        size(env, main, *NARROW)
        snap("narrow", NARROW)
        size(env, main, *WIDE)
        key(env, "F7")
        query(lambda item: item.get("sidebarRight"), "reference right sidebar")
        snap("layout")
        key(env, "F7")
        query(lambda item: item.get("sidebarRight") is False, "reference left sidebar")
        key(env, "ctrl+p")
        query(lambda item: item.get("boxes", {}).get("picker"), "reference picker focus")
        type_text(env, "sample")
        query(lambda item: item.get("pickerValue") == "sample" and item["boxes"]["pickerRow"],
              "reference visible file picker result")
        snap("picker")
        key(env, "Escape", "F6")
        child = query(lambda item: item["id"] != main_id and "Sample" in (item.get("lineText") or ""),
                      "reference auxiliary renderer")
        aux = wait_for(lambda: next((w for w in windows(env, process)
                                     if w != main and "sample.txt" in xdo(env, "getwindowname", w)), None),
                       "reference native auxiliary window")
        size(env, aux, *AUXILIARY)
        snap("auxiliary", AUXILIARY, aux, child["id"])


def run_alula(exe, setup, workspace, out, env, results):
    alula_profile = setup / "alula-home"
    overrides = alula_profile / ".alula"
    overrides.mkdir(parents=True)
    bindings = [*BINDINGS, {"key": "f8", "command": "file.openFolder"}]
    (overrides / "keybindings.json").write_text(json.dumps(bindings), encoding="utf-8")
    env = dict(env, HOME=str(alula_profile))
    with launched([exe, "--custom-titlebar"], out / "alula-run.log", env, exe.parent) as process:
        main = wait_for(lambda: next((w for w in windows(env, process)
                                      if "Alula Code" in xdo(env, "getwindowname", w)), None),
                        "Alula native main window")

        def snap(state, dimensions=WIDE, window=main):
            capture(env, out, "alula", state, window, dimensions, results)

        size(env, main, *WIDE)
        time.sleep(2)
        key(env, "ctrl+w")
        snap("empty")
        key(env, "F8")
        time.sleep(0.4)
        key(env, "ctrl+a")
        type_text(env, str(workspace))
        key(env, "Tab", "Tab", "Return")
        time.sleep(1)
        key(env, "ctrl+p")
        time.sleep(0.45)
        type_text(env, "sample")
        time.sleep(0.8)
        key(env, "Return")
        snap("project")
        size(env, main, *NARROW)
        snap("narrow", NARROW)
        size(env, main, *WIDE)
        key(env, "F7")
        snap("layout")
        key(env, "F7")
        time.sleep(0.3)
        key(env, "ctrl+p")
        time.sleep(0.45)
        type_text(env, "sample")
        snap("picker")
        key(env, "Escape", "F6")
        aux = wait_for(lambda: next((w for w in windows(env, process) if w != main), None),
                       "Alula native auxiliary window")
        time.sleep(3)
        size(env, aux, *AUXILIARY)
        time.sleep(1)
        snap("auxiliary", AUXILIARY, aux)


def run(args):
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    inherited = dict(os.environ)
    for key_name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"):
        inherited.pop(key_name, None)
    results = {"alulaCommit": args.alula_commit, "referenceCommit": args.reference_commit,
               "referenceSettings": REFERENCE_SETTINGS if args.side == "code-oss" else None,
               "desktopPixels": [1600, 1000], "dpi": 96, "dpr": 1, "capture": "Xvfb/xwd client area",
               "fixtureSha256": {name: sha256(data).hexdigest() for name, data in FIXTURE.items()},
               "executableSha256": sha256(args.executable.read_bytes()).hexdigest(), "captures": {}}
    with TemporaryDirectory(prefix="issue26-visual-linux-") as tmp:
        setup = Path(tmp)
        workspace = setup / "visual-fixture"
        workspace.mkdir()
        for name, data in FIXTURE.items():
            (workspace / name).write_bytes(data)
        runtime = setup / "runtime"
        runtime.mkdir(mode=0o700)
        display = f":{args.display_number}"
        env = dict(inherited, DISPLAY=display, GDK_BACKEND="x11", GDK_SCALE="1",
                           GDK_DPI_SCALE="1", GTK_THEME="Adwaita:dark", LIBGL_ALWAYS_SOFTWARE="1",
                           XDG_RUNTIME_DIR=str(runtime), LANG="C.UTF-8", LANGUAGE="en_US", LC_ALL="C.UTF-8")
        probe = ["xprop", "-root", "_NET_SUPPORTING_WM_CHECK"]
        if subprocess.run(probe, env=env, capture_output=True).returncode == 0:
            raise RuntimeError(f"Refusing to use occupied display {display}")
        xvfb = ["Xvfb", display, "-screen", "0", "1600x1000x24", "-dpi", "96", "-nolisten", "tcp"]
        with launched(xvfb, out / f"{args.side}-xvfb.log") as server:
            wait_for(lambda: server.poll() is None and output(["xdpyinfo"], env), "private Xvfb")
            with launched(["xfwm4", "--compositor=off"], out / f"{args.side}-xfwm4.log", env):
                wait_for(lambda: "_NET_SUPPORTING_WM_CHECK(WINDOW)" in output(probe, env), "private Xfwm4")
                results["kernel"] = output(["uname", "-r"], env)
                results["fonts"] = {name: output(["fc-match", name], env)
                                    for name in ("monospace", "sans-serif", "system-ui")}
                results["x11Environment"] = {name: env.get(name) for name in
                    ("DISPLAY", "GDK_BACKEND", "GDK_SCALE", "GDK_DPI_SCALE", "GDK_GL",
                     "GTK_THEME", "LIBGL_ALWAYS_SOFTWARE", "LANG", "LANGUAGE", "LC_ALL")}
                try:
                    if args.side == "code-oss":
                        run_reference(args.executable.resolve(), args.reference_root.resolve(),
                                      setup, workspace, out, env, results["captures"], args.only_empty)
                    else:
                        run_alula(args.executable.resolve(), setup, workspace, out, env, results["captures"])
                finally:
                    results["alulaEngineSwitches"] = {
                        key: value for key, value in env.items() if key.startswith("FLUTTER_ENGINE_SWITCH")
                    }
                    results["fixtureAfterCaptureSha256"] = {
                        path.name: sha256(path.read_bytes()).hexdigest() for path in sorted(workspace.iterdir())}
                    (out / f"{args.side}-capture.json").write_text(
                        json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("side", choices=("alula", "code-oss"))
    parser.add_argument("executable", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--reference-root", type=Path)
    parser.add_argument("--display-number", type=int, required=True)
    parser.add_argument("--only-empty", action="store_true", help="Capture only the reference empty workbench")
    parser.add_argument("--alula-commit", required=True)
    parser.add_argument("--reference-commit", required=True)
    run(parser.parse_args())
