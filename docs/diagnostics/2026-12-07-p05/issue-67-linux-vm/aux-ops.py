"""Issue #67: drag and edge-resize an Alula auxiliary window on X11.

Usage: aux-ops.py <capture-workbench-x11.py> <alula_app> <out> <display> <alula-commit>
Opens the fixture's sample.txt in a new window from the editor tab menu (the
same route as the #68 close probe), then drives the pointer with xdotool and
reads the window geometry back from the X server after each step.
"""

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

script, exe, out, display, commit = sys.argv[1:6]
visual_globals = {"__name__": "visual", "__file__": script}
exec(Path(script).read_text(), visual_globals)
visual = type("V", (), visual_globals)


def geometry(env, window):
    text = visual.xdo(env, "getwindowgeometry", window)
    x, y = map(int, re.search(r"Position: (-?\d+),(-?\d+)", text).groups())
    w, h = map(int, re.search(r"Geometry: (\d+)x(\d+)", text).groups())
    return {"x": x, "y": y, "width": w, "height": h}


STEPS = 12


def tracked(delta):
    """Displacement expected once the gesture starts on the first motion event.

    The window manager anchors a move/resize at the pointer position of the
    first motion step, then follows the pointer 1:1.
    """
    return delta - int(delta / STEPS)


def drag(env, window, start, delta, steps=STEPS):
    gx = geometry(env, window)
    sx, sy = gx["x"] + start[0], gx["y"] + start[1]
    visual.xdo(env, "mousemove", sx, sy)
    time.sleep(0.2)
    visual.xdo(env, "mousedown", 1)
    for i in range(1, steps + 1):
        visual.xdo(env, "mousemove", sx + delta[0] * i // steps, sy + delta[1] * i // steps)
        time.sleep(0.04)
    # Hold at the target and repeat the last position so the window manager
    # applies the final motion before the button is released.
    time.sleep(0.6)
    visual.xdo(env, "mousemove", sx + delta[0], sy + delta[1])
    time.sleep(0.6)
    visual.xdo(env, "mouseup", 1)
    time.sleep(1.0)


def main():
    outdir = Path(out).resolve()
    outdir.mkdir(parents=True, exist_ok=True)
    result = {"alulaCommit": commit, "display": f":{display}", "steps": []}
    env = dict(os.environ)
    for k in ("HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"):
        env.pop(k, None)
    from tempfile import TemporaryDirectory
    with TemporaryDirectory(prefix="issue67-aux-") as tmp:
        setup = Path(tmp)
        workspace = setup / "visual-fixture"
        workspace.mkdir()
        for name, data in visual.FIXTURE.items():
            (workspace / name).write_bytes(data)
        runtime = setup / "runtime"
        runtime.mkdir(mode=0o700)
        env.update(DISPLAY=f":{display}", GDK_BACKEND="x11", GDK_SCALE="1", GDK_DPI_SCALE="1",
                   GTK_THEME="Adwaita:dark", LIBGL_ALWAYS_SOFTWARE="1", XDG_RUNTIME_DIR=str(runtime),
                   LANG="C.UTF-8", LC_ALL="C.UTF-8")
        home = setup / "alula-home"
        (home / ".alula").mkdir(parents=True)
        (home / ".alula" / "keybindings.json").write_text(json.dumps(visual.BINDINGS))
        launch = {"path": str(workspace), "kind": "workspace", "session": str(setup / "session.json"),
                  "chrome": "--custom-titlebar"}
        env.update(HOME=str(home), ALULA_WORKBENCH_WINDOW_OPEN=json.dumps(launch))
        xvfb = ["Xvfb", f":{display}", "-screen", "0", "1600x1000x24", "-dpi", "96", "-nolisten", "tcp"]
        with visual.launched(xvfb, outdir / "xvfb.log"):
            visual.wait_for(lambda: visual.output(["xdpyinfo"], env), "Xvfb")
            with visual.launched(["xfwm4", "--compositor=off"], outdir / "wm.log", env):
                time.sleep(1.5)
                result["windowManager"] = visual.output(["xprop", "-root", "_NET_SUPPORTING_WM_CHECK"], env)
                with visual.launched([exe, "--custom-titlebar"], outdir / "alula-run.log", env,
                                     str(Path(exe).parent)) as proc:
                    main_w = visual.wait_for(lambda: next((w for w in visual.windows(env, proc)
                        if "Alula Code" in visual.xdo(env, "getwindowname", w)), None), "Alula main window", 120)
                    visual.size(env, main_w, *visual.WIDE)
                    time.sleep(2)
                    visual.key(env, "ctrl+p"); time.sleep(0.5)
                    visual.type_text(env, "sample"); time.sleep(0.8)
                    visual.key(env, "Return"); time.sleep(0.5)
                    visual.xdo(env, "mousemove", "--window", main_w, 405, 51, "click", 3); time.sleep(0.6)
                    visual.xdo(env, "mousemove", "--window", main_w, 457, 340, "click", 1)
                    aux = visual.wait_for(lambda: next((w for w in visual.windows(env, proc) if w != main_w), None),
                                          "auxiliary window", 60)
                    visual.size(env, aux, *visual.AUXILIARY)
                    time.sleep(2)

                    def step(name, check):
                        g = geometry(env, aux)
                        ok = check(g)
                        result["steps"].append({"step": name, "geometry": g, "pass": ok})
                        print(f"{'PASS' if ok else 'FAIL'} {name} {g}", flush=True)
                        return g

                    g0 = step("initial", lambda g: (g["width"], g["height"]) == visual.AUXILIARY)
                    visual.capture(env, outdir, "alula", "aux-initial", aux, visual.AUXILIARY, {})
                    # Title-bar drag: custom chrome, empty strip right of the tab row.
                    drag(env, aux, (600, 14), (160, 110))
                    g1 = step("titlebar drag +160,+110",
                              lambda g: abs(g["x"] - g0["x"] - tracked(160)) <= 2 and abs(g["y"] - g0["y"] - tracked(110)) <= 2
                              and (g["width"], g["height"]) == (g0["width"], g0["height"]))
                    # Bottom-right edge resize from the outermost client pixel.
                    drag(env, aux, (g1["width"] - 2, g1["height"] - 2), (90, 70))
                    g2 = step("bottom-right edge resize +90,+70",
                              lambda g: abs(g["width"] - g1["width"] - tracked(90)) <= 2 and abs(g["height"] - g1["height"] - tracked(70)) <= 2)
                    # Right edge only.
                    drag(env, aux, (g2["width"] - 2, g2["height"] // 2), (-120, 0))
                    step("right edge resize -120",
                         lambda g: abs(g["width"] - g2["width"] - tracked(-120)) <= 2 and abs(g["height"] - g2["height"]) <= 2)
                    w, h = geometry(env, aux)["width"], geometry(env, aux)["height"]
                    visual.capture(env, outdir, "alula", "aux-after-resize", aux, (w, h), {})
                    result["alive"] = proc.poll() is None
    (outdir / "aux-ops.json").write_text(json.dumps(result, indent=2) + "\n")
    print("ALIVE" if result.get("alive") else "DIED", flush=True)


main()
