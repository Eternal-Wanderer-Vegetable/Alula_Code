#!/usr/bin/env bash
# usage: gdbloop.sh <bundle> <label> <max-attempts> <want-crashes> <display>
set -uo pipefail
stage="$HOME/.cache/alula-issue68.6GBbwN"; cd "$stage"
export PATH="$stage/shim:$stage/tools/usr/bin:$PATH"
export LD_LIBRARY_PATH="$stage/tools/usr/lib/x86_64-linux-gnu"
sed -e 's|"-ex", "run", "-ex", "bt 22",|"-ex", "set print thread-events off", "-ex", "run", "-ex", "bt 60", "-ex", "info threads", "-ex", "info sharedlibrary",|' \
    -e 's|"-ex", "info proc mappings", "-ex", "info registers",|"-ex", "info proc mappings", "-ex", "info registers", "-ex", "x/40gx $sp",|' \
    -e 's|"-ex", "x/14i $pc-24", "-ex", "info symbol $pc",|"-ex", "x/24i $pc-64", "-ex", "info symbol $pc", "-ex", "kill",|' \
    guest-probe-symbols.py > guest-probe-loop.py
grep -c 'bt 60' guest-probe-loop.py
bundle=$1 label=$2 max=$3 want=$4 display=$5
root="$stage/gdbloop/$label"; mkdir -p "$root"; got=0
for i in $(seq 1 "$max"); do
  for profile in default gles; do
    out="$root/$profile-$i"
    timeout 400 python3 -B guest-probe-loop.py capture-workbench-x11.py "$bundle/alula_app" "$out" "$display" "$profile" gdb-$label > "$out.log" 2>&1
    pkill -f "Xvfb :$display" 2>/dev/null; sleep 1
    if grep -q "received signal SIG" "$out/alula-run.log" 2>/dev/null; then
      got=$((got+1)); echo "$profile-$i CRASH $(grep -m1 'received signal' $out/alula-run.log)"
    else echo "$profile-$i no-crash pass=$(grep -c ^PASS $out.log)/4"; fi
    [[ $got -ge $want ]] && { echo DONE got=$got; exit 0; }
  done
done
echo DONE got=$got
