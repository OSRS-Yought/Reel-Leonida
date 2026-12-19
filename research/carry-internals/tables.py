#!/usr/bin/env python3
"""tables.py: prints the game's carry tables from the stored dumps with model names.
  tables.py animals      the animal table (kind 1): model key, config, model name
  tables.py props        the prop table (kind 0)
  tables.py families     the 97 animal carries sorted into families by three hashes in their settings
  tables.py luau         the same as a Luau list for the in-game test, one of each family first"""
import pickle, struct, sys, collections
import names
N = names.load()
data = pickle.load(open("/tmp/peek/data.pkl", "rb"))
def rows(name, n):
    b = data[name][1]
    return [struct.unpack_from("<QI", b, i * 16) for i in range(n)]
cmd = sys.argv[1] if len(sys.argv) > 1 else "animals"
if cmd in ("animals", "props"):
    for k, v in rows("T1", 161) if cmd == "animals" else rows("T0", 455):
        print("0x%016X  0x%08X  %s" % (k, v, N.get(k, "?")))
elif cmd in ("luau", "families"):
    # The settings object of each carry (batch b10: name "c<HASH>") has three hashes that sort
    # the animal carries into families: +0x24, +0x30, +0x40. One-handed by the neck (ibis) and
    # under the arm (pelican) are known from screenshots; the other labels are guesses.
    def u(b, o): return struct.unpack_from("<I", b, o)[0]
    FAM = {(0xB976E1FB, 0x1310A2B5, 0x1877DBFB): "hang",
           (0x0F34AB75, 0x94F5AFBD, 0xA58028A5): "small",
           (0x5FB3B931, 0x23E631BE, 0x8C66FA8B): "underarm"}
    def family(cfg):
        b = data["c%08X" % cfg][1]
        if u(b, 0x2C) == 0xC36E78E0: return "shoulder"
        return FAM.get((u(b, 0x24), u(b, 0x30), u(b, 0x40)), "mix")
    by = collections.defaultdict(list)
    for k, v in rows("T1", 161):
        by[v].append(N.get(k, "?"))
    def short(ms):
        ms = sorted(m for m in ms if m != "?") or ["?_unnamed_m_00"]
        kind, sex, num = ms[0].split("_", 1)[1].rsplit("_", 2)
        return kind.replace("_", " ") + ("" if num == "00" else " " + num) + ((" +%d" % (len(ms) - 1)) if len(ms) > 1 else "")
    first = [0xF0B34B1B, 0xFDF3060A, 0xFBC1556C, 0x3FBC1CBF, 0xAAD2B3ED, 0x0962D042]   # one of each family, then the likeliest
    order = ["hang", "small", "mix", "underarm", "shoulder"]
    items = sorted(by.items(), key=lambda it: (first.index(it[0]) if it[0] in first else 99,
                                               order.index(family(it[0])), short(it[1])))
    if cmd == "families":
        for v, ms in items:
            b = data["c%08X" % v][1]
            print("0x%08X  %-8s  +24 0x%08X  +30 0x%08X  +40 0x%08X  flags 0x%08X  %s" % (
                v, family(v), u(b, 0x24), u(b, 0x30), u(b, 0x40), u(b, 0xC4),
                ", ".join(sorted(m for m in ms if m != "?"))))
    else:
        for v, ms in items:
            print('    { 0x%08X, "%s: %s" },' % (v, family(v), short(ms)))
