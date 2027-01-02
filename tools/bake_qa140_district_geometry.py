"""Bake the checked fictional district structures into compact tile meshes.
Only source-provided placement polygons/rectangles; no external asset download.
Walls & fences are exact collision geometry; facade details are separate.
"""
from pathlib import Path
import json, math, collections, random
import osm_to_glb as osm
ROOT=Path(__file__).resolve().parents[1]; ZONE=ROOT/'assets/zones/osm_city_v2'
d=json.loads(json.loads((ZONE/'district_expansion.tres').read_text().split('json_data = ')[1]))
PALETTE=['d7c9b2','c2c8b5','b9c8cf','d3bba3','d5d2c5','c7afa4','b7beab','c9b8a0','b5b8c0']
def color(s):return tuple(int(s[i:i+2],16)/255 for i in (0,2,4))+(1.,)
# Four distinct wall colors group district façades without many draw calls.
MATS=[(f'DistrictWall{i:02}',color(v)) for i,v in enumerate(PALETTE)]
MATS += [('DistrictRoof',color('aa9382')),('DistrictGlass',color('344d52')),('DistrictTrim',color('665e52')),
         ('DistrictFenceGreen',color('989c80')),('DistrictFenceBuild',color('788783')),('DistrictMetal',color('adb3ae')),
         ('DistrictConstruction',color('a88357')),('DistrictConstructionSteel',color('646a6e')),('DistrictWallColored',(1.,1.,1.,1.)),('DistrictFenceHedge',color('57713f')),('DistrictHedgeCrown',color('71854a'))]
osm.MATERIALS=tuple(MATS)
TILE=160.
meshmap={}
def mesh(mat,at):
    tx,tz=math.floor(at[0]/TILE),math.floor(at[1]/TILE)
    k=(mat,tx,tz)
    if k not in meshmap:
        m=osm.Mesh(f'{MATS[mat][0]}_Tile_{100+tx}_{100+tz}',mat)
        m.origin=((tx+.5)*TILE,0.,(tz+.5)*TILE)
        m.deterministic=True
        meshmap[k]=m
    return meshmap[k]
def tri(m,a,b,c,up=False):
    ox,_,oz=m.origin
    m.tri((a[0]-ox,a[1],a[2]-oz),(b[0]-ox,b[1],b[2]-oz),(c[0]-ox,c[1],c[2]-oz),upward=up)
def quad(m,a,b,c,e):
    tri(m,a,b,c);tri(m,a,c,e)
def ring_rect(x,z,yaw,w,d):
    co,si=math.cos(yaw),math.sin(yaw)
    return [(x+a*co+b*si,z-a*si+b*co) for a,b in [(-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)]]
def boxsolid(m,ring,y0,y1,roof=True):
    for a,b in zip(ring,ring[1:]+ring[:1]):
        quad(m,(a[0],y0,a[1]),(a[0],y1,a[1]),(b[0],y1,b[1]),(b[0],y0,b[1]))
    if roof:
        for i,j,k in osm.ear_clip(osm.polygon(ring)):
            tri(m,(ring[i][0],y1,ring[i][1]),(ring[j][0],y1,ring[j][1]),(ring[k][0],y1,ring[k][1]),True)
def panel(m,a,b,normal,out,h0,h1,left,right):
    u,v=a;t=(b[0]-a[0],b[1]-a[1]);L=math.hypot(*t)
    if L<.4:return
    dx,dz=t[0]/L,t[1]/L
    def pt(t,y):return (u+dx*t+normal[0]*out,y,v+dz*t+normal[1]*out)
    quad(m,pt(left,h0),pt(left,h1),pt(right,h1),pt(right,h0))
def building(ring,h,style,gap,seed):
    ring=osm.polygon([tuple(v) for v in ring])
    if len(ring)<3:return
    p=(sum(x for x,z in ring)/len(ring),sum(z for x,z in ring)/len(ring))
    wall=mesh(style%len(PALETTE),p)
    roof=mesh(9,p)
    boxsolid(wall,ring,0.,h,False)
    for i,j,k in osm.ear_clip(ring):tri(roof,*[(ring[n][0],h,ring[n][1]) for n in (i,j,k)],True)
    glass=mesh(10,p);trim=mesh(11,p)
    for i,(a,b) in enumerate(zip(ring,ring[1:]+ring[:1])):
        L=math.dist(a,b)
        if L<1.8:continue
        dx,dz=(b[0]-a[0])/L,(b[1]-a[1])/L
        normal=(dz,-dx)
        # Continuous cornice/roof shadow seam and varied facade bays. Existing
        # real shop models remain highest detail; extensions use true 3D planes
        # for glass, reveals and entry awnings on irregular party-wall outlines.
        panel(trim,a,b,normal,.018,h-.18,h-.02,.05,L-.05)
        # Limit meshes on distant interior blocks; no billboard textures.
        cols=max(1,min(6 if gap<25 else 3,round(L/(3.1 if gap<25 else 4.7))))
        floors=max(1,min(4 if gap<25 else 2,int((h-1.)/2.65)))
        for floor in range(floors):
            for c in range(cols):
                # Windows spaced as connected Vietnamese tube-house bays.
                cx=(c+.5)*L/cols
                width=min(1.65,L/cols*.67)
                base=.62+floor*2.65
                ht=2.0 if floor==0 and (seed+c+i)%3==0 else 1.32
                if base+ht+.12>h-.2:continue
                if gap<25:panel(trim,a,b,normal,.018,base-.08,base+ht+.08,cx-width*.5-.07,cx+width*.5+.07)
                panel(glass,a,b,normal,.039,base,base+ht,cx-width*.5,cx+width*.5)
                if gap<18 and floor>0 and (seed+c+i)%4==0:
                    # Balcony/slab with physical depth (kept <.13m outside
                    # checked footprint so it cannot block legal walkway).
                    center=((a[0]+dx*cx+normal[0]*.035),(a[1]+dz*cx+normal[1]*.035))
                    yaw=-math.atan2(dz,dx)
                    boxsolid(trim,ring_rect(*center,yaw,width+.2,.17),base-.18,base-.06)
        # Explicit narrow vertical divisions for a continuous wall of homes,
        # avoiding bland stretched warehouses.
        for c in range(1,cols):
            k=c*L/cols
            panel(trim,a,b,normal,.014,.05,h-.2,k-.035,k+.035)
for i,row in enumerate(d['lots']):
    x,z,y,w,dep,h,s,gap=row
    building(ring_rect(x,z,y,w,dep),h,s,gap,i)
for i,(ring,h,s,gap) in enumerate(d['polygons']):
    building(ring,h,s,gap,i+len(d['lots']))
for x,z,y,w,h,k in d['fences']:
    if k==2:
        # A trimmed green hedge on a low masonry planter is visibly solid.
        # Keep the collision shell matching the data's 20cm checked footprint;
        # the small leaf crown projects only 4cm, no hidden blocking volume.
        base=mesh(12,(x,z));boxsolid(base,ring_rect(x,z,y,w,.20),0.,.27)
        hedge=mesh(18,(x,z));boxsolid(hedge,ring_rect(x,z,y,w,.20),.27,h)
        crown=mesh(19,(x,z))
        for j in range(max(1,math.ceil(w/1.6))):
            n=max(1,math.ceil(w/1.6));t=(j+.5)*w/n-w*.5
            u=x+math.cos(y)*t;v=z-math.sin(y)*t
            boxsolid(crown,ring_rect(u,v,y,w/n*.95,.27),h-.07,h+.04+(j%3)*.025)
        continue
    m=mesh(13 if k==1 else 12,(x,z))
    boxsolid(m,ring_rect(x,z,y,w,.20),0.,h)
    # Keep decorative pieces on useful long panels only, not on duplicated
    # short curve segments. Structural colliders remain exact.
    if w>1.8:
        rail=mesh(14,(x,z));boxsolid(rail,ring_rect(x,z,y,w,.24),h-.09,h+.02)
        if w>3.5:
            for f in [-.5,.5]:
                u=x+math.cos(y)*w*f;v=z-math.sin(y)*w*f
                boxsolid(rail,ring_rect(u,v,y,.14,.24),0.,h+.08)
        if k==1:
            for t in range(1,int(w/1.15)):
                u=x+math.cos(y)*(t*1.15-w/2);v=z-math.sin(y)*(t*1.15-w/2)
                boxsolid(rail,ring_rect(u,v,y,.035,.22),.1,h-.15,False)
for x,z,w,kind in d['construction']:
    # Small brick stacks and the steel posts of a work site, behind the checked
    # external closed fence. These props are non-accessible and decorative.
    brick=mesh(15,(x,z));steel=mesh(16,(x,z))
    for i in range(3):
        x0=x+(i-1)*w*.26
        boxsolid(brick,ring_rect(x0,z,0.,w*.18,w*.29),0.,.55+.2*(i%2))
    for i in (-1.,1.):
        for j in (-1.,1.):
            boxsolid(steel,ring_rect(x+i*w*.35,z+j*w*.35,0.,.12,.12),0.,2.2+kind*.35)
    boxsolid(steel,ring_rect(x,z-w*.35,0.,w*.73,.1),2.1+kind*.35,2.23+kind*.35)
    boxsolid(steel,ring_rect(x,z+w*.35,0.,w*.73,.1),2.1+kind*.35,2.23+kind*.35)
# Merge nine wall-color materials into one colored structural mesh per tile.
# This reduces actual draw calls AND physics body count, while preserving the
# palette through vertex colors and the shared runtime triplanar PBR material.
merged={}
for (mat,tx,tz),src in meshmap.items():
    if mat>=9:
        merged[(mat,tx,tz)]=src
        continue
    key=(17,tx,tz)
    if key not in merged:
        dst=osm.Mesh(f'DistrictWallColored_Tile_{100+tx}_{100+tz}',17)
        dst.origin=src.origin;dst.colors=[];merged[key]=dst
    dst=merged[key]
    k=len(dst.position)
    dst.position.extend(src.position);dst.normal.extend(src.normal)
    dst.colors.extend([tuple(round(v*255) for v in MATS[mat][1])]*len(src.position))
    dst.indices.extend(i+k for i in src.indices)
path=ZONE/'district_geometry.glb'
path.write_bytes(osm.glb_bytes(list(merged.values())))
print(f'{path.name}: {path.stat().st_size:,} bytes; {sum(m.triangles for m in merged.values()):,} triangles in {len(merged)} static tile batches')
