"""Exercise fixed Code-OSS Search Editor rerun, focus, reuse and side opening."""

import argparse
import importlib.util
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("reference", type=Path)
    parser.add_argument("--electron", type=Path)
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location("desktop_reference", HERE / "parity-fs-17.py")
    harness = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(harness)
    reference = args.reference.resolve()
    commit = subprocess.check_output(["git", "-C", reference, "rev-parse", "HEAD"], text=True).strip()
    assert commit == harness.PINNED, commit
    exe = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    electron = args.electron or reference / ".build/electron" / exe
    fixture = json.loads((HERE / "fixtures/src-13/search-editor-rerun.json").read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="alula-src13-ref-", ignore_cleanup_errors=True) as temporary, sync_playwright() as playwright:
        folder = Path(temporary)
        workspace = folder / "workspace"
        workspace.mkdir()
        for name, text in fixture["files"].items():
            (workspace / name).write_bytes(text.encode("utf-8"))
        profile = folder / "profile"
        settings = profile / "User/settings.json"
        settings.parent.mkdir(parents=True)
        settings.write_text(json.dumps({
            "security.workspace.trust.enabled": False,
            "workbench.startupEditor": "none",
            "onboarding.enabled": False,
            "chat.disableAIFeatures": True,
            "search.searchOnType": False,
            "search.searchEditor.reusePriorSearchConfiguration": True,
        }), encoding="utf-8")
        with harness.launch(playwright, reference, electron, workspace, profile) as page:
            dialog = page.get_by_role("dialog", name="Welcome to Visual Studio Code")
            if dialog.is_visible():
                dialog.get_by_role("button", name="Close").click()

            def command(title):
                harness.quick_pick(page, harness.PRIMARY + "+Shift+p", ">" + title)

            command("New Search Editor")
            pane = page.locator(".search-editor:visible").last
            query = pane.locator(".search-widget textarea").first
            result = pane.locator(".view-lines").last
            expect(query).to_be_focused()
            details = pane.get_by_role("button", name="Toggle Search Details")
            if details.get_attribute("aria-expanded") != "true":
                details.click()
            exclude = pane.get_by_role("textbox", name="Search Exclude Patterns")
            exclude.fill(fixture["exclude"])
            query.fill(fixture["first"])
            query.press("Enter")
            expect(result).to_contain_text(fixture["first"])
            expect(result).not_to_contain_text("skip.txt")
            result.click()
            page.keyboard.press(harness.PRIMARY + "+End")
            page.keyboard.insert_text(fixture["note"])
            expect(result).to_contain_text(fixture["note"])
            command("Focus Search Editor Input")
            expect(query).to_be_focused()
            query.fill(fixture["second"])
            page.keyboard.press(harness.PRIMARY + "+Shift+r")
            expect(result).to_contain_text(fixture["second"])
            expect(result).not_to_contain_text(fixture["note"])
            expect(result).not_to_contain_text(fixture["first"])
            expect(query).to_be_focused()
            initial = page.locator(".search-editor:visible").count()
            command("Open New Search Editor to the Side")
            expect(page.locator(".search-editor:visible")).to_have_count(initial + 1)
            last = page.locator(".search-editor:visible").last
            last_details = last.get_by_role("button", name="Toggle Search Details")
            if last_details.get_attribute("aria-expanded") != "true":
                last_details.click()
            expect(last.get_by_role("textbox", name="Search Exclude Patterns")).to_have_value(fixture["exclude"])
            print("search editor query focus, new results, manual edit replacement, reuse and side editor passed")
            page.close()


if __name__ == "__main__":
    main()
