#!/usr/bin/env bash
# Run from app/ under CodeQL. No release artifacts are produced here.
set -euo pipefail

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
xcodebuild -quiet -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_OPTIMIZATION_LEVEL=-Onone \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
for arch in arm64 x86_64; do
  echo "Runner Swift inputs ($arch)"
  grep -h '\.swift$' "$derived"/Build/Intermediates.noindex/Runner.build/Release/Runner.build/Objects-normal/"$arch"/*.SwiftFileList
done

# Verify the extractor actually saw the app sources, beyond Xcode's input lists.
for source in macos/Runner/*.swift macos/Flutter/GeneratedPluginRegistrant.swift; do
  if [[ -z "$(find "$CODEQL_EXTRACTOR_SWIFT_SOURCE_ARCHIVE_DIR" -path "*/app/$source" -print)" ]]; then
    echo "Missing from CodeQL source archive: $source" >&2
    exit 1
  fi
  echo "CodeQL extracted $source"
done
