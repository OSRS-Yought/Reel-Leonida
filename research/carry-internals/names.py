#!/usr/bin/env python3
"""names.py: 64-bit model key -> name, from the DurtyFree data dumps (peds.json,
DrawableList.ini, FragmentList.ini). The key is MurmurHash3_x64_128 low64 of the lower-case
name (VISE docs/modding-guide.md). Used by tables.py."""
import json, mmh3, os, re
def key(name): return mmh3.hash64(name.lower().encode(), 0, signed=False)[0]
def load(dirs=("/tmp/dd", "/tmp/dump")):
    names = {}
    for d in dirs:
        p = os.path.join(d, "peds.json")
        if os.path.exists(p):
            for e in json.load(open(p)):
                if e.get("Name"): names[key(e["Name"])] = e["Name"]
        for f in ("DrawableList.ini", "FragmentList.ini"):
            p = os.path.join(d, f)
            if os.path.exists(p):
                for line in open(p, errors="replace"):
                    n = line.strip().split("=")[0].split(",")[0].strip()
                    n = re.sub(r"\.(ydr|yft|#dr|#ft)$", "", n)
                    if n and " " not in n: names[key(n)] = n
    return names
