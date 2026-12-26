#!/usr/bin/env python3
"""readpeek.py <tag> [<tag> ...] < log lines
Reads [reel-peek] lines for the given tags. Image bytes go to /tmp/peek/mem.pkl (rva ->
byte); named dumps go to /tmp/peek/data.pkl (name -> [address, bytearray, covered offsets]).
vise.log drops a few lines when many are written at once, so every named dump keeps the
set of 64-byte rows that really arrived, and holes are listed at the end: run the same
request again (a new tag) and feed both logs in; rows merge."""
import sys, pickle, os
tags = sys.argv[1:]
def load(p, d): return pickle.load(open(p, "rb")) if os.path.exists(p) else d
mem = load("/tmp/peek/mem.pkl", {}); data = load("/tmp/peek/data.pkl", {})
n = bad = 0
for line in sys.stdin:
    if "[reel-peek] " not in line: continue
    p = line.split("[reel-peek] ", 1)[1].split()
    if p[0] not in tags or len(p) < 2: continue
    p = p[1:]
    if p[0] in ("END", "START"): continue
    if p[0].startswith("@"):
        d = data.setdefault(p[0][1:], [None, bytearray(), set()])
        if p[1] != "NULL":
            a = int(p[1], 16)
            if d[0] not in (None, a): d[1], d[2] = bytearray(), set()   # moved: old bytes are stale
            d[0] = a
        continue
    if p[0].startswith("="):
        if len(p) < 3 or p[2] == "??": bad += 1; continue
        d = data.setdefault(p[0][1:], [None, bytearray(), set()])
        if len(d) < 3: d.append(set())
        off = int(p[1], 16); b = bytes.fromhex(p[2])
        if len(d[1]) < off + len(b): d[1].extend(b"\0" * (off + len(b) - len(d[1])))
        d[1][off:off + len(b)] = b; d[2].add(off); n += 1; continue
    if p[1] == "??": bad += 1; continue
    rva = int(p[0], 16)
    for k, b in enumerate(bytes.fromhex(p[1])): mem[rva + k] = b
    n += 1
os.makedirs("/tmp/peek", exist_ok=True)
pickle.dump(mem, open("/tmp/peek/mem.pkl", "wb")); pickle.dump(data, open("/tmp/peek/data.pkl", "wb"))
print("rows", n, "unreadable", bad, "image bytes", len(mem))
for k, v in data.items():
    if len(v) < 3: print("  %-8s (old format, no coverage)" % k); continue
    holes = [o for o in range(0, len(v[1]), 64) if o not in v[2]]
    print("  %-8s %s %5d bytes%s" % (k, ("%X" % v[0]) if v[0] else "addr?", len(v[1]),
          "  HOLES at " + " ".join("%X" % h for h in holes) if holes else ""))
