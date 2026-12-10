#!/bin/sh
# PicoRV32 (ISC licence) is fetched at a pinned commit; the tile macro views come from results/tile/macro (flow "tile").
D="$(dirname "$0")"
curl -sL -o "$D/picorv32.v" https://raw.githubusercontent.com/YosysHQ/picorv32/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v
mkdir -p "$D/macro"
cp "$D"/../../results/tile/macro/*.lib "$D/macro/"
gunzip -c "$D/../../results/tile/macro/ak_tile.gds.gz" > "$D/macro/ak_tile.gds"
# The tile's only met5 metal is its power straps, which are pins.  Magic writes a met5 obstruction over the rest of the
# tile, and the top-level power grid would then stop at every tile: drop it, so the top met5 straps cross the tile
# between the tile's own straps and connect to its met4 straps.
python3 "$D/strip_obs.py" "$D/../../results/tile/macro/ak_tile.lef" met5 > "$D/macro/ak_tile.lef"
ls -la "$D/macro"
