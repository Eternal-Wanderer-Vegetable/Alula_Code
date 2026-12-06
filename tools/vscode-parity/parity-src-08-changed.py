"""Verify the pinned desktop Search toggle against real Git fixture states."""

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


def load_harness():
    spec = importlib.util.spec_from_file_location("desktop_reference", HERE / "parity-fs-17.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def create_workspace(workspace, fixture):
    def git(*args):
        return subprocess.check_output(["git", "-C", workspace, *args], text=True)

    def write(paths, version):
        for relative in paths:
            target = workspace / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(f"{fixture['query']} {version}\n", encoding="utf-8")

    workspace.mkdir()
    git("init", "-q")
    write(fixture["tracked"], "base")
    git("add", ".")
    git("-c", "user.name=Alula Fixture", "-c", "user.email=fixture@example.invalid",
        "-c", "commit.gpgsign=false", "commit", "-qm", "fixture")
    write(fixture["staged"], "index")
    git("add", *fixture["staged"])
    write(fixture["working"], "working")
    write(fixture["untracked"], "untracked")
    print(git("status", "--porcelain=v1", "--untracked-files=all").strip())


def search_controls(page, primary):
    dialog = page.get_by_role("dialog", name="Welcome to Visual Studio Code")
    if dialog.is_visible():
        dialog.get_by_role("button", name="Close").click()
    page.keyboard.press(primary + "+Shift+f")
    pane = page.locator(".search-view")
    expect(pane).to_be_visible()
    details = pane.get_by_role("button", name="Toggle Search Details")
    if details.get_attribute("aria-expanded") != "true":
        details.click()
    toggle = pane.get_by_role("checkbox", name="Search only in Changed Files (Source Control)")
    expect(toggle).to_be_visible()
    return pane, toggle


def assert_files(pane, paths, universe):
    for path in sorted(universe):
        file = pane.locator(".monaco-list-row").get_by_text(Path(path).name, exact=True)
        expect(file).to_have_count(int(path in paths), timeout=25000)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("reference", type=Path)
    parser.add_argument("--electron", type=Path)
    args = parser.parse_args()
    reference = args.reference.resolve()
    harness = load_harness()
    commit = subprocess.check_output(["git", "-C", reference, "rev-parse", "HEAD"], text=True).strip()
    assert commit == harness.PINNED, commit
    executable = "Code - OSS.exe" if sys.platform == "win32" else "code-oss"
    electron = args.electron or reference / ".build/electron" / executable
    fixture = json.loads((HERE / "fixtures/src-08/changed-files.json").read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="alula-src08-changed-ref-") as temporary, sync_playwright() as playwright:
        folder = Path(temporary)
        repo = folder / "repo"
        create_workspace(repo, fixture)
        plain = folder / "plain"
        plain.mkdir()
        (plain / "plain.txt").write_text(fixture["query"], encoding="utf-8")
        for has_git, workspace in [(True, repo), (False, plain)]:
            profile = folder / ("profile-git" if has_git else "profile-plain")
            settings = profile / "User/settings.json"
            settings.parent.mkdir(parents=True)
            settings.write_text(json.dumps({
                "security.workspace.trust.enabled": False,
                "workbench.startupEditor": "none",
                "onboarding.enabled": False,
                "chat.disableAIFeatures": True,
                "git.autofetch": False,
                "git.openRepositoryInParentFolders": "never",
            }), encoding="utf-8")
            with harness.launch(playwright, reference, electron, workspace, profile, enable_extensions=True) as page:
                pane, toggle = search_controls(page, harness.PRIMARY)
                if has_git:
                    expect(toggle).to_be_enabled(timeout=25000)
                    toggle.click()
                    expect(toggle).to_have_attribute("aria-checked", "true")
                    search = pane.locator(".search-widget .search-container textarea").first
                    search.fill(fixture["query"])
                    search.press("Enter")
                    universe = set(fixture["tracked"] + fixture["untracked"])
                    assert_files(pane, fixture["changed"], universe)
                    pane.get_by_role("textbox", name="files to include").fill(fixture["include"])
                    exclude = pane.get_by_role("textbox", name="files to exclude")
                    exclude.fill(fixture["exclude"])
                    exclude.press("Enter")
                    assert_files(pane, fixture["filtered"], universe)
                    print("Git: changed, combined and filtered file sets passed")
                else:
                    expect(toggle).to_be_disabled()
                    print("No Git repository: changed-file toggle disabled")
                page.close()


if __name__ == "__main__":
    main()
