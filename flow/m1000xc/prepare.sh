#!/bin/sh
# PicoRV32 (ISC licence) is fetched at a pinned commit; the node macro views come from results/node/macro (flow "node").
D="$(dirname "$0")"
curl -sL -o "$D/picorv32.v" https://raw.githubusercontent.com/YosysHQ/picorv32/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v
mkdir -p "$D/macro"
cp "$D"/../../results/node/macro/*.lef "$D"/../../results/node/macro/*.lib "$D/macro/"
gunzip -c "$D/../../results/node/macro/ak_node.gds.gz" > "$D/macro/ak_node.gds"
ls -la "$D/macro"
