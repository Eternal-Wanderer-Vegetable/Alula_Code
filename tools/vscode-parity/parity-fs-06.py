"""Run an FS-06 fixture against the pinned Code-OSS desktop."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


PINNED = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
FIXTURES = Path(__file__).parent / "fixtures/fs-06"


def check_steps(page, workspace, settings_file, settings, steps):
    tree = page.locator(".explorer-folders-view")

    def segment_text(name):
        return re.compile(rf"^{re.escape(name)}[/\\]?$")

    def label(name):
        return tree.locator(".label-name").filter(has_text=segment_text(name))

    expect(label("base")).to_be_visible(timeout=45000)
    for index, step in enumerate(steps, start=1):
        if "click" in step:
            label(step["click"]).click()
        elif "key" in step:
            page.keyboard.press(step["key"])
        elif "rename" in step or "renameFocused" in step:
            name = step.get("rename") or step["renameFocused"]
            if "rename" in step:
                label(name).click(button="right")
            else:
                page.keyboard.press("Shift+F10")
            action = page.get_by_role("menuitem", name=re.compile(r"^Rename\b"))
            action.hover()
            # The renderer arms context-menu mouse-up handlers after 100 ms.
            page.wait_for_timeout(150)
            action.click()
            expect(tree.locator("input:visible")).to_have_value(name)
            page.keyboard.press("Escape")
            expect(tree.locator("input:visible")).to_have_count(0)
        elif "compact" in step:
            settings["explorer.compactFolders"] = step["compact"]
            settings_file.write_text(json.dumps(settings), encoding="utf-8")
        elif "mkdir" in step:
            (workspace / step["mkdir"]).mkdir()
        elif "rmdir" in step:
            (workspace / step["rmdir"]).rmdir()
            expect(label("sibling")).to_have_count(0)
        elif "refresh" in step:
            page.get_by_role("button", name="Refresh Explorer", exact=True).click()

        if "row" in step:
            row = label(step["row"][0]).locator("xpath=ancestor::*[contains(@class, 'monaco-list-row')][1]")
            expect(row.locator(".label-name")).to_have_text([segment_text(name) for name in step["row"]])
            expect(row).to_have_attribute("aria-expanded", str(step["open"]).lower())
        if "active" in step:
            expect(tree.locator(".monaco-list-row.focused .label-name.active")).to_have_text(segment_text(step["active"]))
        for name in step.get("visible", []):
            expect(label(name)).to_be_visible()
        print(f"PASS {index}: {step}", flush=True)


def check_file_nesting(page, workspace, settings_file, settings, steps):
    tree = page.locator(".explorer-folders-view")
    editor_text = page.locator(".editor-instance .view-lines:visible")

    def row(name):
        name = Path(name).name
        label = tree.locator(".label-name").filter(has_text=re.compile(rf"^{re.escape(name)}$"))
        return label.locator("xpath=ancestor::*[contains(@class, 'monaco-list-row')][1]")

    def indent(item):
        return item.locator(".monaco-tl-twistie")

    expect(row("main.ts")).to_be_visible(timeout=45000)
    for index, step in enumerate(steps, start=1):
        if "settings" in step:
            settings.update(step["settings"])
            settings_file.write_text(json.dumps(settings), encoding="utf-8")
        elif "folder" in step:
            row(step["folder"]).locator(".label-name").click()
        elif "toggle" in step:
            row(step["toggle"]).locator(".monaco-tl-twistie").click()
        elif "open" in step:
            name = step["open"]
            row(name).locator(".label-name").click()
            expect(editor_text).to_have_text(name)
        elif "rename" in step:
            old, new = step["rename"]
            row(old).locator(".label-name").click(button="right")
            action = page.get_by_role("menuitem", name=re.compile(r"^Rename\b"))
            action.hover()
            page.wait_for_timeout(150)
            action.click()
            field = tree.locator("input:visible")
            expect(field).to_have_value(old)
            field.fill(new)
            field.press("Enter")
            expect(field).to_have_count(0)
            deadline = time.monotonic() + 5
            while (workspace / old).exists() and time.monotonic() < deadline:
                page.wait_for_timeout(50)
            assert not (workspace / old).exists()
            assert (workspace / new).read_text(encoding="utf-8") == "main.js"
        for name in step.get("flat", []):
            expect(row(name)).to_be_visible()
            top_indent = indent(row("unrelated.txt")).evaluate("node => node.style.paddingLeft")
            expect(indent(row(name))).to_have_css("padding-left", top_indent)
        for name, expanded in step.get("groups", {}).items():
            expect(row(name)).to_have_attribute("aria-expanded", str(expanded).lower())
        for parent, children in step.get("nested", {}).items():
            expect(row(parent)).to_be_visible()
            for name in children:
                expect(row(name)).to_be_visible()
                level = row(name).evaluate("""node => {
                    const indent = row => parseFloat(row.querySelector('.monaco-tl-twistie').style.paddingLeft);
                    const depth = indent(node);
                    for (let previous = node.previousElementSibling; previous; previous = previous.previousElementSibling) {
                        if (indent(previous) < depth) return previous.getAttribute('aria-label');
                    }
                    return null;
                }""")
                assert level == Path(parent).name, (name, level, parent)
        for name in step.get("hidden", []) + step.get("missing", []):
            expect(row(name)).to_have_count(0)
        print(f"PASS {index}: {step}", flush=True)


def run(reference, exe, fixture, check):
    with tempfile.TemporaryDirectory(prefix="alula-fs06-", ignore_cleanup_errors=True) as scratch:
        temp = Path(scratch)
        workspace = temp / "workspace"
        for file in fixture["files"]:
            path = workspace / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(file, encoding="utf-8")

        profile = temp / "profile"
        settings_file = profile / "User/settings.json"
        settings_file.parent.mkdir(parents=True)
        settings = {
            "chat.disableAIFeatures": True,
            "explorer.autoReveal": False,
            "security.workspace.trust.enabled": False,
            "telemetry.telemetryLevel": "off",
            "workbench.startupEditor": "none",
            "workbench.welcomePage.experimentalOnboarding": False,
        }
        settings_file.write_text(json.dumps(settings), encoding="utf-8")
        command = [
            str(exe), str(reference), str(workspace), "--locale=en",
            "--disable-extensions", "--disable-updates", "--skip-release-notes",
            f"--user-data-dir={profile}", f"--extensions-dir={temp / 'extensions'}",
            "--remote-debugging-port=0", "--remote-debugging-address=127.0.0.1",
        ]
        env = dict(os.environ, NODE_ENV="development", VSCODE_DEV="1", VSCODE_CLI="1")
        for key, name in (("HOME", "home"), ("USERPROFILE", "home"),
                          ("APPDATA", "roaming"), ("LOCALAPPDATA", "local")):
            directory = temp / name
            directory.mkdir(exist_ok=True)
            env[key] = str(directory)
        with (temp / "desktop.log").open("w+b") as log:
            process = subprocess.Popen(command, cwd=reference, env=env, stdout=log, stderr=log)
            try:
                port_file = profile / "DevToolsActivePort"
                deadline = time.monotonic() + 45
                while not port_file.is_file():
                    if time.monotonic() >= deadline or process.poll() is not None:
                        raise RuntimeError("Code-OSS desktop debugging port was unavailable")
                    time.sleep(0.1)
                port = port_file.read_text(encoding="utf-8").splitlines()[0]
                with sync_playwright() as playwright:
                    browser = playwright.chromium.connect_over_cdp(f"http://127.0.0.1:{port}", no_defaults=True)
                    context = browser.contexts[0]
                    page = next((item for item in context.pages if "workbench" in item.url), None)
                    if page is None:
                        page = context.wait_for_event("page", predicate=lambda item: "workbench" in item.url, timeout=30000)
                    check(page, workspace, settings_file, settings, fixture["steps"])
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="compiled checkout of the pinned Code-OSS commit")
    parser.add_argument("--electron", type=Path, help="override the Code-OSS Electron executable")
    parser.add_argument("--file-nesting", action="store_true", help="run the file nesting fixture")
    args = parser.parse_args()
    reference = args.reference.resolve()
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"], text=True).strip()
    assert actual == PINNED, (actual, PINNED)
    executable = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    name = "file-nesting.json" if args.file_nesting else "compact-folders.json"
    fixture = json.loads((FIXTURES / name).read_text(encoding="utf-8"))
    check = check_file_nesting if args.file_nesting else check_steps
    run(reference, args.electron or reference / ".build/electron" / executable, fixture, check)
    print(f"{PINNED} {sys.platform}: {len(fixture['steps'])} checkpoints")


if __name__ == "__main__":
    main()
