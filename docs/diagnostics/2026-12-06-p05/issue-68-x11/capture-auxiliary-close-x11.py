"""Exercise the X11 auxiliary editor close paths and check the engine log."""

import argparse
from functools import partial
from hashlib import sha256
import importlib.util
import json
from pathlib import Path
import re
import sys
import time


FIXED_REFERENCE = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
SHADER_WARNING = "Failed to cleanup compositor shaders, unable to make OpenGL context current"
FATAL_X11 = re.compile(r"BadAccess|X Window System error|request_code\s+150\s+\(GLX\)")


def capture_close_paths(visual, capture, checkpoints, env, out, side, state,
                        window, dimensions, results, renderer=None):
    capture(env, out, side, state, window, dimensions, results, renderer)
    if state != "auxiliary":
        return

    pid = visual.xdo(env, "getwindowpid", window)

    def owned():
        return visual.xdo(env, "search", "--onlyvisible", "--pid", pid).splitlines()

    main = next(w for w in owned() if w != window
                and "Alula Code" in visual.xdo(env, "getwindowname", w))
    visual.xdo(env, "windowactivate", "--sync", window)
    visual.key(env, "Alt+F4")
    visual.wait_for(lambda: window not in owned() and main in owned(),
                    "Alt+F4 closes auxiliary")
    checkpoints.append("altF4Close")

    visual.xdo(env, "windowactivate", "--sync", main)
    visual.key(env, "ctrl+p")
    time.sleep(0.5)
    visual.type_text(env, "sample")
    time.sleep(0.8)
    visual.key(env, "Return")
    time.sleep(0.5)
    visual.key(env, "F6")
    second = visual.wait_for(lambda: next((w for w in owned() if w not in (main, window)), None),
                             "second auxiliary opens")
    visual.size(env, second, *visual.AUXILIARY)
    time.sleep(1)
    capture(env, out, side, "reopenedAuxiliary", second, dimensions, results)
    if results["auxiliary"]["pngSha256"] != results["reopenedAuxiliary"]["pngSha256"]:
        raise AssertionError("Reopened auxiliary pixels differ from the original")
    checkpoints.append("reopenAndDraw")

    document = Path(env["HOME"]).parent / "visual-fixture" / "sample.txt"
    original = document.read_bytes()
    marker = "issue68-handoff"
    visual.xdo(env, "mousemove", "--window", second, 115, 110, "click", 1)
    visual.key(env, "ctrl+End")
    visual.type_text(env, marker)
    time.sleep(0.4)
    if document.read_bytes() != original:
        raise AssertionError("Auxiliary edit reached disk before main saved")
    visual.xdo(env, "mousemove", "--window", second, dimensions[0] - 16, 17, "click", 1)
    visual.wait_for(lambda: second not in owned() and main in owned(),
                    "title bar closes auxiliary")
    checkpoints.append("titleBarClose")

    visual.xdo(env, "windowactivate", "--sync", main)
    visual.key(env, "ctrl+s")
    visual.wait_for(lambda: document.read_bytes() == original + marker.encode(),
                    "main saves the returned edit", timeout=10)
    checkpoints.append("returnUnsavedEditAndSave")
    capture(env, out, side, "mainResponsiveAfterClose", main, visual.WIDE, results)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--display-number", type=int, required=True)
    parser.add_argument("--alula-commit", required=True)
    args = parser.parse_args()

    diagnostics = Path(__file__).resolve().parents[2]
    harness = (
        diagnostics / "2026-12-03-p05" / "issue-26-visual" / "linux"
        / "capture-workbench-x11.py"
    )
    spec = importlib.util.spec_from_file_location("workbench_x11", harness)
    visual = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(visual)
    args.side = "alula"
    args.reference_commit = FIXED_REFERENCE
    checkpoints = []
    visual.capture = partial(capture_close_paths, visual, visual.capture, checkpoints)
    visual.run(args)

    out = args.output.resolve()
    engine_log = (out / "alula-run.log").read_text(encoding="utf-8", errors="replace")
    engine = args.executable.resolve().parent / "lib" / "libflutter_linux_gtk.so"
    summary = {
        "alulaCommit": args.alula_commit,
        "checkpoints": checkpoints,
        "engineSha256": sha256(engine.read_bytes()).hexdigest(),
        "shaderCleanupWarnings": engine_log.count(SHADER_WARNING),
        "fatalX11Log": bool(FATAL_X11.search(engine_log)),
    }
    report = json.dumps(summary, indent=2) + "\n"
    (out / "auxiliary-close-result.json").write_text(report, encoding="utf-8")
    print(report, end="")
    return int(summary["shaderCleanupWarnings"] > 0 or summary["fatalX11Log"])


if __name__ == "__main__":
    sys.exit(main())
