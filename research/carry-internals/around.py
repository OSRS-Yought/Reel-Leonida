#!/usr/bin/env python3
"""around.py <call-site rva hex> [lines before] : find the start of the function holding
that address (16-byte aligned, after int3 padding) in the stored bytes, disassemble from
there, and print the instructions leading up to the site."""
import sys, pickle
from capstone import Cs, CS_ARCH_X86, CS_MODE_64
mem = pickle.load(open("/tmp/peek/mem.pkl", "rb"))
B = 0x140000000
md = Cs(CS_ARCH_X86, CS_MODE_64)
def start_of(site):
    a = site & ~0xF
    while a in mem and a - 1 in mem:
        if mem[a - 1] == 0xCC and mem[a] != 0xCC: return a
        a -= 0x10
    return None
def show(site, before=22, after=3):
    s = start_of(site)
    if s is None: print("%X: no function start in stored bytes" % site); return
    code = bytes(mem[x] for x in range(s, site + 64) if x in mem)
    ins = list(md.disasm(code, B + s))
    idx = next((i for i, x in enumerate(ins) if x.address - B + x.size > site), len(ins) - 1)
    print("== site %X in function %X (+%X)" % (site, s, site - s))
    for x in ins[max(0, idx - before): idx + 1 + after]:
        print("  %08X  %-8s %s" % (x.address - B, x.mnemonic, x.op_str))
if __name__ == "__main__":
    show(int(sys.argv[1], 16), int(sys.argv[2]) if len(sys.argv) > 2 else 22)
