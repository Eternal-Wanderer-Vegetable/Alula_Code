"""Compare unscaled PNG captures of matched workbench states using Pillow.

Pass a JSON manifest with a "pairs" array. Paths are relative to the manifest.
Each pair has an "id", "reference", "alula", and "physicalPixelsPerLogicalPixel".
Optional "geometry" entries contain "control", "reference", and "alula" boxes.
Optional "antialiasMasks" entries contain a "box" and a specific "reason".
Boxes are [left, top, right, bottom) in physical client-area pixels.
"""

import argparse
import hashlib
import json
import math
import re
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw


GEOMETRY_TOLERANCE = 1
BOX_FIELDS = ("left", "top", "right", "bottom", "width", "height")


def load_capture(path):
    with Image.open(path) as image:
        if image.format != "PNG":
            raise ValueError(f"Expected a lossless PNG capture: {path}")
        return image.convert("RGB")


def validate_box(box, size):
    if not isinstance(box, list) or len(box) != 4:
        raise ValueError(f"Expected four physical-pixel coordinates: {box}")
    if any(type(coordinate) is not int for coordinate in box):
        raise ValueError(f"Expected integer physical-pixel coordinates: {box}")
    left, top, right, bottom = box
    width, height = size
    if not (0 <= left < right <= width and 0 <= top < bottom <= height):
        raise ValueError(f"Invalid or out-of-bounds box {box} for {size}")
    return left, top, right, bottom


def compare_geometry(measurements, reference_size, alula_size, scale):
    results = []
    for measurement in measurements:
        control = measurement["control"]
        reference = validate_box(measurement["reference"], reference_size)
        alula = validate_box(measurement["alula"], alula_size)
        left, top, right, bottom = (
            (actual - expected) / scale for expected, actual in zip(reference, alula)
        )
        deltas = (left, top, right, bottom, right - left, bottom - top)
        max_error = max(abs(delta) for delta in deltas)
        results.append({
            "control": control,
            "referencePhysicalBox": reference,
            "alulaPhysicalBox": alula,
            "alulaMinusReferenceLogicalPixels": dict(zip(BOX_FIELDS, deltas)),
            "maxAbsoluteLogicalPixelError": max_error,
            "withinTolerance": max_error <= GEOMETRY_TOLERANCE,
        })
    return results


def pixel_statistics(diff, excluded_pixels=0):
    red, green, blue = diff.split()
    max_channel = ImageChops.lighter(ImageChops.lighter(red, green), blue)
    histogram = max_channel.histogram()
    histogram[0] -= excluded_pixels
    compared = sum(histogram)
    changed = compared - histogram[0]
    return {
        "comparedPixels": compared,
        "changedPixels": changed,
        "changedFraction": changed / compared if compared else None,
        "meanMaximumRgbChannelDelta": (
            sum(delta * count for delta, count in enumerate(histogram)) / compared
            if compared else None
        ),
    }


def compare_pair(pair, input_dir, output_dir):
    reference_path = input_dir / pair["reference"]
    alula_path = input_dir / pair["alula"]
    reference = load_capture(reference_path)
    alula = load_capture(alula_path)
    scale = pair["physicalPixelsPerLogicalPixel"]
    if type(scale) not in (int, float) or not math.isfinite(scale) or scale <= 0:
        raise ValueError("physicalPixelsPerLogicalPixel must be a finite positive number")
    geometry = compare_geometry(
        pair.get("geometry", []), reference.size, alula.size, scale
    )
    same_size = reference.size == alula.size
    result = {
        "id": pair["id"],
        "reference": pair["reference"],
        "referenceSha256": hashlib.sha256(reference_path.read_bytes()).hexdigest(),
        "referencePhysicalSize": reference.size,
        "alula": pair["alula"],
        "alulaSha256": hashlib.sha256(alula_path.read_bytes()).hexdigest(),
        "alulaPhysicalSize": alula.size,
        "physicalPixelsPerLogicalPixel": scale,
        "sameClientAreaSize": same_size,
        "geometry": geometry,
        "measuredGeometryWithinTolerance": (
            all(control["withinTolerance"] for control in geometry)
            if geometry and same_size else None
        ),
    }
    masks = pair.get("antialiasMasks", [])
    if not same_size:
        result["comparisonBlocked"] = "Client-area sizes differ"
        return result

    diff = ImageChops.difference(reference, alula)
    mask = Image.new("L", diff.size)
    drawer = ImageDraw.Draw(mask)
    for region in masks:
        reason = region["reason"]
        if not isinstance(reason, str) or not reason.strip():
            raise ValueError("Each antialiasing mask needs a reason")
        left, top, right, bottom = validate_box(region["box"], diff.size)
        drawer.rectangle((left, top, right - 1, bottom - 1), fill=255)
    excluded_pixels = mask.histogram()[255]
    if excluded_pixels == diff.width * diff.height:
        raise ValueError("Antialiasing masks cover the entire capture")

    filename = f"{pair['id']}.diff.png"
    diff.save(output_dir / filename)
    result["rawDiffPng"] = filename
    result["raw"] = pixel_statistics(diff)
    result["antialiasMasks"] = masks
    result["excludedPixels"] = excluded_pixels
    if masks:
        unmasked_diff = Image.composite(Image.new("RGB", diff.size), diff, mask)
        filename = f"{pair['id']}.unmasked.diff.png"
        unmasked_diff.save(output_dir / filename)
        result["unmaskedDiffPng"] = filename
        result["unmasked"] = pixel_statistics(unmasked_diff, excluded_pixels)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text(encoding="utf-8-sig"))
    pairs = manifest["pairs"]
    pair_ids = [pair["id"] for pair in pairs]
    if not pairs or len(set(pair_ids)) != len(pairs) or any(
        not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", pair_id) for pair_id in pair_ids
    ):
        parser.error("Pair IDs must be unique and contain lowercase letters, digits, _ or -")

    args.output.mkdir(parents=True, exist_ok=True)
    results = [
        compare_pair(pair, args.manifest.parent, args.output) for pair in pairs
    ]
    report = {"geometryToleranceLogicalPixels": GEOMETRY_TOLERANCE, "pairs": results}
    (args.output / "comparison.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
