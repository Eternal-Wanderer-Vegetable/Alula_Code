"""Exercise the pinned native Quick Text Search picker and Search transfer."""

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
    harness_spec = importlib.util.spec_from_file_location("desktop_reference", HERE / "parity-fs-17.py")
    harness = importlib.util.module_from_spec(harness_spec)
    harness_spec.loader.exec_module(harness)
    reference = args.reference.resolve()
    commit = subprocess.check_output(["git", "-C", reference, "rev-parse", "HEAD"], text=True).strip()
    assert commit == harness.PINNED, commit
    exe = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    electron = args.electron or reference / ".build/electron" / exe
    fixture = json.loads((HERE / "fixtures/src-11/quick-text.json").read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="alula-src11-ref-", ignore_cleanup_errors=True) as temporary, sync_playwright() as playwright:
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
        }), encoding="utf-8")
        with harness.launch(playwright, reference, electron, workspace, profile) as page:
            dialog = page.get_by_role("dialog", name="Welcome to Visual Studio Code")
            if dialog.is_visible():
                dialog.get_by_role("button", name="Close").click()
            harness.open_file(page, workspace, "origin.txt")
            widget = page.locator(".quick-input-widget")
            quick = widget.locator("input").first
            edit = page.locator(".editor-instance .view-lines:visible")
            expect(edit.last).to_contain_text("origin")
            page.keyboard.press(harness.PRIMARY + "+p")
            quick.fill("%" + fixture["query"])
            expect(widget.get_by_text("prefix", exact=False).first).to_be_visible(timeout=25000)
            expect(widget.get_by_text("repeat", exact=False).first).to_be_visible()
            expect(edit.last).to_contain_text("prefix")
            page.keyboard.press("ArrowDown")
            page.keyboard.press("Enter")
            expect(widget).to_be_hidden()
            expect(edit.last).to_contain_text("repeat")

            page.keyboard.press(harness.PRIMARY + "+p")
            quick.fill("%" + fixture["requery"])
            expect(widget.get_by_text("Beta", exact=False).first).to_be_visible(timeout=25000)
            expect(widget.get_by_text("prefix", exact=False)).to_have_count(0)
            page.keyboard.press("Escape")
            expect(edit.last).to_contain_text("repeat")

            page.keyboard.press(harness.PRIMARY + "+p")
            quick.fill("%" + fixture["requery"])
            expect(widget.get_by_text("Beta", exact=False).first).to_be_visible(timeout=25000)
            widget.get_by_role("button", name="Open in Search View", exact=True).first.click()
            pane = page.locator(".search-view")
            expect(pane).to_be_visible()
            expect(pane.locator(".search-widget .search-container textarea").first).to_have_value(fixture["requery"])
            expect(pane.get_by_text("z-alternate.txt", exact=True)).to_be_visible()
            print("percent picker, transient preview, keyboard acceptance, query replacement, Escape and Search transfer passed")
            page.close()


if __name__ == "__main__":
    main()
