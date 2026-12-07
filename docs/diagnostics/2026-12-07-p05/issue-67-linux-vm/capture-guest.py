"""Issue #67: guest variant of the Issue #26 six-state capture.

Usage: capture-guest.py <capture-workbench-x11.py> <alula|code-oss> <exe> <out> [same options]

Reuses the pinned script's display setup, fixture, geometry and capture code.
On the Hyper-V guest's private Xvfb, keystrokes sent without an explicit
target and the F8 folder dialog were unreliable, so this variant:
  * activates the main window before every key press and sends the F6/F7
    bindings as ctrl+alt+6/7 on both sides;
  * waits up to 120 s per step;
  * for Alula, captures `empty` from a launch without a folder, then opens the
    fixture through the normal workspace launch entry (as Code-OSS does with a
    second `--reuse-window` launch) and opens the auxiliary window from the
    editor tab menu instead of F6.
"""

import json
import sys
import time
from pathlib import Path

script = Path(sys.argv[1]).resolve()
sys.argv = [str(script), *sys.argv[2:]]
source = script.read_text(encoding="utf-8")
source = source.replace("def wait_for(value, description, timeout=40):",
                        "def wait_for(value, description, timeout=120):")
main_marker = 'if __name__ == "__main__":'
namespace = {"__name__": "capture_guest", "__file__": str(script)}
exec(compile(source[:source.index(main_marker)], str(script), "exec"), namespace)

_key = namespace["key"]
_main = {"window": None}

# On the guest's Xvfb, synthetic F6/F7 presses reached neither application's
# user bindings (Code-OSS also loads a Windows build of native-keymap in this
# checkout). Both sides bind the same commands to modifier chords instead.
CHORDS = {"F6": "ctrl+alt+6", "F7": "ctrl+alt+7"}
namespace["BINDINGS"] = [
    {"key": CHORDS[b["key"].upper()], "command": b["command"]}
    for b in namespace["BINDINGS"]
]


def key(env, *keys):
    if _main["window"]:
        namespace["xdo"](env, "windowactivate", "--sync", _main["window"])
    keys = tuple(CHORDS.get(k, k) for k in keys)
    _key(env, *keys)


namespace["key"] = key
_size = namespace["size"]


def size(env, window, width, height):
    if _main["window"] is None:
        _main["window"] = window
    _size(env, window, width, height)


namespace["size"] = size


def run_alula(exe, setup, workspace, out, env, results):
    ns = namespace
    home = setup / "alula-home"
    (home / ".alula").mkdir(parents=True)
    (home / ".alula" / "keybindings.json").write_text(json.dumps(ns["BINDINGS"]), encoding="utf-8")
    env = dict(env, HOME=str(home))

    def main_window(process):
        return ns["wait_for"](lambda: next((w for w in ns["windows"](env, process)
                                            if "Alula Code" in ns["xdo"](env, "getwindowname", w)), None),
                              "Alula native main window")

    with ns["launched"]([exe, "--custom-titlebar"], out / "alula-run-empty.log", env, exe.parent) as process:
        main = main_window(process)
        _main["window"] = main
        size(env, main, *ns["WIDE"])
        time.sleep(2)
        key(env, "ctrl+w")
        ns["capture"](env, out, "alula", "empty", main, ns["WIDE"], results)

    launch = {"path": str(workspace), "kind": "workspace", "session": str(setup / "session.json"),
              "chrome": "--custom-titlebar"}
    env = dict(env, ALULA_WORKBENCH_WINDOW_OPEN=json.dumps(launch))
    with ns["launched"]([exe, "--custom-titlebar"], out / "alula-run.log", env, exe.parent) as process:
        main = main_window(process)
        _main["window"] = main

        def snap(state, dimensions=ns["WIDE"], window=main):
            ns["capture"](env, out, "alula", state, window, dimensions, results)

        size(env, main, *ns["WIDE"])
        time.sleep(3)
        key(env, "ctrl+p")
        time.sleep(0.6)
        ns["type_text"](env, "sample")
        time.sleep(1)
        key(env, "Return")
        time.sleep(1)
        snap("project")
        size(env, main, *ns["NARROW"])
        snap("narrow", ns["NARROW"])
        size(env, main, *ns["WIDE"])
        key(env, "F7")
        time.sleep(0.6)
        snap("layout")
        key(env, "F7")
        time.sleep(0.6)
        key(env, "ctrl+p")
        time.sleep(0.6)
        ns["type_text"](env, "sample")
        time.sleep(1)
        snap("picker")
        key(env, "Escape")
        time.sleep(0.4)
        ns["xdo"](env, "mousemove", "--window", main, 405, 51, "click", 3)
        time.sleep(0.6)
        ns["xdo"](env, "mousemove", "--window", main, 457, 340, "click", 1)
        aux = ns["wait_for"](lambda: next((w for w in ns["windows"](env, process) if w != main), None),
                             "Alula native auxiliary window")
        time.sleep(3)
        _size(env, aux, *ns["AUXILIARY"])
        time.sleep(1)
        snap("auxiliary", ns["AUXILIARY"], aux)


namespace["run_alula"] = run_alula
parser_source = source[source.index(main_marker):].replace(main_marker, "if True:")
exec(compile(parser_source, str(script), "exec"), namespace)
