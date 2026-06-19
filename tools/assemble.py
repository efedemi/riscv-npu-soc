#!/usr/bin/env python3
"""Minimal RV32I assembler -> hex, for the SoC firmware.

Supports the subset used by the firmware: lui, addi, lw, sw, beq, bne, jal,
and the R-type ALU ops. Two passes (resolve labels, then encode).

Usage: python assemble.py firmware.s  > firmware.hex
"""
import sys, re

REG = {f"x{i}": i for i in range(32)}

def reg(s): return REG[s.strip()]

def imm(s):
    s = s.strip()
    return int(s, 16) if ("0x" in s) else int(s, 10)

def enc_i(op, f3, rd, rs1, im):
    im &= 0xFFF
    return (im << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op

def enc_u(op, rd, im):
    return ((im & 0xFFFFF) << 12) | (rd << 7) | op

def enc_s(op, f3, rs1, rs2, im):
    im &= 0xFFF
    return (((im >> 5) & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((im & 0x1F) << 7) | op

def enc_b(op, f3, rs1, rs2, im):
    im &= 0x1FFF
    return (((im >> 12) & 1) << 31) | (((im >> 5) & 0x3F) << 25) | (rs2 << 20) | \
           (rs1 << 15) | (f3 << 12) | (((im >> 1) & 0xF) << 8) | (((im >> 11) & 1) << 7) | op

def enc_j(op, rd, im):
    im &= 0x1FFFFF
    return (((im >> 20) & 1) << 31) | (((im >> 1) & 0x3FF) << 21) | (((im >> 11) & 1) << 20) | \
           (((im >> 12) & 0xFF) << 12) | (rd << 7) | op

R_OPS = {'add': (0x00, 0), 'sub': (0x20, 0), 'sll': (0x00, 1), 'slt': (0x00, 2),
         'sltu': (0x00, 3), 'xor': (0x00, 4), 'srl': (0x00, 5), 'sra': (0x20, 5),
         'or': (0x00, 6), 'and': (0x00, 7)}
MEM_RE = re.compile(r'(-?\w+)\((x\d+)\)')

def assemble(text):
    pc, labels, insns = 0, {}, []
    for raw in text.splitlines():
        line = raw.split('#')[0].strip()
        if not line:
            continue
        if line.endswith(':'):
            labels[line[:-1].strip()] = pc; continue
        head = line.split()[0]
        if head.endswith(':'):
            labels[head[:-1]] = pc
            line = line[len(head):].strip()
            if not line:
                continue
        insns.append((pc, line)); pc += 4
    out = []
    for pc, line in insns:
        p = re.split(r'[\s,]+', line)
        op = p[0]
        if op == 'addi':  out.append(enc_i(0x13, 0, reg(p[1]), reg(p[2]), imm(p[3])))
        elif op == 'lui': out.append(enc_u(0x37, reg(p[1]), imm(p[2])))
        elif op == 'lw':
            m = MEM_RE.match(p[2]); out.append(enc_i(0x03, 2, reg(p[1]), reg(m.group(2)), imm(m.group(1))))
        elif op == 'sw':
            m = MEM_RE.match(p[2]); out.append(enc_s(0x23, 2, reg(m.group(2)), reg(p[1]), imm(m.group(1))))
        elif op == 'beq': out.append(enc_b(0x63, 0, reg(p[1]), reg(p[2]), labels[p[3]] - pc))
        elif op == 'bne': out.append(enc_b(0x63, 1, reg(p[1]), reg(p[2]), labels[p[3]] - pc))
        elif op == 'jal': out.append(enc_j(0x6F, reg(p[1]), labels[p[2]] - pc))
        elif op in R_OPS:
            f7, f3 = R_OPS[op]
            out.append((f7 << 25) | (reg(p[3]) << 20) | (reg(p[2]) << 15) | (f3 << 12) | (reg(p[1]) << 7) | 0x33)
        else:
            raise SystemExit(f"unknown instruction: {op}")
    return out

if __name__ == '__main__':
    with open(sys.argv[1]) as f:
        for w in assemble(f.read()):
            print(f"{w & 0xFFFFFFFF:08x}")
