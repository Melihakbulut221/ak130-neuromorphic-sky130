#!/bin/sh
# fw/build.sh <out.hex>: compile the firmware to 32-bit hex words
set -e
cd "$(dirname "$0")"
CC=riscv64-unknown-elf
$CC-gcc -march=rv32i -mabi=ilp32 -Os -ffreestanding -nostdlib -Wall -T link.ld -o /tmp/fw.elf crt0.S main.c
$CC-objcopy -O binary /tmp/fw.elf /tmp/fw.bin
$CC-size /tmp/fw.elf
python3 - "$1" <<'PY'
import sys, struct
d = open('/tmp/fw.bin', 'rb').read()
d += b'\0' * (-len(d) % 4)
w = struct.unpack('<%dI' % (len(d) // 4), d)
open(sys.argv[1], 'w').write('\n'.join('%08x' % x for x in w) + '\n')
open(sys.argv[1].replace('.hex', '.vh'), 'w').write('localparam NFW = %d;\n' % len(w))
print('firmware words:', len(w))
PY
