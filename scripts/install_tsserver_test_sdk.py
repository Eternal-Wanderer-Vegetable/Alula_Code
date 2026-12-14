#!/usr/bin/env python3
"""Stage the historical workspace SDK used by the TypeScript switch tests."""

import base64
import json
from pathlib import Path
import sys
import tempfile

sys.dont_write_bytecode = True
from install_tsserver import download, stage_typescript


VERSION = "5.3.3"
ARCHIVE = f"https://registry.npmjs.org/typescript/-/typescript-{VERSION}.tgz"
INTEGRITY = "pXWcraxM0uxAS+tN0AG/BF2TyqmHO014Z070UsJ+pFvYuRSq8KH8DmWpnbXe0pEPDHXZV3FcAbJkijJ5oNEnWw=="
OUTPUT = Path(__file__).resolve().parent.parent / "app" / "native" / "tsserver-test-sdk"


def verify(sdk):
    metadata = json.loads((sdk / "package.json").read_text(encoding="utf-8"))
    if metadata["version"] != VERSION or not (sdk / "lib" / "tsserver.js").is_file():
        raise ValueError(f"Invalid TypeScript {VERSION} test SDK at {sdk}")


def install():
    if OUTPUT.exists():
        verify(OUTPUT)
        return
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUTPUT.parent) as directory:
        stage = Path(directory)
        archive = stage / "typescript.tgz"
        download(ARCHIVE, archive, "sha512", base64.b64decode(INTEGRITY))
        stage_typescript(archive, stage)
        sdk = stage / "typescript"
        verify(sdk)
        sdk.rename(OUTPUT)


if __name__ == "__main__":
    install()
    print(f"Verified TypeScript {VERSION} test SDK: {OUTPUT}")
