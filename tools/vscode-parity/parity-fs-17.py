"""Run the FS-17/DOC-17 Local History fixture on pinned Code-OSS desktop."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import unquote

from playwright.sync_api import Error, expect, sync_playwright

PINNED = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
FIXTURE = Path(__file__).parent / "fixtures/fs-17/local-history.json"
MANAGEMENT_FIXTURE = FIXTURE.with_name("history-management.json")
PRIMARY = "Meta" if sys.platform == "darwin" else "Control"


@contextmanager
def launch(playwright, reference, executable, workspace, profile):
    port_file = profile / "DevToolsActivePort"
    port_file.unlink(missing_ok=True)
    command = [
        str(executable), str(reference), str(workspace), "--locale=en",
        "--new-window", "--disable-extensions", "--disable-updates",
        "--skip-release-notes", f"--user-data-dir={profile}",
        f"--extensions-dir={profile.parent / 'extensions'}",
        "--remote-debugging-port=0", "--remote-debugging-address=127.0.0.1",
    ]
    env = dict(os.environ, NODE_ENV="development", VSCODE_DEV="1", VSCODE_CLI="1")
    for key, label in (("HOME", "home"), ("USERPROFILE", "home"),
                       ("APPDATA", "roaming"), ("LOCALAPPDATA", "local")):
        directory = profile.parent / label
        directory.mkdir(exist_ok=True)
        env[key] = str(directory)
    with tempfile.TemporaryFile() as log:
        process = subprocess.Popen(command, cwd=reference, env=env, stdout=log, stderr=log)
        try:
            deadline = time.monotonic() + 45
            while not port_file.is_file():
                if process.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError("Code-OSS did not start with CDP")
                time.sleep(0.1)
            port = port_file.read_text(encoding="utf-8").splitlines()[0]
            browser = playwright.chromium.connect_over_cdp(f"http://127.0.0.1:{port}", no_defaults=True)
            context = browser.contexts[0]
            page = next((page for page in context.pages if "workbench" in page.url), None)
            if page is None:
                page = context.wait_for_event("page", predicate=lambda page: "workbench" in page.url, timeout=30000)
            expect(page.locator(".explorer-folders-view")).to_be_visible(timeout=45000)
            # The pinned save tracker is installed in LifecyclePhase.Restored.
            page.wait_for_function(
                "() => performance.getEntriesByName('code/didCreateWorkbenchContributions/3').length > 0",
                timeout=30000,
            )
            yield page
            try:
                page.keyboard.press(PRIMARY + "+Alt+q")
            except Error:
                if not page.is_closed():
                    raise
            assert process.wait(timeout=20) == 0
        except Exception:
            log.seek(0)
            print(log.read().decode(errors="replace")[-3000:], file=sys.stderr)
            raise
        finally:
            if process.poll() is None:
                if sys.platform == "win32":
                    subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"], capture_output=True)
                else:
                    process.terminate()
                process.wait(timeout=15)


def quick_pick(page, shortcut, value):
    page.keyboard.press(shortcut)
    field = page.locator(".quick-input-widget input:visible")
    field.fill(value)
    expect(page.locator(".quick-input-list .monaco-list-row.focused")).to_be_visible()
    field.press("Enter")


def open_file(page, workspace, name):
    quick_pick(page, PRIMARY + "+p", str(workspace / name))
    expect(page.locator(".editor-instance .view-lines:visible")).to_be_visible()


def edit(page, text):
    page.locator(".editor-instance .view-lines:visible").click()
    page.keyboard.press(PRIMARY + "+a")
    page.keyboard.insert_text(text)


def check_timeline(page, labels):
    header = page.locator(".pane-header").filter(has_text="Timeline")
    expect(header).to_be_visible(timeout=15000)
    if header.get_attribute("aria-expanded") == "false":
        header.click()
    page.keyboard.press(PRIMARY + "+Alt+t")
    timeline = page.locator(".timeline-tree-view")
    rows = timeline.locator(".monaco-list-row")
    expect(rows).to_have_count(len(labels))
    for index, label in enumerate(labels):
        expect(rows.nth(index)).to_contain_text(label)


def read_history(user):
    result = {}
    for index in (user / "History").glob("*/entries.json"):
        data = json.loads(index.read_text(encoding="utf-8"))
        name = unquote(data["resource"].rsplit("/", 1)[-1])
        result[name] = [
            (entry.get("source", "File Saved"), (index.parent / entry["id"]).read_text(encoding="utf-8"))
            for entry in reversed(data["entries"])
        ]
        assert len(list(index.parent.iterdir())) == len(result[name]) + 1
    return result


def run(reference, executable, fixture):
    with tempfile.TemporaryDirectory(prefix="alula-fs17-") as temporary, sync_playwright() as playwright:
        root = Path(temporary)
        workspace = root / "workspace"
        profile = root / "profile"
        user = profile / "User"
        user.mkdir(parents=True)
        workspace.mkdir()
        for name in fixture["files"]:
            (workspace / name).write_text("seed", encoding="utf-8")
        (user / "settings.json").write_text(json.dumps({
            "chat.disableAIFeatures": True,
            "security.workspace.trust.enabled": False,
            "telemetry.telemetryLevel": "off",
            "workbench.startupEditor": "none",
            "window.confirmBeforeClose": "never",
            **fixture["settings"],
        }), encoding="utf-8")
        key = "cmd" if sys.platform == "darwin" else "ctrl"
        (user / "keybindings.json").write_text(json.dumps([
            {"key": f"{key}+alt+q", "command": "workbench.action.quit"},
            {"key": f"{key}+alt+t", "command": "timeline.focus"},
        ]), encoding="utf-8")

        labels = {}
        with launch(playwright, reference, executable, workspace, profile) as page:
            check_timeline(page, [])
            for index, step in enumerate(fixture["steps"], start=1):
                name = step["file"]
                open_file(page, workspace, name)
                previous = labels.get(name, [])
                if "save" in step:
                    text = step["save"] * step.get("repeat", 1)
                    edit(page, text)
                    page.keyboard.press(PRIMARY + "+s")
                    expect(page.locator(".tab.active.dirty")).to_have_count(0)
                    assert (workspace / name).read_text(encoding="utf-8") == text
                    labels[name] = ["File Saved"] if step["history"] else []
                else:
                    if "dirty" in step:
                        edit(page, step["dirty"])
                    quick_pick(page, "F1", ">Local History: Create Entry")
                    field = page.locator(".quick-input-widget input:visible")
                    field.fill(step["manual"])
                    field.press("Enter")
                    labels[name] = ([step["manual"]] + previous)[:len(step["history"])]
                if index in (1, 2):
                    deadline = time.monotonic() + 5
                    while time.monotonic() < deadline:
                        snapshots = sorted((user / "History").glob("*/*.txt"))
                        if len(snapshots) == 1 and snapshots[0].read_text(encoding="utf-8") == step["save"]:
                            break
                        time.sleep(0.03)
                    else:
                        raise AssertionError(f"Expected the single automatic snapshot to contain {step['save']!r}; found {snapshots}")
                check_timeline(page, labels[name])
                print(f"step {index}: {name}: {labels[name]}", flush=True)

        archived = read_history(user)
        expected_bytes = {step["file"]: step["history"] for step in fixture["steps"]}
        for name, expected in expected_bytes.items():
            assert [text for _, text in archived.get(name, [])] == expected, archived

        with launch(playwright, reference, executable, workspace, profile) as page:
            for name, expected in fixture["reopenedLabels"].items():
                open_file(page, workspace, name)
                check_timeline(page, expected)
                assert [label for label, _ in archived.get(name, [])] == expected
                print(f"reopened: {name}: {expected}", flush=True)


def run_management(reference, executable, fixture):
    older = fixture["olderLabel"]
    newer = fixture["newerLabel"]
    renamed = fixture["renamedLabel"]
    with tempfile.TemporaryDirectory(prefix="alula-fs18-") as temporary, sync_playwright() as playwright:
        root = Path(temporary)
        workspace = root / "workspace"
        profile = root / "profile"
        user = profile / "User"
        user.mkdir(parents=True)
        workspace.mkdir()
        file = workspace / fixture["file"]
        file.write_bytes(b"\xef\xbb\xbf" + fixture["olderText"].replace("\n", "\r\n").encode())
        historical_bytes = file.read_bytes()
        (user / "settings.json").write_text(json.dumps({
            "chat.disableAIFeatures": True,
            "security.workspace.trust.enabled": False,
            "telemetry.telemetryLevel": "off",
            "workbench.startupEditor": "none",
            "window.confirmBeforeClose": "never",
            "window.dialogStyle": "custom",
            "workbench.localHistory.mergeWindow": 0,
        }), encoding="utf-8")
        key = "cmd" if sys.platform == "darwin" else "ctrl"
        (user / "keybindings.json").write_text(json.dumps([
            {"key": f"{key}+alt+q", "command": "workbench.action.quit"},
            {"key": f"{key}+alt+t", "command": "timeline.focus"},
        ]), encoding="utf-8")

        with launch(playwright, reference, executable, workspace, profile) as page:
            def text_field():
                return page.locator(".quick-input-widget input:visible")

            def command(label, value=None):
                quick_pick(page, "F1", label)
                if value is not None:
                    text_field().fill(value)
                    text_field().press("Enter")

            def row_action(label, action):
                row = page.locator(".timeline-tree-view .monaco-list-row").filter(has_text=label)
                row.click(button="right")
                page.get_by_role("menuitem", name=action, exact=True).click()

            modal = page.locator(".monaco-dialog-box")
            open_file(page, workspace, file.name)
            command(">Local History: Create Entry", older)
            check_timeline(page, [older])
            edit(page, fixture["newerText"])
            page.keyboard.press(PRIMARY + "+s")
            check_timeline(page, ["File Saved", older])
            command(">Local History: Create Entry", newer)
            check_timeline(page, [newer, "File Saved", older])
            edit(page, fixture["draftText"])

            row_action(older, "Compare with File")
            diff = page.locator(".monaco-diff-editor:visible .view-lines")
            expect(diff.first).to_contain_text(fixture["olderText"].splitlines()[0])
            expect(diff.last).to_contain_text(fixture["draftText"])
            page.keyboard.press(PRIMARY + "+w")
            print("compare: historical and dirty sides", flush=True)

            row_action(older, "Show Contents")
            expect(page.locator(".editor-instance .view-lines:visible")).to_contain_text(
                fixture["olderText"].splitlines()[0])
            page.keyboard.press(PRIMARY + "+w")
            row_action(older, "Rename")
            inline = page.locator(".timeline-tree-view input:visible")
            inline.fill(renamed)
            inline.press("Enter")
            check_timeline(page, [newer, "File Saved", renamed])
            print("show and rename: snapshot retained", flush=True)

            before_restore = file.read_bytes()
            row_action(renamed, "Restore Contents")
            modal.get_by_role("button", name="Cancel", exact=True).click()
            assert file.read_bytes() == before_restore
            expect(page.locator(".editor-instance .view-lines:visible")).to_contain_text(
                fixture["draftText"])
            row_action(renamed, "Restore Contents")
            modal.get_by_role("button", name="Restore", exact=True).click()
            check_timeline(page, ["File Restored", newer, "File Saved", renamed])
            assert file.read_bytes() == historical_bytes
            expect(page.locator(".editor-instance .view-lines:visible")).to_contain_text(
                fixture["olderText"].splitlines()[0])
            print("restore: cancellation, exact bytes and reloaded editor", flush=True)

            row_action(newer, "Delete")
            modal.get_by_role("button", name="Cancel", exact=True).click()
            check_timeline(page, ["File Restored", newer, "File Saved", renamed])
            row_action(newer, "Delete")
            modal.get_by_role("button", name="Delete", exact=True).click()
            check_timeline(page, ["File Restored", "File Saved", renamed])
            assert file.read_bytes() == historical_bytes
            print("delete: cancellation and single-entry removal", flush=True)

        with launch(playwright, reference, executable, workspace, profile) as page:
            open_file(page, workspace, file.name)
            check_timeline(page, ["File Restored", "File Saved", renamed])
            print("restart: rename, delete and restore persisted", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("--electron", type=Path)
    parser.add_argument("--management", action="store_true")
    args = parser.parse_args()
    reference = args.reference.resolve()
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"], text=True).strip()
    assert actual == PINNED, (actual, PINNED)
    executable = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    runner, fixture = (run_management, MANAGEMENT_FIXTURE) if args.management else (run, FIXTURE)
    runner(reference, args.electron or reference / ".build/electron" / executable,
           json.loads(fixture.read_text(encoding="utf-8-sig")))
    print(f"{PINNED} {sys.platform}: {'FS-17/FS-18' if args.management else 'FS-17'}/DOC-17 passed")


if __name__ == "__main__":
    main()
