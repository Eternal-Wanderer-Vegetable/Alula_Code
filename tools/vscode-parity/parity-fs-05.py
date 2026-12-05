"""Run the FS-05 fixture against the pinned Code-OSS desktop Explorer."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


PINNED = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
FIXTURE = Path(__file__).parent / "fixtures/fs-05/navigation.json"


def run(exe, reference, fixture):
    modifier = "Meta" if sys.platform == "darwin" else "Control"
    with tempfile.TemporaryDirectory(prefix="alula-fs05-") as scratch:
        temp = Path(scratch)
        workspace = temp / "workspace"
        for file in fixture["files"]:
            path = workspace / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(file, encoding="utf-8")

        user = temp / "profile/User"
        user.mkdir(parents=True)
        settings = {
            "chat.disableAIFeatures": True,
            "explorer.autoReveal": False,
            "explorer.compactFolders": False,
            "security.workspace.trust.enabled": False,
            "telemetry.telemetryLevel": "off",
            "window.restoreWindows": "none",
            "workbench.secondarySideBar.defaultVisibility": "hidden",
            "workbench.startupEditor": "none",
            "workbench.welcomePage.experimentalOnboarding": False,
        }
        (user / "settings.json").write_text(json.dumps(settings), encoding="utf-8")
        command = [
            str(exe), str(reference), str(workspace), "--locale=en",
            "--disable-extensions", "--disable-updates", "--skip-release-notes",
            f"--user-data-dir={user.parent}", f"--extensions-dir={temp / 'extensions'}",
            "--remote-debugging-port=0", "--remote-debugging-address=127.0.0.1",
        ]
        env = dict(os.environ, NODE_ENV="development", VSCODE_DEV="1", VSCODE_CLI="1")
        for key, name in (("HOME", "home"), ("USERPROFILE", "home"),
                          ("APPDATA", "roaming"), ("LOCALAPPDATA", "local")):
            directory = temp / name
            directory.mkdir(exist_ok=True)
            env[key] = str(directory)
        with (temp / "desktop.log").open("w+b") as log:
            process = subprocess.Popen(
                command, cwd=reference, stdout=log, stderr=log, env=env,
            )
            try:
                port = wait_for_port(process, user.parent / "DevToolsActivePort")
                with sync_playwright() as playwright:
                    browser = playwright.chromium.connect_over_cdp(
                        f"http://127.0.0.1:{port}", no_defaults=True,
                    )
                    pages = browser.contexts[0]
                    page = next((page for page in pages.pages if "workbench" in page.url), None)
                    if page is None:
                        page = pages.wait_for_event(
                            "page", predicate=lambda page: "workbench" in page.url, timeout=30000,
                        )
                    tree = page.locator(".explorer-folders-view")
                    expect(tree.get_by_text(fixture["folder"], exact=True)).to_be_visible(timeout=45000)
                    checks = 0
                    for step in fixture["steps"]:
                        if "pause" in step:
                            page.wait_for_timeout(step["pause"])
                            continue
                        if "key" in step:
                            page.keyboard.press(step["key"].replace("Mod", modifier))
                        elif "click" in step:
                            modifiers = [step["modifier"].replace("Mod", modifier)] if "modifier" in step else []
                            tree.get_by_text(step["click"], exact=True).click(modifiers=modifiers)
                        elif "write" in step:
                            (workspace / step["write"]).write_text("new", encoding="utf-8")
                            expect(tree.get_by_text(step["write"], exact=True)).to_be_visible()
                        elif "remove" in step:
                            (workspace / step["remove"]).unlink()
                            expect(tree.get_by_text(step["remove"], exact=True)).to_have_count(0)
                        check_step(tree, fixture["folder"], step)
                        checks += 1
                    return checks
            except Exception:
                log.seek(0)
                print(log.read().decode(errors="replace")[-4000:], file=sys.stderr)
                raise
            finally:
                if sys.platform == "win32":
                    subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"], capture_output=True)
                else:
                    process.terminate()
                process.wait(timeout=15)


def wait_for_port(process, port_file):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline and process.poll() is None:
        if port_file.is_file():
            return int(port_file.read_text(encoding="utf-8").splitlines()[0])
        time.sleep(0.1)
    raise RuntimeError("Code-OSS did not publish its renderer debugging port")


def check_step(tree, folder, step):
    rows = tree.locator(".monaco-list-row")
    expect(tree.locator(".monaco-list-row.focused")).to_have_count(
        0 if step["focus"] is None else 1,
    )
    if step["focus"] is not None:
        expect(tree.locator(".monaco-list-row.focused")).to_have_attribute("aria-label", step["focus"])
    selected = rows.evaluate_all(
        """rows => rows.filter(row => row.getAttribute('aria-selected') === 'true')
                       .map(row => row.getAttribute('aria-label')).sort()"""
    )
    assert selected == step["selection"], (step, selected)
    expect(tree.locator(f'.monaco-list-row[aria-label="{folder}"]')).to_have_attribute(
        "aria-expanded", str(step["open"]).lower(),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="compiled checkout of the pinned Code-OSS commit")
    parser.add_argument("--electron", type=Path, help="override the Code-OSS Electron executable")
    args = parser.parse_args()
    reference = args.reference.resolve()
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"], text=True).strip()
    assert actual == PINNED, (actual, PINNED)
    default_exe = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    exe = args.electron.resolve() if args.electron else reference / ".build/electron" / default_exe
    fixture = json.loads(FIXTURE.read_text(encoding="utf-8"))
    total = 0
    for case in fixture["cases"]:
        checks = run(exe, reference, case | {"files": fixture["files"], "folder": fixture["folder"]})
        print(f"PASS {case['name']} ({checks} checkpoints)", flush=True)
        total += checks
    print(f"{PINNED} {sys.platform}: {total} checkpoints")


if __name__ == "__main__":
    main()
