    .section .init
    .globl _start
_start:
    li   sp, 0x1000
    jal  main
1:  j    1b
