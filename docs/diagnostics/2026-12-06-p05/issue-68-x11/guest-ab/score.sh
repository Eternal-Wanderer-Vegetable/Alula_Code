#!/usr/bin/env bash
# usage: score.sh <label>  -- per-run verdict incl. kernel-recorded crashes
root="$HOME/.cache/alula-issue68.6GBbwN/ab/$1"
klog=$(journalctl -k --since "2026-12-07 00:00" --no-pager 2>/dev/null)
tot=0; ok=0; crashes=0; heap=0; shader=0
for log in $(ls "$root"/*.log | sort -V); do
  run=${log%.log}; name=$(basename "$run"); rl="$run/alula-run.log"
  pass=$(grep -c '^PASS' "$log")
  pids=$(grep -oE 'alula_app:[0-9]+' "$rl" 2>/dev/null | cut -d: -f2 | sort -u)
  k=""; for p in $pids; do k+=$(grep -E "alula_app\[$p\]" <<<"$klog" | grep -oE 'in libflutter_linux_gtk.so\[[0-9a-f]+|segfault|general protection|in lib[^ \[]+' | head -1); done
  h=$(grep -cE 'corrupted|invalid next size|double free|free\(\)|malloc\(\)' "$rl" 2>/dev/null)
  s=$(grep -c 'Failed to cleanup compositor shaders' "$rl" 2>/dev/null)
  x=$(grep -cE 'BadAccess|GLXBad|X Error' "$rl" 2>/dev/null)
  tot=$((tot+1)); [[ $pass == 4 && -z $k && $h == 0 ]] && ok=$((ok+1)); [[ -n $k ]] && crashes=$((crashes+1)); [[ $h != 0 ]] && heap=$((heap+1)); shader=$((shader+s))
  printf '%-12s pass=%s/4 kernel=%-40s heapmsg=%s shader=%s x11=%s\n' "$name" "$pass" "${k:--}" "$h" "$s" "$x"
done
printf 'TOTAL %s: %s runs, %s full pass, %s kernel-recorded crashes, %s glibc heap aborts, %s shader warnings\n' "$1" "$tot" "$ok" "$crashes" "$heap" "$shader"
