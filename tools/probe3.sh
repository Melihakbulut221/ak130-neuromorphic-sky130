#!/bin/bash
docker run --rm ghcr.io/librelane/librelane:3.0.17 sh -c '
D=$(python3 -c "import librelane,os;print(os.path.dirname(librelane.__file__))")
echo ==== PDNCFG; cat $D/scripts/openroad/common/pdn_cfg.tcl
echo ==== PDNTCL; cat $D/scripts/openroad/pdn.tcl
cat > /tmp/h.tcl <<X
foreach c {add_pdn_ring add_pdn_connect add_pdn_stripe define_pdn_grid pdngen} { catch {help \$c} m; puts \$m }
exit
X
openroad -no_splash -exit /tmp/h.tcl 2>&1 | head -80
python3 - <<X
import re
s=open("$D/steps/openroad.py").read()
i=s.index("class GeneratePDN")
print(s[i:i+2500])
X
' 2>&1 | grep -v "Pulling\|Download\|Verifying\|Pull complete\|Waiting\|^#"
