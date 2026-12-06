#!/bin/bash
LINES_OUT=1 TAIL_OUT=1 tools/try_chip.sh pico_chip --to OpenROAD.GeneratePDN > /dev/null
D=$(ls -d flow/pico_chip/runs/try/*generatepdn)
F=$(ls $D/*.def)
python3 - $F $D <<'P'
import sys,re
f=open(sys.argv[1]).read()
sn=f[f.index('SPECIALNETS'):f.index('END SPECIALNETS')]
for blk in re.split(r'\n\s*- ',sn)[1:]:
    name=blk.split()[0]
    if name not in('VPWR','VGND'): 
        print('net',name,len(blk)); continue
    print('== net',name)
    for m in re.finditer(r'(met[345]) (\d+) \+ SHAPE (\w+) \( (\d+) (\d+) \) \( (\S+) (\S+) \)',blk):
        l,w,sh,x0,y0,x1,y1=m.groups()
        w=int(w)
        if sh=='RING' or w>=20000: print('  ',l,sh,'w',w/1000,(int(x0)/1000,int(y0)/1000),(x1,y1))
    pads=re.findall(r'\( (u_pwr\S+|u_pad\S+) (\S+) \)',blk)
    print('  pad pins on net:',len(pads),sorted(set(p[0]+'/'+p[1] for p in pads if p[0].startswith('u_pwr'))))
comp=f[f.index('COMPONENTS'):f.index('END COMPONENTS')]
for m in re.finditer(r'- (u_pwr\S+|u_corner\S+) (\S+) \+ (\w+) \( (\d+) (\d+) \) (\w+)',comp): print(m.groups())
import glob
for r in glob.glob(sys.argv[2]+'/*-grid-errors.rpt'):
    t=open(r).read()
    print(r.split('/')[-1], t.count('violation type'), re.findall(r'violation type: (.*)',t)[:0])
    import collections
    print(collections.Counter(re.findall(r'violation type: (.*)',t)))
    if 'VGND' in r: print(t[:900])
P
grep -n "PSM-00[0-9][0-9]\]" $D/*.log | grep -v "PSM-003[89]" | head
