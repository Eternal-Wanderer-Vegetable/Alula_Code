"""Check Explorer path actions on the pinned Windows Code-OSS desktop."""

import argparse
import json
import subprocess
import time
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

from playwright.sync_api import expect


def check(page, workspace, _settings_file, _settings, _steps):
    tree = page.locator(".explorer-folders-view")
    roots = tree.locator('.monaco-list-row[aria-level="1"]')
    expect(roots).to_have_count(2, timeout=20000)
    files = tree.locator('.monaco-list-row[aria-level="2"]').filter(
        has=page.get_by_text("notes with space 🐙.txt", exact=True),
    )
    for root in (roots.first, roots.last):
        if root.get_attribute("aria-expanded") == "false":
            root.locator(".monaco-tl-twistie").click()
    expect(files).to_have_count(2)

    def action(resource, title, *, click=True):
        resource.click(button="right")
        item = page.locator(".context-view .action-label").get_by_text(title, exact=True)
        expect(item).to_be_visible()
        if click:
            item.hover()
            page.wait_for_timeout(150)
            item.click()
        else:
            page.keyboard.press("Escape")

    def assert_diff(original_text, modified_text):
        diff = page.locator(".monaco-diff-editor:visible")
        expect(diff).to_be_visible(timeout=20000)
        original = diff.locator(".original-in-monaco-diff-editor .view-lines:visible")
        modified = diff.locator(".modified-in-monaco-diff-editor .view-lines:visible")
        expect(original).to_contain_text(original_text)
        expect(modified.last).to_contain_text(modified_text)

    readonly_original = workspace / "left root" / "same" / "notes with space 🐙.txt"
    subprocess.run(["attrib", "+R", str(readonly_original)], check=True)
    try:
        action(files.first, "Select for Compare")
        action(files.last, "Compare with Selected")
        assert_diff("left compare source", "right compare source")
    finally:
        subprocess.run(["attrib", "-R", str(readonly_original)], check=True)
    print("PASS Select for Compare resolves two same-name files by owning root")

    files.first.click()
    files.last.click(modifiers=["Control"])
    action(files.last, "Compare Selected")
    assert_diff("left compare source", "right compare source")
    print("PASS Compare Selected preserves exact same-name resource identities")
    files.first.click()

    def clipboard():
        return subprocess.check_output(
            ["powershell.exe", "-NoProfile", "-Command",
             "[Console]::OutputEncoding = [Text.Encoding]::UTF8; "
             "[Console]::Write((Get-Clipboard -Raw))"],
            encoding="utf-8",
        )

    for index, folder in enumerate(("left root", "right root")):
        resource = files.nth(index)
        action(resource, "Copy Path")
        expected = str(workspace / folder / "same" / "notes with space 🐙.txt")
        assert clipboard().casefold() == expected.casefold(), (folder, clipboard())
        action(resource, "Copy Relative Path")
        assert clipboard() == "notes with space 🐙.txt", (folder, clipboard())
    print("PASS absolute and relative clipboard paths for both same-name resources")

    action(files.last, "Reveal in File Explorer", click=False)
    print("PASS the native reveal entry is available for the second resource")

    action(files.last, "Open in Integrated Terminal")
    terminal = page.locator(".xterm-helper-textarea")
    expect(terminal).to_be_attached(timeout=20000)
    terminal.focus()
    marker = workspace.parent / "terminal-cwd.txt"
    page.keyboard.type(f'cd > "{marker}"')
    page.keyboard.press("Enter")
    deadline = time.monotonic() + 10
    while (not marker.is_file() or marker.stat().st_size == 0) and time.monotonic() < deadline:
        time.sleep(0.1)
    observed = marker.read_text(encoding="utf-8").strip()
    expected = workspace / "right root" / "same"
    assert observed and Path(observed).samefile(expected), (observed, expected)
    print("PASS Code-OSS terminal starts in the selected file's parent")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    args = parser.parse_args()
    reference = args.reference.resolve()
    here = Path(__file__).parent
    fixture = json.loads(
        (here / "fixtures/fs-08/path-actions.json").read_text(encoding="utf-8"),
    )
    pinned = fixture["reference"]["commit"]
    actual = subprocess.check_output(["git", "-C", reference, "rev-parse", "HEAD"], text=True).strip()
    if actual != pinned:
        parser.error(f"expected Code-OSS {pinned}, got {actual}")
    spec = spec_from_file_location("explorer_reference_runner", here / "parity-fs-06.py")
    runner = module_from_spec(spec)
    spec.loader.exec_module(runner)
    fixture["folders"] = fixture["workspaceFolders"]
    fixture["userSettings"] = {"window.menuStyle": "custom"}
    fixture["workspaceSettings"] = {
        "terminal.integrated.defaultProfile.windows": "Command Prompt",
        "terminal.integrated.shellIntegration.enabled": False,
        "terminal.explorerKind": "integrated",
    }
    fixture["steps"] = fixture["cases"]
    runner.run(reference, reference / ".build/electron/Code - OSS.exe", fixture, check)


if __name__ == "__main__":
    main()
