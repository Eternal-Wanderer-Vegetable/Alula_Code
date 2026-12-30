#!/usr/bin/env bash
# Run from app/ in the CodeQL macOS job. Restore the project on exit.
set -euo pipefail

derived="$RUNNER_TEMP/RunnerDerivedData"
if [[ "$1" == trace ]]; then
  # Import the real plugins built by Xcode. Compile only Runner under the
  # tracer, without running the entire Pods and SwiftPM build graph again.
  products="$derived/Build/Products/Release"
  intermediates="$derived/Build/Intermediates.noindex"
  search=(-I "$products" -F "$products")
  for framework in "$products"/*/*.framework; do
    search+=(-F "$(dirname "$framework")")
  done
  for map in "$intermediates"/GeneratedModuleMaps*/*.modulemap; do
    if [[ -f "$map" ]]; then
      search+=(-Xcc "-fmodule-map-file=$map")
    fi
  done

  # MainFlutterWindow has Intel-only code. Use both real Runner input lists,
  # including generated sources, with the project's Swift 5 / macOS 12 settings.
  for arch in arm64 x86_64; do
    echo "Runner Swift inputs ($arch)"
    objects="$intermediates/Runner.build/Release/Runner.build/Objects-normal/$arch"
    lists=("$objects"/*.SwiftFileList)
    [[ ${#lists[@]} == 1 ]]
    cat "${lists[0]}"
    xcrun --sdk macosx swiftc -parse-as-library -module-name alula_app \
      -target "$arch-apple-macosx12.0" -swift-version 5 -Onone \
      "${search[@]}" -whole-module-optimization -emit-object \
      "@${lists[0]}" -o "$RUNNER_TEMP/Runner-$arch.o"
    test -s "$RUNNER_TEMP/Runner-$arch.o"
  done

  # Verify the extractor actually saw the app sources, beyond Xcode's input lists.
  for source in macos/Runner/*.swift macos/Flutter/GeneratedPluginRegistrant.swift; do
    if [[ -z "$(find "$CODEQL_EXTRACTOR_SWIFT_SOURCE_ARCHIVE_DIR" -path "*/app/$source" -print)" ]]; then
      echo "Missing from CodeQL source archive: $source" >&2
      exit 1
    fi
    echo "CodeQL extracted $source"
  done
  exit 0
fi

[[ "$1" == prepare ]] || { echo "Expected prepare or trace" >&2; exit 2; }

# Keep the scheme's framework preparation and all native build phases.
# Omit only Flutter assembly and embedding in this temporary checkout.
project=macos/Runner.xcodeproj/project.pbxproj
cp "$project" "$RUNNER_TEMP/Runner.pbxproj"
trap 'cp "$RUNNER_TEMP/Runner.pbxproj" "$project"' EXIT
python3 - "$project" <<'PY'
from pathlib import Path
import sys

project = Path(sys.argv[1])
lines = project.read_text().splitlines(keepends=True)
for command in ("macos_assemble.sh && touch", "macos_assemble.sh embed"):
    matches = [i for i, line in enumerate(lines)
               if line.strip().startswith("shellScript = ") and command in line]
    if len(matches) != 1:
        sys.exit(f"Expected one Flutter build phase for {command}")
    lines[matches[0]] = '\t\t\tshellScript = "exit 0";\n'
project.write_text("".join(lines))
PY

xcodebuild -quiet -showBuildTimingSummary -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_OPTIMIZATION_LEVEL=-Onone \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
