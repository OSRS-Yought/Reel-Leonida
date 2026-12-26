#!/usr/bin/env python3
"""Disassembles stored bytes: dis.py <rva hex> [max bytes]. Stops after a ret/jmp tail when
asked with max 0. Prints call/jmp targets as RVAs."""
import sys, pickle
from capstone import *
mem = pickle.load(open("/tmp/peek/mem.pkl", "rb"))
rva = int(sys.argv[1], 16); mx = int(sys.argv[2], 0) if len(sys.argv) > 2 else 400
buf = bytearray()
a = rva
while a in mem and len(buf) < mx: buf.append(mem[a]); a += 1
md = Cs(CS_ARCH_X86, CS_MODE_64); md.detail = False
B = 0x140000000
for ins in md.disasm(bytes(buf), B + rva):
    print("%08X  %-8s %s" % (ins.address - B, ins.mnemonic, ins.op_str))
