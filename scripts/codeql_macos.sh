#!/usr/bin/env bash
# Run from app/ in the CodeQL macOS job. Restore the project on exit.
set -euo pipefail

# Reuse native dependencies within this job only. Changing the Swift compiler
# options forces Xcode to recompile Swift (including plugins) under CodeQL.
case "$1" in
  prepare) optimization=-Osize ;;
  trace) optimization=-Onone ;;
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
touch "$RUNNER_TEMP/swift-build-start"
xcodebuild -quiet -showBuildTimingSummary -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO "SWIFT_OPTIMIZATION_LEVEL=$optimization" \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build

if [[ "$1" == prepare ]]; then
  exit 0
fi

for arch in arm64 x86_64; do
  echo "Runner Swift inputs ($arch)"
  objects="$derived/Build/Intermediates.noindex/Runner.build/Release/Runner.build/Objects-normal/$arch"
  # Reject an incremental no-op even if Xcode kept a file list from preparation.
  if [[ -z "$(find "$objects" -name '*.o' -newer "$RUNNER_TEMP/swift-build-start" -print)" ]]; then
    echo "No new Runner objects for $arch" >&2
    exit 1
  fi
  grep -h '\.swift$' "$objects"/*.SwiftFileList
done
