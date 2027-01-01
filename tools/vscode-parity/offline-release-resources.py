"""Build and verify the offline asset provenance catalog for release archives."""

import argparse
import gzip
import hashlib
import json
import posixpath
import re
import struct
import subprocess
import sys
import zlib
from pathlib import Path, PurePosixPath
from urllib.parse import quote, unquote


ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"
PIN_FILE = ROOT / "docs/plans/vscode-builtin-manifests.json"
CATALOG = "assets/release_resources/catalog.json"
CODE_OSS_LICENSE = "assets/bundled_grammars/VSCode-LICENSE.txt"
CODE_OSS_NOTICE = "assets/bundled_grammars/VSCode-ThirdPartyNotices.txt"
SETI_LICENSE = "assets/seti/LICENSE-SETI.md"
SETI_NOTICE = "assets/seti/ThirdPartyNotices.txt"
ICON_NOTICE = "assets/bundled_file_icons/NOTICE.md"
ICON_LICENSE = "assets/bundled_file_icons/LICENSE-CODE-OSS.txt"
THEME_LICENSE = "assets/bundled_color_themes/LICENSE.txt"
CODICON_NOTICE = "assets/outline_symbols/NOTICE.md"
CODICON_LICENSE = "assets/outline_symbols/LICENSE-CC-BY-4.0.txt"
CODICON_FONT = "assets/outline_symbols/codicon.ttf"
EDITOR_NOTICE = "assets/editor/NOTICE.md"
MATERIAL_LICENSE = "assets/editor/LICENSE-MaterialIcons.txt"
MATERIAL_FONT = "fonts/MaterialIcons-Regular.otf"
COLOR_CATALOG = "assets/bundled_color_themes/catalog.json"
ICON_CATALOG = "assets/bundled_file_icons/catalog.json"
GRAMMAR_CATALOG = "assets/bundled_grammars/catalog.json"
LINE_GAP_COMMIT = "4574b0c57aa476cc733d65d4f18d564c66b05b27"
AUDITED_DIRECTORIES = (
    "assets/bundled_color_themes",
    "assets/bundled_file_icons",
    "assets/bundled_grammars",
    "assets/shell_integration",
    "assets/seti",
    "assets/outline_symbols",
    "assets/editor",
)

JSON_TOKENS = re.compile(r'("(?:\\.|[^"\\])*")|//[^\r\n]*|/\*[\s\S]*?\*/')
JSON_COMMAS = re.compile(r'("(?:\\.|[^"\\])*")|,(?=\s*[}\]])')


def read_jsonc(data):
    value = JSON_TOKENS.sub(lambda match: match.group(1) or "", data.decode("utf-8-sig"))
    value = JSON_COMMAS.sub(lambda match: match.group(1) or "", value)
    return json.loads(value)


def digest(data, encoding="binary"):
    if encoding == "text-lf":
        data = data.replace(b"\r\n", b"\n")
    return hashlib.sha256(data).hexdigest()


def encoded_path(path):
    return quote(path, safe="/!$&'()*+,;=:@")


def asset_path(assets, path):
    return assets / encoded_path(path)


def read_source(asset):
    return (APP / asset).read_bytes()


def source_json(name):
    return json.loads(read_source(name))


def relative_reference(parent, reference):
    path = posixpath.normpath(posixpath.join(parent, reference))
    assert path.startswith(parent + "/"), (parent, reference)
    return path


def font_tables(data):
    if data[:4] == b"wOFF":
        count = struct.unpack_from(">H", data, 12)[0]
        tables = {}
        for index in range(count):
            tag, offset, compressed, length, _ = struct.unpack_from(
                ">4sIIII", data, 44 + 20 * index
            )
            stored = data[offset:offset + compressed]
            tables[tag] = zlib.decompress(stored) if compressed != length else stored
            assert len(tables[tag]) == length, tag
        return tables
    count = struct.unpack_from(">H", data, 4)[0]
    tables = {}
    for index in range(count):
        tag, _, offset, length = struct.unpack_from(">4sIII", data, 12 + 16 * index)
        tables[tag] = data[offset:offset + length]
        assert len(tables[tag]) == length, tag
    return tables


def equivalent_seti_font(woff, ttf):
    left, right = font_tables(woff), font_tables(ttf)
    assert left.keys() == right.keys()
    for key, original in left.items():
        packaged = right[key]
        if key == b"head":
            # The repacker rewrites checkSumAdjustment and modified.
            original = original[:8] + original[12:28] + original[36:]
            packaged = packaged[:8] + packaged[12:28] + packaged[36:]
        assert original == packaged, key


def codicon_metrics(data, points):
    tables = font_tables(data)
    cmap = tables[b"cmap"]
    count = struct.unpack_from(">H", cmap, 2)[0]
    subtables = []
    for index in range(count):
        platform, encoding, start = struct.unpack_from(">HHI", cmap, 4 + 8 * index)
        format_id = struct.unpack_from(">H", cmap, start)[0]
        if platform == 0 or (platform == 3 and encoding in (1, 10)):
            if format_id in (4, 12):
                subtables.append((format_id, start))
    assert subtables, "Codicon font has no Unicode cmap"
    format_id, start = max(subtables)
    if format_id == 12:
        groups = struct.unpack_from(">I", cmap, start + 12)[0]
        ranges = [struct.unpack_from(">III", cmap, start + 16 + 12 * i) for i in range(groups)]

        def glyph(point):
            return next((first_glyph + point - first
                         for first, last, first_glyph in ranges if first <= point <= last), 0)
    else:
        count = struct.unpack_from(">H", cmap, start + 6)[0] // 2
        ends = start + 14
        starts = ends + 2 * count + 2
        deltas = starts + 2 * count
        offsets = deltas + 2 * count

        def glyph(point):
            for index in range(count):
                first = struct.unpack_from(">H", cmap, starts + 2 * index)[0]
                last = struct.unpack_from(">H", cmap, ends + 2 * index)[0]
                if first <= point <= last:
                    delta = struct.unpack_from(">h", cmap, deltas + 2 * index)[0]
                    cell = offsets + 2 * index
                    offset = struct.unpack_from(">H", cmap, cell)[0]
                    if offset == 0:
                        return (point + delta) & 0xffff
                    value = struct.unpack_from(">H", cmap, cell + offset + 2 * (point - first))[0]
                    return ((value + delta) & 0xffff) if value else 0
            return 0

    advances = struct.unpack_from(">H", tables[b"hhea"], 34)[0]
    short_offsets = struct.unpack_from(">h", tables[b"head"], 50)[0] == 0

    def location(index):
        if short_offsets:
            return 2 * struct.unpack_from(">H", tables[b"loca"], 2 * index)[0]
        return struct.unpack_from(">I", tables[b"loca"], 4 * index)[0]

    result = {}
    for point in points:
        index = glyph(point)
        assert index, f"Missing packaged Codicon U+{point:04X}"
        advance = struct.unpack_from(">H", tables[b"hmtx"], 4 * min(index, advances - 1))[0]
        begin = location(index)
        bounds = None if begin == location(index + 1) else struct.unpack_from(">hhhh", tables[b"glyf"], begin + 2)
        result[point] = (advance, bounds)
    return result


def git_blob(repository, revision, path):
    return subprocess.check_output(["git", "-C", str(repository), "show", f"{revision}:{path}"])


def source_assets():
    return {
        path.relative_to(APP).as_posix()
        for directory in AUDITED_DIRECTORIES
        for path in (APP / directory).rglob("*")
        if path.is_file()
    }


def build_catalog(reference, flutter):
    pinned = json.loads(PIN_FILE.read_text(encoding="utf-8"))
    pin = pinned["sourceRef"]
    actual = subprocess.check_output(["git", "-C", str(reference), "rev-parse", "HEAD"], text=True).strip()
    assert actual == pin, "Use the fixed Code OSS checkout"

    yaml = (APP / "pubspec.yaml").read_text(encoding="utf-8")
    flutter_source = flutter / "bin/cache/artifacts/material_fonts"
    flutter_pin = (flutter / "bin/internal/material_fonts.version").read_text(encoding="utf-8").strip()
    assert flutter_pin == "flutter_infra_release/flutter/fonts/3012db47f3130e62f7cc0beabff968a33cbec8d8/fonts.zip"
    sdk_version = json.loads((flutter / "bin/cache/flutter.version.json").read_text(encoding="utf-8"))
    assert sdk_version["frameworkVersion"] == "3.50.3", sdk_version["frameworkVersion"]

    theme_catalog = source_json(COLOR_CATALOG)
    file_catalog = source_json(ICON_CATALOG)
    grammar_catalog = source_json(GRAMMAR_CATALOG)
    assert all(catalog["sourceRef"] == pin for catalog in (theme_catalog, file_catalog, grammar_catalog))
    entries = {}

    def upstream(path):
        return git_blob(reference, pin, path)

    def add(asset, group, source=None, *, transformed=None, binary=False):
        encoding = "binary" if binary else "text-lf"
        packaged = read_source(asset)
        row = {"asset": asset, "group": group, "encoding": encoding, "sha256": digest(packaged, encoding)}
        if source:
            original = upstream(source)
            row.update(source=source, sourceSha256=digest(original))
            if transformed is None:
                assert digest(original, encoding) == row["sha256"], asset
            else:
                row["transformation"] = transformed
        if asset in entries:
            assert entries[asset] == row, asset
        entries[asset] = row

    def generated(asset, group, generator):
        add(asset, group)
        entries[asset]["generator"] = generator

    all_theme_entries = set()
    all_file_entries = set()
    grammar_entries = set()
    for entry in pinned["manifests"]:
        contribution = entry["contributionPoints"]
        if not (set(contribution) & {"themes", "iconThemes", "grammars"}):
            continue
        parent = str(PurePosixPath(entry["path"]).parent)
        config = json.loads(upstream(entry["path"]))
        declared = config["contributes"]
        all_theme_entries.update(relative_reference(parent, theme["path"]) for theme in declared.get("themes", []))
        all_file_entries.update((theme["id"], relative_reference(parent, theme["path"])) for theme in declared.get("iconThemes", []))
        grammar_entries.update(
            (entry["id"], grammar["scopeName"], grammar.get("language"), relative_reference(parent, grammar["path"]))
            for grammar in declared.get("grammars", [])
        )

    theme_queue = {"extensions/" + entry["path"] for entry in theme_catalog["themes"]}
    assert all_theme_entries == theme_queue
    while theme_queue:
        path = theme_queue.pop()
        filename = "assets/bundled_color_themes/" + path.removeprefix("extensions/").replace("/", "--")
        if filename in entries:
            continue
        add(filename, "color-themes", path)
        include = read_jsonc(upstream(path)).get("include")
        if include:
            theme_queue.add(relative_reference(str(PurePosixPath(path).parent), include))
    add(THEME_LICENSE, "color-themes", "LICENSE.txt")
    generated(COLOR_CATALOG, "color-themes", "tools/vscode-parity/generate-color-themes.mjs")

    assert all_file_entries == {(entry["id"], entry["source"]) for entry in file_catalog["themes"]}
    for theme in file_catalog["themes"]:
        asset, original = theme["asset"], theme["source"]
        if theme["id"] == "vs-seti":
            local, source = read_jsonc(read_source(asset)), read_jsonc(upstream(original))
            assert source.pop("fonts")[0]["src"][0]["path"] == "./seti.woff"
            assert local.pop("fonts")[0]["src"][0]["path"] == "./seti.ttf"
            assert local == source
            add(asset, "seti", original, transformed="WOFF resource path switched to the equivalent TTF")
            source_font = "extensions/theme-seti/icons/seti.woff"
            equivalent_seti_font(upstream(source_font), read_source("assets/seti/seti.ttf"))
            add("assets/seti/seti.ttf", "seti", source_font, binary=True,
                transformed="TrueType container with unchanged glyph tables")
        else:
            add(asset, "file-icons", original)
            directory = str(PurePosixPath(asset).parent)
            upstream_directory = str(PurePosixPath(original).parent)
            definitions = read_jsonc(upstream(original))["iconDefinitions"]
            for icon in definitions.values():
                if "iconPath" in icon:
                    path = icon["iconPath"]
                    add(relative_reference(directory, path), "file-icons",
                        relative_reference(upstream_directory, path))
    add(ICON_LICENSE, "file-icons", "LICENSE.txt")
    add(ICON_NOTICE, "file-icons")
    add(SETI_NOTICE, "seti", "extensions/theme-seti/ThirdPartyNotices.txt")
    add(SETI_LICENSE, "seti")
    assert b" ".join(read_source(SETI_LICENSE).split()) in b" ".join(read_source(SETI_NOTICE).split())
    entries[SETI_LICENSE].update(
        source="extensions/theme-seti/ThirdPartyNotices.txt",
        transformation="Extracted the Seti UI MIT notice",
    )
    generated(ICON_CATALOG, "file-icons", "tools/vscode-parity/generate-file-icon-themes.mjs")

    actual_grammars = {(item["extension"], item["scopeName"], item["language"], item["sourcePath"])
                        for item in grammar_catalog["grammars"]}
    assert actual_grammars == grammar_entries, (grammar_entries - actual_grammars, actual_grammars - grammar_entries)
    for item in grammar_catalog["grammars"] + grammar_catalog["notices"]:
        add(item["asset"], "grammars", item["sourcePath"], binary=True)
        assert entries[item["asset"]]["sha256"] == item["sha256"]
    generated(GRAMMAR_CATALOG, "grammars", "tools/vscode-parity/generate-bundled-grammars.mjs")

    codicon_font = "node_modules/@vscode/codicons/dist/codicon.ttf"
    codicon_lock = json.loads(upstream("package-lock.json"))["packages"]["node_modules/@vscode/codicons"]
    codicon_package = json.loads((reference / "node_modules/@vscode/codicons/package.json").read_bytes())
    assert codicon_package["version"] == codicon_lock["version"]
    assert codicon_lock["license"] == "CC-BY-4.0"
    codicon_bytes = (reference / codicon_font).read_bytes()
    add(CODICON_FONT, "codicons", binary=True)
    font_row = entries[CODICON_FONT]
    assert font_row["sha256"] == digest(codicon_bytes)
    font_row.update(source=codicon_font, package=codicon_lock, distribution="Flutter icon subsetting")
    add(CODICON_LICENSE, "codicons")
    package_license = (reference / "node_modules/@vscode/codicons/LICENSE").read_bytes()
    assert package_license.decode("utf-8-sig").split() == read_source(CODICON_LICENSE).decode("utf-8-sig").split()
    entries[CODICON_LICENSE].update(
        source="node_modules/@vscode/codicons/LICENSE",
        sourceSha256=digest(package_license),
        transformation="Normalized BOM and whitespace",
    )
    add(CODICON_NOTICE, "codicons")
    fixture = json.loads((APP / "test/fixtures/product_icons.json").read_text(encoding="utf-8"))
    assert fixture["sourceRef"] == pin and fixture["fontSha256"] == digest(codicon_bytes)
    add("assets/editor/line_gap.ttf", "editor-font", binary=True)
    line_gap = entries["assets/editor/line_gap.ttf"]
    line_gap.update(source="app/assets/editor/line_gap.ttf", sourceRevision=LINE_GAP_COMMIT)
    assert line_gap["sha256"] == digest(git_blob(ROOT, LINE_GAP_COMMIT, line_gap["source"]))
    add(EDITOR_NOTICE, "editor-font")
    add("assets/shell_integration/LICENSE.txt", "shell-integration", "LICENSE.txt")
    add("assets/shell_integration/NOTICE.md", "shell-integration")
    add("assets/shell_integration/shellIntegration.ps1", "shell-integration",
        "src/vs/workbench/contrib/terminal/common/scripts/shellIntegration.ps1",
        binary=True, transformed="Preserve host profiles and input bindings, see NOTICE.md")
    add("assets/shell_integration/shellIntegration-bash.sh", "shell-integration",
        "src/vs/workbench/contrib/terminal/common/scripts/shellIntegration-bash.sh",
        binary=True, transformed="Interactive Bash hooks with isolated nonce and prompt arrays, see NOTICE.md")
    add(MATERIAL_LICENSE, "material-icons")
    assert entries[MATERIAL_LICENSE]["sha256"] == digest(
        (flutter_source / "materialicons_license.txt").read_bytes(), "text-lf"
    )
    entries[MATERIAL_LICENSE].update(
        source="materialicons_license.txt",
        sourceSha256=digest((flutter_source / "materialicons_license.txt").read_bytes()),
    )

    present = source_assets()
    assert present == set(entries), (present - set(entries), set(entries) - present)

    # Every locked package path is covered by an explicit pubspec asset, an
    # immediate child of a listed directory, or one of its declared fonts.
    paths = re.findall(r"^\s+- (?:asset: )?(assets/[^\s]+)$", yaml, re.MULTILINE)
    for name in (*entries, CATALOG):
        assert name in paths or str(PurePosixPath(name).parent) + "/" in paths, name

    return {
        "sourceRef": pin,
        "resources": [entries[key] for key in sorted(entries)],
        "attribution": {
            "color-themes": [THEME_LICENSE],
            "file-icons": [ICON_LICENSE, ICON_NOTICE],
            "seti": [SETI_LICENSE, SETI_NOTICE],
            "grammars": [CODE_OSS_LICENSE, CODE_OSS_NOTICE],
            "codicons": [CODICON_LICENSE, CODICON_NOTICE],
            "editor-font": [EDITOR_NOTICE],
            "shell-integration": ["assets/shell_integration/LICENSE.txt", "assets/shell_integration/NOTICE.md"],
            "material-icons": [MATERIAL_LICENSE, EDITOR_NOTICE],
        },
        "sdkFont": {
            "asset": MATERIAL_FONT,
            "frameworkVersion": sdk_version["frameworkVersion"],
            "archive": flutter_pin,
            "source": "materialicons-regular.otf",
            "sourceSha256": digest((flutter_source / "materialicons-regular.otf").read_bytes()),
            "transformation": "Flutter release icon subsetting",
        },
        "productIconRegistry": {
            "font": CODICON_FONT,
            "count": len(fixture["registrations"]),
            "codePoints": sorted({definition for _, definition in fixture["registrations"]
                                  if isinstance(definition, int)}),
            "source": "app/test/fixtures/product_icons.json",
        },
        "counts": {
            "colorThemes": len(all_theme_entries),
            "fileIconThemes": len(all_file_entries),
            "grammars": len(grammar_entries),
        },
    }


def verify_archive(assets, evidence, license_path, platform):
    data = asset_path(assets, CATALOG).read_bytes()
    assert digest(data, "text-lf") == digest(read_source(CATALOG), "text-lf"), "Wrong resource catalog"
    catalog = json.loads(data)
    assert digest(license_path.read_bytes(), "text-lf") == digest((ROOT / "LICENSE").read_bytes(), "text-lf")
    expected = {entry["asset"] for entry in catalog["resources"]}
    for resource in catalog["resources"]:
        name = resource["asset"]
        content = asset_path(assets, name).read_bytes()
        if name == CODICON_FONT:
            source = read_source(name)
            assert digest(source) == resource["sha256"], "Wrong source Codicon font"
            points = catalog["productIconRegistry"]["codePoints"]
            assert codicon_metrics(content, points) == codicon_metrics(source, points), "Packaged Codicon metrics differ"
            codicon_hash = digest(content)
        else:
            assert digest(content, resource["encoding"]) == resource["sha256"], f"Wrong packaged asset: {name}"
        assert set(catalog["attribution"][resource["group"]]) <= expected
    present = {
        unquote(path.relative_to(assets).as_posix())
        for directory in AUDITED_DIRECTORIES
        for path in (assets / directory).rglob("*")
        if path.is_file()
    }
    assert present == expected, (present - expected, expected - present)

    fonts = json.loads((assets / "FontManifest.json").read_bytes())
    expected_fonts = {
        "AlulaSeti": "assets/seti/seti.ttf",
        "AlulaCodicon": "assets/outline_symbols/codicon.ttf",
        "AlulaEditorLineGap": "assets/editor/line_gap.ttf",
        "MaterialIcons": MATERIAL_FONT,
    }
    assert {row["family"]: row["fonts"][0]["asset"] for row in fonts} == expected_fonts
    assert all(len(row["fonts"]) == 1 for row in fonts)
    material = asset_path(assets, MATERIAL_FONT).read_bytes()
    assert material[:4] == b"OTTO" and b"cmap" in font_tables(material)
    assert gzip.decompress((assets / "NOTICES.Z").read_bytes())
    report = json.loads((evidence / "release-resources.json").read_bytes())
    assert report["sourceRef"] == catalog["sourceRef"]
    assert report["platform"] == platform and report["cleanProfile"] is True
    assert report["defaultProductIconGlyphs"] == catalog["productIconRegistry"]["count"]
    assert len(report["colorThemes"]) == catalog["counts"]["colorThemes"]
    assert set(report["fileIconThemes"]) == {"vs-seti", "vs-minimal", "vscode-modern-icons"}
    assert set(report["fonts"]) == set(expected_fonts)
    assert report["assetCount"] >= len(expected) - len(expected_fonts)
    cases = [
        ("clean-defaults", "Dark 2026", "vs-seti", "Default", "sample.rs", "source.rust"),
        ("local-overrides", "Light+", "vscode-modern-icons", "alula-offline-resource-fixture", "sample.rs", "source.rust"),
        ("bundled-restored", "Dark+", "vs-minimal", "Default", "sample.rs", "source.rust"),
        ("jsonc-document", "Dark+", "vs-minimal", "Default", "sample.jsonc", "source.json.comments"),
    ]
    assert len(report["samples"]) == len(cases)
    image_digests = {}
    backgrounds = {
        "Dark 2026": 0xff121314,
        "Light+": 0xffffffff,
        "Dark+": 0xff1e1e1e,
    }
    default_glyph = report["samples"][0]["explorerGlyph"]
    for sample, (state, color, icon, product, filename, scope) in zip(report["samples"], cases, strict=True):
        assert [sample[k] for k in ("state", "colorTheme", "fileIconTheme", "productIconTheme", "file", "syntaxScope")] == [
            state, color, icon, product, filename, scope,
        ]
        assert sample["syntaxTokenCount"] > 0
        if icon == "vs-seti":
            assert sample["fileIconGlyph"] is not None and sample["fileIconAsset"] is None
        else:
            asset = sample["fileIconAsset"]
            assert asset in expected and asset.startswith(f"assets/bundled_file_icons/{icon}/")
        if product == "Default":
            assert sample["explorerFont"] == "AlulaCodicon" and sample["explorerGlyph"] == default_glyph
        else:
            assert sample["explorerFont"].startswith("AlulaProductIcon") and sample["explorerGlyph"] == 0xea87
            assert sample["explorerGlyph"] != default_glyph
        assert sample["editorBackgroundArgb"] == backgrounds[color], (
            f"{state}: unexpected {color} background {sample['editorBackgroundArgb']!r}"
        )
        assert sample["image"] == state + ".png"
        frame = (evidence / sample["image"]).read_bytes()
        assert frame[:8] == b"\x89PNG\r\n\x1a\n" and len(frame) > 1_000
        assert list(struct.unpack_from(">II", frame, 16)) == sample["imageSize"]
        frame_digest = digest(frame)
        assert frame_digest not in image_digests, (
            f"{state}: captured the same frame as {image_digests[frame_digest]}"
        )
        image_digests[frame_digest] = state

    subprocess.run([
        sys.executable, str(Path(__file__).with_name("verify-bundled-grammar-artifact.py")),
        str(assets), str(evidence / "grammar.json"),
    ], check=True)
    summary = {
        "sourceRef": catalog["sourceRef"],
        "platform": platform,
        "verifiedPackageResources": len(expected),
        "counts": catalog["counts"],
        "sdkFontSha256": digest(material),
        "codiconFontSha256": codicon_hash,
        "codiconGlyphsVerified": len(catalog["productIconRegistry"]["codePoints"]),
        "renderedStates": [row[0] for row in cases],
    }
    (evidence / "artifact-verification.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, indent=2))


def check_sources():
    """Check the committed catalog without downloading Code OSS or Flutter."""
    catalog = source_json(CATALOG)
    pin = json.loads(PIN_FILE.read_bytes())["sourceRef"]
    for name in (CATALOG, COLOR_CATALOG, ICON_CATALOG, GRAMMAR_CATALOG):
        if source_json(name)["sourceRef"] != pin:
            raise SystemExit(f"Wrong Code OSS revision in {name}, expected {pin}")

    present = source_assets()
    for row in catalog["resources"]:
        name = row["asset"]
        if name not in present:
            raise SystemExit(f"Missing, duplicate or unexpected resource: {name}")
        present.remove(name)
        if row["encoding"] not in ("binary", "text-lf"):
            raise SystemExit(f"Unknown encoding for {name}")
        actual = digest(read_source(name), row["encoding"])
        if actual != row["sha256"]:
            raise SystemExit(
                f"Stale {CATALOG} for {name}: expected {row['sha256']}, got {actual}. "
                "Review the source and run offline-release-resources.py generate "
                "<pinned-code-oss> <flutter-sdk>."
            )
    if present:
        raise SystemExit(f"Missing from {CATALOG}: {sorted(present)}")
    print(f"Verified {len(catalog['resources'])} offline resources at {pin}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    actions.add_parser("check")
    generate = actions.add_parser("generate")
    generate.add_argument("reference", type=Path)
    generate.add_argument("flutter", type=Path)
    generate.add_argument("--check", action="store_true")
    verify = actions.add_parser("verify")
    verify.add_argument("flutter_assets", type=Path)
    verify.add_argument("evidence", type=Path)
    verify.add_argument("license", type=Path)
    verify.add_argument("platform", choices=["windows", "linux", "macos"])
    options = parser.parse_args()
    if options.action == "check":
        check_sources()
    elif options.action == "generate":
        generated = json.dumps(build_catalog(options.reference, options.flutter), indent=2, ensure_ascii=False) + "\n"
        path = APP / CATALOG
        if options.check:
            assert generated == path.read_text(encoding="utf-8"), path
        else:
            path.write_text(generated, encoding="utf-8", newline="\n")
    else:
        verify_archive(options.flutter_assets, options.evidence, options.license, options.platform)


if __name__ == "__main__":
    main()
