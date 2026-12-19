#!/usr/bin/env python3
"""tables.py: prints the game's carry tables from the stored dumps with model names.
  tables.py animals      the animal table (kind 1): model key, config, model name
  tables.py props        the prop table (kind 0)
  tables.py luau         the animal carries as a Luau list for the in-game test, best guesses
                         for a hand-sized fish first"""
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
elif cmd == "luau":
    by = collections.defaultdict(list)
    for k, v in rows("T1", 161):
        by[v].append(N.get(k, "?"))
    # Order: shapes closest to a limp fish first, then small animals, birds, big animals.
    order = ["iguana_green_m_00", "snake", "rat_", "mouse", "squirrel", "frog", "toad", "iguana", "monitor",
             "caiman", "rabbit", "muskrat", "nutria", "opossum", "otter", "skunk", "raccoon", "armadillo",
             "bat_", "crab", "turtle", "tortoise", "crb_", "cat_", "fox", "bobcat", "coyote", "dog_",
             "alligator", "crocodile", "deer", "goat", "sheep", "panther"]
    def rank(item):
        nm = sorted(m for m in item[1] if m != "?")[0] if any(m != "?" for m in item[1]) else "?"
        for i, o in enumerate(order):
            if any(o in x for x in item[1]): return (i, nm)
        return (len(order), nm)
    for v, ms in sorted(by.items(), key=rank):
        ms = sorted(m for m in ms if m != "?") or ["?_unnamed_m_00"]
        kind, sex, num = ms[0].split("_", 1)[1].rsplit("_", 2)
        short = kind.replace("_", " ") + ("" if num == "00" else " " + num)
        more = (" +%d" % (len(ms) - 1)) if len(ms) > 1 else ""
        print('    { 0x%08X, "%s%s" },' % (v, short, more))
