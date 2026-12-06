#!/bin/bash
LINES_OUT=1 TAIL_OUT=1 tools/try_chip.sh pico_chip --to OpenROAD.GeneratePDN > /dev/null
D=$(ls -d flow/pico_chip/runs/try/*generatepdn)
F=$(ls $D/*.def)
python3 - $F $D <<'P'
import sys,re,collections
f=open(sys.argv[1]).read()
sn=f[f.index('SPECIALNETS'):f.index('END SPECIALNETS')]
for blk in re.split(r'\n\s*- ',sn)[1:]:
    name=blk.split()[0]
    if name not in('VPWR','VGND'): continue
    print('== net',name, 'USE' , re.findall(r'\+ USE (\w+)',blk))
    box={'VPWR':(380,185,465,252),'VGND':(1430,150,1515,252)}[name]
    for m in re.finditer(r'(\w+) (\d+) \+ SHAPE (\w+) \( (\d+) (\d+) \) (\( (\S+) (\S+) \)|(\S+))',blk):
        l,w,sh,x0,y0=m.group(1),int(m.group(2)),m.group(3),int(m.group(4))/1000,int(m.group(5))/1000
        if box[0]<=x0<=box[2] and box[1]<=y0<=box[3] and (l in('met3','met4','met5')):
            print('  ',l,sh,'w',w/1000,(x0,y0),m.group(6))
t=open(sys.argv[2]+'/VPWR-grid-errors.rpt').read()
v=re.findall(r'violation type: (.*)\n\tsrcs: (\S+)\n\tbbox = \(([\d.]+), ([\d.]+)\) - \(([\d.]+), ([\d.]+)\) on Layer (\S+)',t)
c=collections.Counter()
for ty,src,x0,y0,x1,y1,l in v:
    s=src.split(':')[1]
    k=re.sub(r'\d+','#',s)
    c[(ty,k[:28],l)]+=1
for k,n in c.most_common(25): print(n,k)
big=[x for x in v if x[0]=='Unconnected shape' and x[6] in('met4','met5','met3')]
print(len(big)); 
for b in big[:14]: print(b)
P
