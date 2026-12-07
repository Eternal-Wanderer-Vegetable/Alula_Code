import re, subprocess, sys, bisect
run = sys.argv[1]; symfile = sys.argv[2]
text = open(run, errors="replace").read()
maps = []
for m in re.finditer(r"^\s*(0x[0-9a-f]+)\s+(0x[0-9a-f]+)\s+0x[0-9a-f]+\s+(0x[0-9a-f]+)\s+\S+\s+(/\S+)", text, re.M):
    maps.append((int(m[1],16), int(m[2],16), int(m[3],16), m[4]))
def where(a):
    for s,e,off,p in maps:
        if s <= a < e:
            base = s - off
            return p.rsplit("/",1)[-1], a-base
    return None, None
nm = subprocess.run(["nm","-C","--defined-only",symfile],capture_output=True,text=True).stdout.split("\n")
syms = sorted((int(l.split()[0],16), l.split(None,2)[2]) for l in nm if len(l.split(None,2))==3)
keys=[s[0] for s in syms]
sig = re.search(r"Thread .* received signal \S+", text); print(sig[0] if sig else "?")
for m in re.finditer(r"^#(\d+)\s+(0x[0-9a-f]+)? ?(?:in )?(.*)$", text, re.M):
    if not m[2]: print(f"#{m[1]} {m[3][:110]}"); continue
    a=int(m[2],16); lib,off=where(a)
    extra=""
    if lib=="libapp.so":
        i=bisect.bisect_right(keys,off)-1
        if i>=0: extra=f"{syms[i][1]}+0x{off-syms[i][0]:x}"
    print(f"#{m[1]:>2} {lib or '??':28} +0x{(off or 0):x} {extra}")
