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


def check_filter_sort(page, workspace, settings_file, settings, steps):
    tree = page.locator(".explorer-folders-view")

    def paths():
        return tree.locator(".monaco-list-row[aria-level]").evaluate_all("""rows => {
            const ancestors = [];
            return Object.fromEntries(rows.map(row => {
                const depth = Number(row.getAttribute('aria-level'));
                ancestors.length = depth - 1;
                ancestors.push(row.getAttribute('aria-label'));
                return [ancestors.join('/'), Number(row.dataset.index)];
            }));
        }""")

    def row(path):
        index = paths().get(path)
        assert index is not None, (path, paths())
        return tree.locator(f'.monaco-list-row[data-index="{index}"]')

    def expand(path):
        name = Path(path).name
        expect(tree.get_by_role("treeitem", name=name, exact=True)).to_be_visible()
        target = row(path)
        if target.get_attribute("aria-expanded") == "false":
            target.locator(".monaco-tl-twistie").click()
        expect(row(path)).to_have_attribute("aria-expanded", "true")

    try:
        expect(tree.locator(".label-name").filter(has_text=re.compile(r"^z-root$"))).to_be_visible(timeout=12000)
    except AssertionError as error:
        raise AssertionError((page.title(), page.locator("body").inner_text()[:2000], paths())) from error
    for name in ("z-root", "a-root"):
        expand(name)
    expect(tree.locator(".label-name").filter(has_text=re.compile(r"^file2\.txt$"))).to_be_visible()
    for index, step in enumerate(steps, start=1):
        if "settings" in step:
            settings.update(step["settings"])
            settings_file.write_text(json.dumps(settings), encoding="utf-8")
        if "write" in step:
            for name, content in step["write"].items():
                (workspace / name).write_text(content, encoding="utf-8")
        if "remove" in step:
            (workspace / step["remove"]).unlink()
        if step.get("reparseIgnore"):
            # Restart the reference's ignore tree after changing a nested file.
            root_settings = workspace / step["reparseIgnore"] / ".vscode/settings.json"
            scoped = json.loads(root_settings.read_text(encoding="utf-8"))
            root_settings.write_text(
                json.dumps({**scoped, "explorer.excludeGitIgnore": False}), encoding="utf-8",
            )
            anchored = tree.locator(".label-name").filter(has_text=re.compile(r"^anchored\.txt$"))
            expect(anchored).to_have_count(2)
            root_settings.write_text(json.dumps(scoped), encoding="utf-8")
            expect(anchored).to_have_count(1)
        for path in ([step["expand"]] if "expand" in step else []) + step.get("referenceExpand", []):
            expand(path)
        if "select" in step:
            row(step["select"]).locator(".label-name").click(
                modifiers=["Meta" if sys.platform == "darwin" else "Control"],
            )
        if "open" in step:
            row(step["open"]).locator(".label-name").click()
            expect(page.locator(".editor-instance .view-lines:visible")).to_have_text(step["open"])

        deadline = time.monotonic() + 8
        while True:
            visible = paths()
            order = step.get("order", [])
            positions = [visible.get(path, -1) for path in order]
            selection = step.get("selected", [])
            if (all(path in visible for path in step.get("visible", []) + selection)
                and all(path not in visible for path in step.get("hidden", []))
                and -1 not in positions and positions == sorted(positions)
                and all("selected" in (row(path).get_attribute("class") or "").split()
                        for path in selection)):
                break
            assert time.monotonic() < deadline, (index, step, visible)
            page.wait_for_timeout(80)
        for path in step.get("restoredSelection", []):
            # The fixed reference restores the row and drops its hidden selection.
            expect(row(path)).not_to_have_class(re.compile(r"\bselected\b"))
        print(f"PASS {index}: {step}", flush=True)


def check_auto_reveal(page, workspace, settings_file, settings, steps):
    tree = page.locator(".explorer-folders-view")
    selected = tree.locator(".monaco-list-row.selected")
    rendered = tree.locator(".monaco-list-rows")
    editor = page.locator(".editor-instance .view-lines:visible")
    primary = "Meta" if sys.platform == "darwin" else "Control"

    def row(name):
        return tree.get_by_role("treeitem", name=name, exact=True)

    def scroll():
        return int(float(rendered.evaluate("node => parseFloat(node.style.top) || 0")))

    def wheel(delta):
        tree.locator(".monaco-scrollable-element").evaluate("""(node, delta) => {
            const event = new WheelEvent('wheel', {deltaY: delta, bubbles: true, cancelable: true});
            // The fixed Chromium's Monaco wheel handler reads this legacy field first.
            Object.defineProperty(event, 'wheelDeltaY', {value: -delta});
            node.dispatchEvent(event);
        }""", delta)

    def quick_input(key, value):
        page.keyboard.press(key)
        field = page.locator(".quick-input-widget input:visible")
        field.fill(value)
        expect(page.locator(".quick-input-list .monaco-list-row.focused")).to_be_visible()
        field.press("Enter")

    expect(row("z-root")).to_be_visible(timeout=45000)
    for index, step in enumerate(steps, start=1):
        old_scroll = scroll()
        if "settings" in step:
            settings.update(step["settings"])
            settings_file.write_text(json.dumps(settings), encoding="utf-8")
            page.wait_for_timeout(650)
        if "open" in step:
            path = step["open"]
            quick_input(primary + "+p", os.path.abspath(workspace / path))
            expect(editor).to_have_text(path)
        if step.get("manual"):
            quick_input("F1", ">Reveal Active File in Explorer View")
        if "selection" in step:
            parent, name = step["selection"].rsplit("/", 1)
            expect(selected).to_have_attribute("aria-label", name)
            expect(selected).to_have_class(re.compile(r"\bfocused\b"))
            if not step.get("scrolled"):
                parent_name = parent.rsplit("/", 1)[-1]
                expect(row(parent_name)).to_have_attribute("aria-expanded", "true")
                assert int(selected.get_attribute("data-index")) == int(
                    row(parent_name).get_attribute("data-index")
                ) + 1, step
        if "collapsed" in step:
            expect(row(step["collapsed"])).to_have_attribute("aria-expanded", "false")
        if step.get("noScroll"):
            page.wait_for_timeout(350)
            assert scroll() == old_scroll, (step, old_scroll, scroll())
        if "offscreenSelected" in step:
            name = Path(step["offscreenSelected"]).name
            expect(row(name)).not_to_be_in_viewport()
            wheel(2000)
            expect(selected).to_have_attribute("aria-label", name)
            expect(selected).to_have_class(re.compile(r"\bfocused\b"))
            expect(selected).to_be_in_viewport()
            wheel(-2000)
            expect(row(name)).not_to_be_in_viewport()
        if step.get("scrolled"):
            assert scroll() != old_scroll, (step, old_scroll, scroll())
            expect(selected).to_be_in_viewport()
        print(f"PASS {index}: {step}", flush=True)


def run(reference, exe, fixture, check):
    with tempfile.TemporaryDirectory(prefix="alula-fs06-", ignore_cleanup_errors=True) as scratch:
        temp = Path(scratch)
        workspace = temp / "workspace"
        for file in fixture["files"]:
            path = workspace / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(fixture.get("contents", {}).get(file, file), encoding="utf-8")
        for name, modified in fixture.get("modified", {}).items():
            stamp = 1700000000 + modified
            os.utime(workspace / name, (stamp, stamp))
        target = workspace
        if "folders" in fixture:
            target = workspace / "parity.code-workspace"
            target.write_text(json.dumps({
                "folders": [{"path": name} for name in fixture["folders"]],
                "settings": fixture.get("workspaceSettings", {}),
            }), encoding="utf-8")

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
            **fixture.get("userSettings", {}),
        }
        settings_file.write_text(json.dumps(settings), encoding="utf-8")
        command = [
            str(exe), str(reference), str(target), "--locale=en", "--new-window",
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
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--file-nesting", action="store_true", help="run the file nesting fixture")
    mode.add_argument("--filter-sort", action="store_true", help="run the filtering and sorting fixture")
    mode.add_argument("--auto-reveal", action="store_true", help="run the active editor reveal fixture")
    args = parser.parse_args()
    reference = args.reference.resolve()
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"], text=True).strip()
    assert actual == PINNED, (actual, PINNED)
    executable = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    if args.auto_reveal:
        name, check = "auto-reveal.json", check_auto_reveal
    elif args.filter_sort:
        name, check = "filter-sort.json", check_filter_sort
    elif args.file_nesting:
        name, check = "file-nesting.json", check_file_nesting
    else:
        name, check = "compact-folders.json", check_steps
    fixture = json.loads((FIXTURES / name).read_text(encoding="utf-8"))
    run(reference, args.electron or reference / ".build/electron" / executable, fixture, check)
    print(f"{PINNED} {sys.platform}: {len(fixture['steps'])} checkpoints")


if __name__ == "__main__":
    main()
