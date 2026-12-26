#!/usr/bin/env python3
"""fn.py <rva hex> [...]: disassemble whole functions from the stored bytes (follows forward
branches to find the end), write each to /tmp/peek/fn/<rva>.txt, and print, per function:
size, calls, tail jumps, rip-relative data refs. With --missing prints mkpeek args for code
targets that are not stored yet."""
import sys, pickle, os
from capstone import Cs, CS_ARCH_X86, CS_MODE_64
from capstone.x86 import X86_OP_MEM, X86_OP_IMM, X86_REG_RIP
mem = pickle.load(open("/tmp/peek/mem.pkl", "rb"))
B = 0x140000000
md = Cs(CS_ARCH_X86, CS_MODE_64); md.detail = True
os.makedirs("/tmp/peek/fn", exist_ok=True)
def func(rva):
    out = []; calls = []; tails = []; data = []; end = rva; a = rva; short = False
    while True:
        chunk = bytes(mem[x] for x in range(a, a + 16) if x in mem)
        if a not in mem or not chunk: short = True; break
        ins = next(md.disasm(chunk, B + a, 1), None)
        if ins is None: short = True; break
        out.append("%08X  %-9s %s" % (a, ins.mnemonic, ins.op_str))
        nxt = a + ins.size
        for op in ins.operands:
            if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
                data.append(nxt + op.mem.disp)
        m = ins.mnemonic
        if m == "call" and ins.operands and ins.operands[0].type == X86_OP_IMM:
            calls.append(ins.operands[0].imm - B)
        elif m.startswith("j") and ins.operands and ins.operands[0].type == X86_OP_IMM:
            t = ins.operands[0].imm - B
            if rva <= t < rva + 0x4000 and (m != "jmp" or t > a or t >= rva):
                if t > end: end = t
                if m == "jmp" and not (rva <= t <= end): tails.append(t)
            else:
                tails.append(t)
        if (m in ("ret", "int3") or (m == "jmp")) and nxt > end:
            break
        a = nxt
        if a - rva > 0x4000: short = True; break
    open("/tmp/peek/fn/%X.txt" % rva, "w").write("\n".join(out) + "\n")
    return a - rva, calls, tails, data, short
missing = "--missing" in sys.argv
need = set()
for arg in sys.argv[1:]:
    if arg.startswith("--"): continue
    rva = int(arg, 16)
    size, calls, tails, data, short = func(rva)
    cs = sorted(set(calls)); ts = sorted(set(tails))
    if not missing:
        print("fn %X size %d%s calls %s tails %s data %s" % (rva, size, " (CUT: bytes missing)" if short else "",
              " ".join("%X" % c for c in cs), " ".join("%X" % t for t in ts), " ".join("%X" % d for d in sorted(set(data)))))
    for t in cs + ts:
        if t not in mem: need.add(t)
    if short: need.add(rva + size)
if missing: print(" ".join("%X:1024" % t for t in sorted(need)))
