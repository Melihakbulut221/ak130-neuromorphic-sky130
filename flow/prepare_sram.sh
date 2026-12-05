#!/bin/sh
# The OpenRAM .lib files carry max_transition 0.04 ns on their pins, which no
# sky130 cell can meet (the resizer aborts). Use copies with a sane limit.
mkdir -p flow/sramlib
for m in sky130_sram_1kbyte_1rw1r_32x256_8 sky130_sram_2kbyte_1rw1r_32x512_8; do
  src=$(ls ~/pdk/ciel/sky130/versions/*/sky130A/libs.ref/sky130_sram_macros/lib/${m}_TT_1p8V_25C.lib 2>/dev/null | head -1)
  if [ -z "$src" ]; then
    curl -sL -o /tmp/$m.lib https://raw.githubusercontent.com/VLSIDA/sky130_sram_macros/main/$m/${m}_TT_1p8V_25C.lib
    src=/tmp/$m.lib
  fi
  sed 's/max_transition *: *0\.04/max_transition : 1.5/' "$src" > flow/sramlib/${m}_TT_1p8V_25C.lib
  echo "$m: $(grep -h max_transition flow/sramlib/${m}_TT_1p8V_25C.lib | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
  grep -n "default_\|slew_\|capacitive_load_unit\|time_unit" flow/sramlib/${m}_TT_1p8V_25C.lib | head -12
done
