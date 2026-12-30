#!/usr/bin/env bash
# Run from app/ in the CodeQL macOS job. Restore the project on exit.
set -euo pipefail

case "$1" in
  prepare|trace) ;;
  *) echo "Expected prepare or trace" >&2; exit 2 ;;
esac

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

# MainFlutterWindow has Intel-only code. Trace both architectures.
derived="$RUNNER_TEMP/RunnerDerivedData"
runner="$derived/Build/Intermediates.noindex/Runner.build"
xcodebuild -quiet -showBuildTimingSummary -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_OPTIMIZATION_LEVEL=-Onone \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build

if [[ "$1" == prepare ]]; then
  # Keep dependencies in this job's DerivedData, but force Xcode to recompile
  # the entire Runner project after CodeQL starts tracing.
  mv "$runner" "$RUNNER_TEMP/Runner-before-CodeQL.build"
  exit 0
fi

for arch in arm64 x86_64; do
  echo "Runner Swift inputs ($arch)"
  objects="$runner/Release/Runner.build/Objects-normal/$arch"
  grep -h '\.swift$' "$objects"/*.SwiftFileList
done

# Verify the extractor actually saw the app sources, beyond Xcode's input lists.
for source in macos/Runner/*.swift macos/Flutter/GeneratedPluginRegistrant.swift; do
  if [[ -z "$(find "$CODEQL_EXTRACTOR_SWIFT_SOURCE_ARCHIVE_DIR" -path "*/app/$source" -print)" ]]; then
    echo "Missing from CodeQL source archive: $source" >&2
    exit 1
  fi
  echo "CodeQL extracted $source"
done
