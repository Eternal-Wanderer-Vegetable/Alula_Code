"""Verify the installed catalog and the probe's reads against the pinned assets."""

import hashlib
import json
import sys
from pathlib import Path
from urllib.parse import quote


def verify(assets, report_path):
    catalog_key = Path("assets/bundled_grammars/catalog.json")
    source = Path(__file__).resolve().parents[2] / "app"
    catalog_bytes = (assets / catalog_key).read_bytes()
    assert catalog_bytes == (source / catalog_key).read_bytes(), "Catalog differs"
    catalog = json.loads(catalog_bytes)
    scopes = {}
    files = {}
    for grammar in catalog["grammars"]:
        scopes[grammar["scopeName"]] = grammar
        files[grammar["asset"]] = grammar
    for notice in catalog["notices"]:
        files[notice["asset"]] = notice
    for key, entry in files.items():
        # Flutter packages the asset URI, including escaped spaces in filenames.
        packaged_key = quote(key, safe="/!$&'()*+,;=:@")
        content = (assets / packaged_key).read_bytes()
        assert hashlib.sha256(content).hexdigest() == entry["sha256"], key
        if "bytes" in entry:
            assert len(content) == entry["bytes"], key

    report = json.loads(report_path.read_text(encoding="utf-8"))
    assert report["sourceRef"] == catalog["sourceRef"], "Wrong reference pin"
    assert report["scopeName"] == "text.html.basic", "Wrong probe scope"
    loaded = report["loaded"]
    required = {"text.html.basic", "source.css", "source.js", "source.python"}
    assert required <= loaded.keys(), f"Missing packaged scopes: {required - loaded.keys()}"
    for scope, size in loaded.items():
        assert size == scopes[scope]["bytes"], scope
    expected_unresolved = [
        ref for ref in catalog["unresolved"] if ref["scopeName"] in loaded
    ]
    assert report["unresolved"] == expected_unresolved, "Incomplete unresolved references"
    print(json.dumps({
        "declarations": len(catalog["grammars"]),
        "distinct_grammar_files": len(files) - len(catalog["notices"]),
        "notices": len(catalog["notices"]),
        "catalog_unresolved": len(catalog["unresolved"]),
        "probe": report,
    }, indent=2))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: verify-bundled-grammar-artifact.py <flutter_assets> <probe.json>")
    verify(Path(sys.argv[1]), Path(sys.argv[2]))
