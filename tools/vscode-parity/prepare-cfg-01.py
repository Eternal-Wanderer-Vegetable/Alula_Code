"""Stage fixed Code - OSS manifests without copying extension entry points."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
from zipfile import ZipFile


COMMIT = "4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e"
TREE = "1eda2e0b7d26792acb7ded9945676df13e36c18b"
# Fixed upstream build/lib/extensions.ts, excludedExtensions.
EXCLUDED = {
    "copilot",
    "vscode-api-tests",
    "vscode-colorize-tests",
    "vscode-colorize-perf-tests",
    "vscode-test-resolver",
    "ms-vscode.node-debug",
    "ms-vscode.node-debug2",
}


def stage(source, archives, output):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(source), *args])

    if git("rev-parse", f"{COMMIT}^{{tree}}").decode().strip() != TREE:
        raise ValueError("Unexpected fixed source tree")

    product = json.loads(git("show", f"{COMMIT}:product.json"))
    # Read blobs from the tree, so ignored or locally edited manifests cannot enter.
    files = {}
    for entry in git("ls-tree", "-rz", COMMIT, "extensions").decode().split("\0"):
        if not entry:
            continue
        metadata, path = entry.split("\t", 1)
        parts = path.split("/")
        if len(parts) == 3 and parts[1] not in EXCLUDED and parts[2] in {"package.json", "package.nls.json"}:
            files[Path(*parts[1:])] = git("cat-file", "blob", metadata.split()[2])

    for extension in product["builtInExtensions"]:
        name, version = extension["name"], extension["version"]
        asset = archives / f"{name}.{version}.vsix"
        with asset.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if digest != extension["sha256"]:
            raise ValueError(f"{name}@{version}: unexpected VSIX SHA-256 {digest}")
        with ZipFile(asset) as archive:
            package = archive.read("extension/package.json")
            manifest = json.loads(package)
            if f"{manifest['publisher']}.{manifest['name']}" != name or manifest["version"] != version:
                raise ValueError(f"{name}@{version}: VSIX manifest identity mismatch")
            files[Path(name, "package.json")] = package
            if "extension/package.nls.json" in archive.namelist():
                files[Path(name, "package.nls.json")] = archive.read("extension/package.nls.json")

    output.mkdir(parents=True, exist_ok=False)
    for relative, contents in files.items():
        destination = output / relative
        destination.parent.mkdir(exist_ok=True)
        destination.write_bytes(contents)
    print(f"Staged {sum(path.name == 'package.json' for path in files)} fixed manifests")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("archives", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    stage(args.source, args.archives, args.output)
