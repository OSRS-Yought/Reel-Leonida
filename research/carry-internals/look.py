#!/usr/bin/env python3
"""look.py: helpers to read the named dumps in /tmp/peek/data.pkl.
  look.py hex NAME [from [to]]       16-byte rows as u64 u64 | u32 x4
  look.py map NAME [count]           sorted 16-byte map rows {u64 key, u64 value}
  look.py find HEX                   every dump holding that u32 or u64 value"""
import pickle, struct, sys
data = pickle.load(open("/tmp/peek/data.pkl", "rb"))
cmd = sys.argv[1]
if cmd == "hex":
    a, b = data[sys.argv[2]][:2]
    lo = int(sys.argv[3], 16) if len(sys.argv) > 3 else 0
    hi = int(sys.argv[4], 16) if len(sys.argv) > 4 else len(b)
    for off in range(lo, min(hi, len(b) - 15), 16):
        q = struct.unpack_from("<QQ", b, off); d = struct.unpack_from("<IIII", b, off)
        print("%04X  %016X %016X   %08X %08X %08X %08X" % ((off,) + q + d))
elif cmd == "map":
    a, b = data[sys.argv[2]][:2]
    n = int(sys.argv[3]) if len(sys.argv) > 3 else len(b) // 16
    for i in range(n):
        k, v = struct.unpack_from("<QQ", b, i * 16)
        print("%3d  %016X  %016X  (u32 %08X)" % (i, k, v, v & 0xFFFFFFFF))
elif cmd == "find":
    v = int(sys.argv[2], 16)
    for name, d in data.items():
        b = bytes(d[1])
        for pat, w in ((struct.pack("<I", v & 0xFFFFFFFF), 4),) + (((struct.pack("<Q", v), 8),) if v > 0xFFFFFFFF else ()):
            i = b.find(pat)
            while i >= 0:
                print("%-8s +%04X (width %d)%s" % (name, i, w, ("  abs %X" % (d[0] + i)) if d[0] else ""))
                i = b.find(pat, i + 1)
