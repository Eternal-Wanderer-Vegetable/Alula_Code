"""Capture the pinned Code-OSS Explorer file decoration states."""

import argparse
import importlib.util
import os
import re
import subprocess
import sys
import time
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


PINNED = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
HARNESS = Path(__file__).with_name("parity-fs-06.py")
FIXTURE = Path(__file__).parent / "fixtures/fs-07/decorations.json"
link_created = False


def check_decorations(page, workspace, _settings_file, _settings, _steps):

    tree = page.locator(".explorer-folders-view")

    def row(name):
        label = tree.locator(".label-name").filter(
            has_text=re.compile(rf"^{re.escape(name)}$")
        )
        expect(label).to_be_visible(timeout=45000)
        return label.locator("xpath=ancestor::*[contains(@class, 'monaco-list-row')][1]")

    for name in ["tracked.txt", "untracked.txt", "readonly.txt", "dirty.txt"]:
        item = row(name)
        print(f"ROW {name}: aria={item.get_attribute('aria-label')} html={item.inner_html()}",
              flush=True)
    row("dirty.txt").locator(".label-name").click()
    page.wait_for_timeout(500)
    page.keyboard.press("Control+End")
    page.keyboard.type(" dirty")
    page.wait_for_timeout(500)
    print(f"DIRTY dirty.txt: {row('dirty.txt').inner_html()}", flush=True)
    if link_created:
        print(f"ROW linked.txt: {row('linked.txt').inner_html()}", flush=True)
    print("PINNED-CODE-OSS FS-07 rows captured", flush=True)


def main():
    global link_created
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    args = parser.parse_args()
    reference = args.reference.resolve()
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"],
                                     text=True).strip()
    assert actual == PINNED, (actual, PINNED)
    spec = importlib.util.spec_from_file_location("fs06_harness", HARNESS)
    harness = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(harness)
    fixture = __import__("json").loads(FIXTURE.read_text(encoding="utf-8"))
    fixture.update({
        "files": ["tracked.txt", "readonly.txt", "dirty.txt"],
        "contents": {"tracked.txt": "clean", "readonly.txt": "locked",
                     "dirty.txt": "clean"},
        "steps": [],
    })
    original_popen = subprocess.Popen

    def start_with_prepared_git(command, *args, **kwargs):
        global link_created
        workspace = Path(command[2])

        def git(*git_args):
            subprocess.run(["git", *git_args], cwd=workspace, check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

        if workspace.is_dir() and (workspace / "tracked.txt").is_file():
            if os.name == "nt":
                subprocess.run(["attrib", "+R", str(workspace / "readonly.txt")], check=True)
            else:
                (workspace / "readonly.txt").chmod(0o444)
            try:
                (workspace / "linked.txt").symlink_to(workspace / "tracked.txt")
                link_created = True
            except OSError as error:
                print(f"SKIP symlink: {error}", flush=True)
            git("init", "-q")
            git("config", "user.email", "fs07@example.invalid")
            git("config", "user.name", "FS-07 parity")
            paths = ["tracked.txt", "readonly.txt", "dirty.txt"]
            if link_created:
                paths.append("linked.txt")
            git("add", *paths)
            git("commit", "-qm", "baseline")
            (workspace / "tracked.txt").write_text("external Git modification", encoding="utf-8")
            (workspace / "untracked.txt").write_text("new", encoding="utf-8")
        if "--disable-extensions" in command:
            command.remove("--disable-extensions")
        profile = next((argument.split("=", 1)[1] for argument in command
                        if argument.startswith("--user-data-dir=")), None)
        if profile is not None:
            settings_file = Path(profile) / "User/settings.json"
            settings = __import__("json").loads(settings_file.read_text(encoding="utf-8"))
            settings.update({"git.enabled": True, "git.decorations.enabled": True})
            settings_file.write_text(__import__("json").dumps(settings), encoding="utf-8")
        return original_popen(command, *args, **kwargs)

    subprocess.Popen = start_with_prepared_git
    executable = reference / ".build/electron/Code - OSS.exe"
    try:
        harness.run(reference, executable, fixture, check_decorations)
    finally:
        subprocess.Popen = original_popen
    print(f"{PINNED} {sys.platform}: FS-07 state rows captured")


if __name__ == "__main__":
    main()
