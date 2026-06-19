# =============================================================================
# firmware.s  -  runs on the RV32I CPU; offloads a 2x2 matrix multiply to the
# memory-mapped NPU accelerator, then writes the result matrix into RAM.
#
#   NPU register map (base 0x8000_0000):
#     0x00..0x0C : A[0][0] A[0][1] A[1][0] A[1][1]   (write)
#     0x10..0x1C : B[0][0] B[0][1] B[1][0] B[1][1]   (write)
#     0x20       : CONTROL  (write 1 -> start)
#     0x24       : STATUS   (read bit0 -> done)
#     0x30..0x3C : C[0][0] C[0][1] C[1][0] C[1][1]   (read)
#
#   Computes  A=[[1,2],[3,4]]  x  B=[[5,6],[7,8]]  =  [[19,22],[43,50]]
#   and stores C into RAM words 0..3.
# =============================================================================
    lui  x1, 0x80000      # x1 = NPU base address (0x8000_0000)

    addi x2, x0, 1
    sw   x2, 0(x1)        # A[0][0] = 1
    addi x2, x0, 2
    sw   x2, 4(x1)        # A[0][1] = 2
    addi x2, x0, 3
    sw   x2, 8(x1)        # A[1][0] = 3
    addi x2, x0, 4
    sw   x2, 12(x1)       # A[1][1] = 4

    addi x2, x0, 5
    sw   x2, 16(x1)       # B[0][0] = 5
    addi x2, x0, 6
    sw   x2, 20(x1)       # B[0][1] = 6
    addi x2, x0, 7
    sw   x2, 24(x1)       # B[1][0] = 7
    addi x2, x0, 8
    sw   x2, 28(x1)       # B[1][1] = 8

    addi x2, x0, 1
    sw   x2, 32(x1)       # CONTROL = 1  -> start the NPU

poll:
    lw   x3, 36(x1)       # read STATUS
    beq  x3, x0, poll     # spin until done != 0

    lw   x4, 48(x1)       # C[0][0]
    sw   x4, 0(x0)        # RAM[0]
    lw   x4, 52(x1)       # C[0][1]
    sw   x4, 4(x0)        # RAM[1]
    lw   x4, 56(x1)       # C[1][0]
    sw   x4, 8(x0)        # RAM[2]
    lw   x4, 60(x1)       # C[1][1]
    sw   x4, 12(x0)       # RAM[3]

done:
    jal  x0, done         # halt
