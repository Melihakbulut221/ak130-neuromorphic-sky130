#!/bin/sh
# PicoRV32 (ISC licence) is fetched at a pinned commit; it is not stored in this repository.
curl -sL -o "$(dirname "$0")/picorv32.v" https://raw.githubusercontent.com/YosysHQ/picorv32/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v
wc -l "$(dirname "$0")/picorv32.v"
