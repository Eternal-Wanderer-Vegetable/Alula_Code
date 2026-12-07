"""Issue #67: compare the Hyper-V guest captures with the pinned references.

Run from the repository root:
    python docs/diagnostics/2026-12-07-p05/issue-67-linux-vm/compare-pairs.py

Writes comparison.json and unscaled RGB diff PNGs next to this script. A pixel
counts as changed when any RGB channel differs; no tolerance or mask is applied.
"""

from hashlib import sha256
import json
from pathlib import Path

from PIL import Image, ImageChops

HERE = Path(__file__).resolve().parent
ISSUE26 = HERE.parent.parent / "2026-12-03-p05" / "issue-26-visual"
STATES = ["empty", "project", "narrow", "layout", "picker", "auxiliary"]


def reference_for(state):
    guest = HERE / f"{state}.code-oss.png"
    if guest.exists():
        return guest, "hyperv-guest"
    return ISSUE26 / "linux" / f"{state}.code-oss.png", "wsl2-pinned"


def compare(a_path, b_path, diff_name):
    a = Image.open(a_path).convert("RGB")
    b = Image.open(b_path).convert("RGB")
    entry = {
        "a": str(a_path.relative_to(HERE.parent.parent.parent.parent)).replace("\\", "/"),
        "aSha256": sha256(a_path.read_bytes()).hexdigest(),
        "aPhysicalSize": list(a.size),
        "b": str(b_path.relative_to(HERE.parent.parent.parent.parent)).replace("\\", "/"),
        "bSha256": sha256(b_path.read_bytes()).hexdigest(),
        "bPhysicalSize": list(b.size),
        "sameClientAreaSize": a.size == b.size,
    }
    if a.size != b.size:
        return entry
    diff = ImageChops.difference(a, b)
    channels = diff.split()
    peak = ImageChops.lighter(ImageChops.lighter(channels[0], channels[1]), channels[2])
    histogram = peak.histogram()
    total = a.size[0] * a.size[1]
    changed = total - histogram[0]
    mean_delta = sum(value * count for value, count in enumerate(histogram)) / total
    diff.save(HERE / diff_name)
    entry["rawDiffPng"] = diff_name
    entry["raw"] = {"comparedPixels": total, "changedPixels": changed,
                    "changedFraction": changed / total,
                    "meanMaximumRgbChannelDelta": mean_delta}
    return entry


def main():
    result = {"physicalPixelsPerLogicalPixel": 1, "masks": [], "referencePairs": [], "crossEnvironmentAlula": []}
    for state in STATES:
        alula = HERE / f"{state}.alula.png"
        reference, source = reference_for(state)
        pair = compare(alula, reference, f"{state}.diff.png")
        pair.update(id=state, referenceSource=source)
        result["referencePairs"].append(pair)
        wsl_alula = ISSUE26 / "closeout" / "linux" / f"{state}.alula.png"
        if wsl_alula.exists():
            cross = compare(alula, wsl_alula, f"{state}.alula-wsl.diff.png")
            cross["id"] = state
            result["crossEnvironmentAlula"].append(cross)
    (HERE / "comparison.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    for group in ("referencePairs", "crossEnvironmentAlula"):
        for item in result[group]:
            raw = item.get("raw")
            print(group, item["id"], item.get("referenceSource", ""), item["sameClientAreaSize"],
                  f"{raw['changedFraction']:.4f} delta={raw['meanMaximumRgbChannelDelta']:.2f}" if raw else "size differs")


main()
