#!/usr/bin/env bash
# usage: rep.sh <bundle-dir> <label> <runs> <display-base>
set -uo pipefail
stage="$HOME/.cache/alula-issue68.6GBbwN"
export PATH="$stage/shim:$stage/tools/usr/bin:$PATH"
export LD_LIBRARY_PATH="$stage/tools/usr/lib/x86_64-linux-gnu"
bundle=$1 label=$2 runs=$3 base=$4
root="$stage/ab/$label"; mkdir -p "$root"
sha256sum "$bundle/alula_app" "$bundle/lib/libflutter_linux_gtk.so" > "$root/sha256.txt"
summary="$root/summary.tsv"; : > "$summary"
for i in $(seq 1 "$runs"); do
  for profile in default gles; do
    display=$base; [[ $profile == gles ]] && display=$((base+1))
    out="$root/$profile-$i"; rc=0
    timeout 300 python3 -B "$stage/guest-probe-click.py" "$stage/capture-workbench-x11.py" "$bundle/alula_app" "$out" \
      "$display" "$profile" ab-$label >"$out.log" 2>&1 || rc=$?
    run="$out/alula-run.log"
    pass=$(grep -c '^PASS' "$out.log")
    heap=$(grep -cE 'corrupted|invalid next size|double free|free\(\)|malloc\(\)' "$run" 2>/dev/null)
    segv=$(grep -cE 'SIGSEGV|Segmentation|SIGABRT|Aborted' "$run" "$out.log" 2>/dev/null | awk -F: '{s+=$NF} END{print s+0}')
    shader=$(grep -c 'Failed to cleanup compositor shaders' "$run" 2>/dev/null)
    glx=$(grep -cE 'BadAccess|GLXBadContext|X Error' "$run" 2>/dev/null)
    printf '%s\t%s\t%s\trc=%s\tpass=%s/4\theap=%s\tcrash=%s\tshader=%s\tx11=%s\n' "$label" "$profile" "$i" "$rc" "$pass" "${heap:-0}" "${segv:-0}" "${shader:-0}" "${glx:-0}" | tee -a "$summary"
    pkill -f "Xvfb :$display" 2>/dev/null; sleep 1
  done
done
echo DONE >> "$summary"
