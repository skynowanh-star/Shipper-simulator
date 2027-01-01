#!/usr/bin/env python3
"""Original procedural material maps; deterministic RGB, seamless periodic noise."""
from PIL import Image, ImageFilter
import random, math
from pathlib import Path
OUT=Path(__file__).resolve().parents[1]/'assets/visual_v3'
OUT.mkdir(exist_ok=True)
size=512
for name,base,grain,coarse in [('plaster',(171,166,151),6,14),('concrete',(133,137,130),10,16),('roof',(128,123,111),7,13),('earth',(140,139,119),8,14)]:
    r=random.Random(321+len(name))
    # Seamless waves and fine aggregate; natural, neutral substrate, no baked lighting.
    img=Image.new('RGB',(size,size))
    lattices={n:[[r.uniform(-1,1) for _ in range(n)] for _ in range(n)] for n in (4,12,32)}
    def periodic(x,y,n):
        a=x/size*n;b=y/size*n
        ix=int(a);iy=int(b)
        u=a-ix;v=b-iy
        u=u*u*(3-2*u);v=v*v*(3-2*v)
        g=lattices[n]
        return (g[iy%n][ix%n]*(1-u)+g[iy%n][(ix+1)%n]*u)*(1-v)+(g[(iy+1)%n][ix%n]*(1-u)+g[(iy+1)%n][(ix+1)%n]*u)*v
    for y in range(size):
        for x in range(size):
            noise=(periodic(x,y,4)*.6+periodic(x,y,12)*.3+periodic(x,y,32)*.1)*coarse
            n=noise+r.gauss(0,grain)
            if name=='concrete':
                # Concrete expansion joints repeated in the tile.
                if min(x%256, 256-x%256, y%256,256-y%256)<2:n-=25
            if name=='roof' and y%32<2:n-=16
            img.putpixel((x,y),tuple(max(0,min(255,round(c+n))) for c in base))
    img.save(OUT/(name+'.png'),optimize=True)
