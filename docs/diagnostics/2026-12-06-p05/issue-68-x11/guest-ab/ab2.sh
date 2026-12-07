#!/usr/bin/env bash
# interleaved A/B: ab2.sh <rounds> <display>
set -uo pipefail
stage="$HOME/.cache/alula-issue68.6GBbwN"; cd "$stage"
export PATH="$stage/shim:$stage/tools/usr/bin:$PATH"
export LD_LIBRARY_PATH="$stage/tools/usr/lib/x86_64-linux-gnu"
declare -A B=([ctl]="$stage/dbg/bundle" [fix]="$stage/fix/bundle")
for v in ctl fix; do mkdir -p ab/$v; sha256sum ${B[$v]}/alula_app ${B[$v]}/lib/libapp.so > ab/$v/sha256.txt; done
for i in $(seq 1 "$1"); do
  for profile in default gles; do
    for v in ctl fix; do
      out="ab/$v/$profile-$i"; display=$2
      timeout 300 python3 -B guest-probe-click.py capture-workbench-x11.py "${B[$v]}/alula_app" "$out" "$display" "$profile" ab2-$v > "$out.log" 2>&1
      for p in $(pgrep -f "Xvfb :$display"); do kill $p; done; sleep 1
      echo "$v $profile-$i pass=$(grep -c ^PASS $out.log)/4 exists=$(grep -c 'already exists for isolate' $out/alula-run.log)"
    done
  done
done
echo DONE
