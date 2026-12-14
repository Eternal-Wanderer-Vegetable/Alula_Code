#!/usr/bin/env python3
"""Stage the pinned standalone Node.js and TypeScript distributions."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import shutil
import subprocess
import tarfile
import tempfile
from urllib.request import urlopen
import zipfile


SCRIPT = Path(__file__).resolve()
DEFAULT_OUTPUT = SCRIPT.parent.parent / "app" / "native" / "tsserver"
LOCK = json.loads(SCRIPT.with_name("tsserver-runtime.lock.json").read_text(encoding="utf-8"))


def host():
    system = {"Windows": "win", "Linux": "linux", "Darwin": "darwin"}[platform.system()]
    arch = {
        "amd64": "x64", "x86_64": "x64", "arm64": "arm64", "aarch64": "arm64",
    }[platform.machine().lower()]
    return f"{system}-{arch}"


def download(url, output, algorithm, digest):
    actual = hashlib.new(algorithm)
    with urlopen(url, timeout=60) as response, output.open("wb") as destination:
        while chunk := response.read(1024 * 1024):
            actual.update(chunk)
            destination.write(chunk)
    if actual.digest() != digest:
        raise ValueError(f"Checksum mismatch for {url}")


def copy_entry(stream, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    with stream, target.open("wb") as destination:
        shutil.copyfileobj(stream, destination)


def stage_node(archive, filename, stage):
    prefix = filename.split(".zip")[0] if filename.endswith(".zip") else filename.rsplit(".tar.", 1)[0]
    if filename.endswith(".zip"):
        with zipfile.ZipFile(archive) as distribution:
            for member, destination in (("node.exe", "node.exe"), ("LICENSE", "NODE-LICENSE.txt")):
                copy_entry(distribution.open(f"{prefix}/{member}"), stage / destination)
    else:
        with tarfile.open(archive) as distribution:
            for member, destination in (("bin/node", "node"), ("LICENSE", "NODE-LICENSE.txt")):
                source = distribution.getmember(f"{prefix}/{member}")
                if not source.isfile():
                    raise ValueError(f"Expected a regular Node.js archive entry for {member}")
                copy_entry(distribution.extractfile(source), stage / destination)
        (stage / "node").chmod(0o755)


def stage_typescript(archive, stage):
    metadata = {"package.json", "LICENSE.txt", "ThirdPartyNoticeText.txt"}
    with tarfile.open(archive) as distribution:
        for member in distribution:
            path = PurePosixPath(member.name)
            if not member.isfile() or path.is_absolute() or ".." in path.parts:
                continue
            if path.parts[:1] != ("package",):
                continue
            relative = PurePosixPath(*path.parts[1:])
            if str(relative) not in metadata and relative.parts[:1] != ("lib",):
                continue
            copy_entry(distribution.extractfile(member), stage / "typescript" / relative)


def verify(bundle):
    typescript = bundle / "typescript"
    package = json.loads((typescript / "package.json").read_text(encoding="utf-8"))
    if package["version"] != LOCK["typescript"]["version"]:
        raise ValueError("The staged TypeScript version differs from the lock")
    for resource in (
        typescript / "lib" / "tsserver.js",
        typescript / "lib" / "typescript.js",
        typescript / "LICENSE.txt",
        typescript / "ThirdPartyNoticeText.txt",
        bundle / "NODE-LICENSE.txt",
    ):
        if not resource.is_file():
            raise ValueError(f"Missing runtime file {resource}")
    node = bundle / ("node.exe" if os.name == "nt" else "node")
    version = subprocess.check_output([str(node), "--version"], text=True, timeout=15).strip()
    if version != f"v{LOCK['node']['version']}":
        raise ValueError(f"Expected Node.js {LOCK['node']['version']}, got {version}")
    print(f"Verified {version}, TypeScript {package['version']}, {host()}: {bundle}")


def install(destination):
    if destination.exists():
        verify(destination)
        return
    destination.parent.mkdir(parents=True, exist_ok=True)
    node = LOCK["node"]
    typescript = LOCK["typescript"]
    archive = node["archives"][host()]
    with tempfile.TemporaryDirectory(prefix=".tsserver-", dir=destination.parent) as directory:
        cache = Path(directory)
        node_archive = cache / archive["file"]
        ts_archive = cache / "typescript.tgz"
        stage = cache / "runtime"
        stage.mkdir()
        download(node["baseUrl"] + archive["file"], node_archive, "sha256",
                 bytes.fromhex(archive["sha256"]))
        download(typescript["url"], ts_archive, "sha512",
                 base64.b64decode(typescript["integrity"].removeprefix("sha512-")))
        stage_node(node_archive, archive["file"], stage)
        stage_typescript(ts_archive, stage)
        verify(stage)
        stage.rename(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    destination = args.output.resolve()
    if args.verify:
        verify(destination)
    else:
        install(destination)
