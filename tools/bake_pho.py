"""Original metre-scale section models. Run from project root with numpy, Pillow and DejaVu Sans."""
from pathlib import Path
import json, struct, random
from math import sin, cos, pi, tau
import numpy as np
from PIL import Image, ImageDraw, ImageFont

out=Path('assets/pho')
out.mkdir(exist_ok=True)
rng=random.Random(42)
V=np.asarray
ink='161c26'
rubber='24252a'
silver='a5b0b6'
steel='47535b'
glass='203446'
ivory='ebe6d5'
red='ff3022'
skin='c58861'
orange='dc531c'
blue='233754'
labels=['GIAO NHANH','CƠM TẤM','TẠP HÓA','HỦ TIẾU','SỬA XE','CÀ PHÊ','BÁNH MÌ','NHÀ THUỐC','TRÀ ĐÁ','CHỢ NHỎ']
colors=['ad3c12','ac3320','1a5947','903829','174e86','553321','e5962a','09716b','196388','943433']
atlas=Image.new('RGB',(1024,1024),'white')
draw=ImageDraw.Draw(atlas)
for i,label in enumerate(labels):
    x,y=i%2*512,i//2*128
    draw.rectangle((x,y,x+511,y+127),'#'+colors[i])
    draw.rectangle((x+8,y+8,x+503,y+119),outline='#ffe6a4',width=3)
    font=ImageFont.truetype('DejaVuSans-Bold.ttf',58)
    draw.text((x+256,y+67),label,font=font,anchor='mm',fill='#fff3d4',stroke_width=2,stroke_fill='#3b2921')
noise=np.random.default_rng(12).normal(0,9,(384,1024))
a=np.array(atlas)
a[640:]=np.clip(242+noise[:,:,None],0,255)
Image.fromarray(a).save(out/'street.png')

def start():
    global doc,buf,groups
    doc=dict(asset={'version':'2.0'},scene=0,scenes=[dict(nodes=[])],nodes=[],bufferViews=[],accessors=[],meshes=[],
             images=[dict(uri='street.png')],textures=[dict(source=0)],materials=[])
    buf=bytearray()
    groups=[]
    for name,m,r,e in [('matte',0,.78,0),('enamel',.28,.24,0),('alloy',.74,.32,0),('lamps',.1,.23,1),('cloth',0,.91,0),('sign',0,.52,.42)]:
        mat=dict(name=name,pbrMetallicRoughness=dict(baseColorTexture=dict(index=0),metallicFactor=m,roughnessFactor=r))
        if e:
            mat.update(emissiveFactor=[e,e*.83,e*.57] if name=='sign' else [1,.08,.02],emissiveTexture=dict(index=0))
        doc['materials'].append(mat)

def node(name,pos=(0,0,0),parent=None):
    global group,origin
    origin=V(pos)
    group={}
    idx=len(groups)
    groups.append((group,origin))
    p=doc['scenes'][0] if parent is None else doc['nodes'][parent]
    p.setdefault('nodes' if parent is None else 'children',[]).append(idx)
    doc['nodes'].append(dict(name=name,translation=(origin-(0 if parent is None else groups[parent][1])).tolist()))
    return idx

def data(a):
    a=np.ascontiguousarray(a,dtype='<u4' if a.ndim==1 else '<f4')
    view=len(doc['bufferViews'])
    doc['bufferViews'].append(dict(buffer=0,byteLength=a.nbytes,byteOffset=len(buf)))
    buf.extend(a.tobytes())
    doc['accessors'].append(dict(bufferView=view,componentType=5125 if a.ndim==1 else 5126,count=len(a),
        type='SCALAR' if a.ndim==1 else 'VEC'+str(a.shape[1]),min=np.atleast_1d(a.min(0)).tolist(),max=np.atleast_1d(a.max(0)).tolist()))
    return view

def save(name):
    # The commuter has no independent steering or body animations. Bake
    # stationary parts into one surface, retaining two rolling wheel pivots.
    if name=='commuter':
        dest=groups[0][0]
        for i,(g,at) in enumerate(groups):
            if doc['nodes'][i]['name'].startswith('Wheel'):continue
            if i:
                for m,(p,f,c,u) in g.items():
                    pp,ff,cc,uu=dest.setdefault(m,([],[],[],[]))
                    ff.extend(V(f)+len(pp))
                    pp.extend(V(p)+at)
                    cc.extend(c)
                    uu.extend(u)
                g.clear()
    for i,(g,_) in enumerate(groups):
        if name=='commuter' or name.startswith('walker') or doc['nodes'][i]['name'].startswith('Wheel'):
            merged=([],[],[],[])
            pp,ff,cc,uu=merged
            for p,f,c,u in g.values():
                ff.extend(V(f)+len(pp))
                pp.extend(p)
                cc.extend(c)
                uu.extend(u)
            if pp:g={0:merged}
        if not g:continue
        parts=[]
        for m,(p,f,c,uv) in sorted(g.items()):
            p=V(p);f=V(f)
            b=p[f]
            n=np.zeros_like(p)
            normal=np.cross(b[:,1]-b[:,0],b[:,2]-b[:,0])
            for j in range(3):np.add.at(n,f[:,j],normal)
            n/=np.maximum(1e-10,np.linalg.norm(n,axis=1,keepdims=True))
            parts.append(dict(attributes=dict(POSITION=data(p),NORMAL=data(n),COLOR_0=data(V(c)),TEXCOORD_0=data(V(uv))),indices=data(f.flatten()),material=m))
        doc['nodes'][i]['mesh']=len(doc['meshes'])
        doc['meshes'].append(dict(primitives=parts))
    doc['buffers']=[dict(byteLength=len(buf))]
    s=json.dumps(doc,separators=(',',':')).encode()
    s+=b' '*(-len(s)%4)
    (out/(name+'.glb')).write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(s)+len(buf),len(s),0x4e4f534a)+s+struct.pack('<II',len(buf),0x004e4942)+buf)

def add(points,faces,color,m=0,coords=None):
    p,f,c,u=group.setdefault(m,([],[],[],[]))
    v=V(points,dtype=float)-origin
    f.extend(V(faces)+len(p));p.extend(v)
    rgb=(V(list(bytes.fromhex(color)))/255)**2.2
    c.extend([rgb]*len(v))
    u.extend(coords if coords is not None else np.column_stack(((v[:,0]+v[:,2])*.16+.5,.81+.16*np.sin(v[:,1]*3))))

def sign(i,y,z,w,h):
    x=i%2*.5;t=i//2*.125
    add([(-w/2,y-h/2,z),(w/2,y-h/2,z),(w/2,y+h/2,z),(-w/2,y+h/2,z)],[(0,1,2),(0,2,3)],'ffffff',5,
        [(x+.003,t+.122),(x+.497,t+.122),(x+.497,t+.003),(x+.003,t+.003)])

def shell(rings,color,m=0,closed=False):
    n=len(rings[0])
    faces=[]
    for j in range(len(rings) if closed else len(rings)-1):
        for i in range(n):
            a=j*n+i;b=j*n+(i+1)%n
            faces.extend([(a,(a+n)%(len(rings)*n),b),(b,(a+n)%(len(rings)*n),(b+n)%(len(rings)*n))])
    if not closed:
        k=(len(rings)-1)*n
        for i in range(1,n-1):faces.extend([(0,i,i+1),(k,k+i+1,k+i)])
    add(np.reshape(rings,(-1,3)),faces,color,m)

def loft(rows,color,m=0,n=12,power=1):
    # y, half-width, half-depth, forward offset, optional lateral offset
    t=np.arange(n)*tau/n
    curve=lambda a:np.sign(a)*abs(a)**power
    shell([np.column_stack((curve(np.cos(t))*w+(off[0] if off else 0),np.full(n,y),curve(np.sin(t))*d+z)) for y,w,d,z,*off in rows],color,m)

def oval(pos,r,color,m=0,n=10):
    x,y,z=pos;a,b,d=r
    loft([(y+b*sin(t),a*cos(t),d*cos(t),z,x) for t in np.linspace(-1.48,1.48,7)],color,m,n)

def bar(a,b,r,color,m=0,end=None,n=8):
    a=V(a);b=V(b);d=b-a;d=d/np.linalg.norm(d)
    x=np.cross(d,[0,0,1] if abs(d[2])<.9 else [1,0,0]);x/=np.linalg.norm(x)
    z=np.cross(x,d)
    v=V([x*cos(i*tau/n)+z*sin(i*tau/n) for i in range(n)])
    shell([a+v*r,b+v*(r if end is None else end)],color,m)

def ring(pos,r,w,color,m=0,n=28):
    # Axle on X
    shell([[V(pos)+[-w*sin(t),cos(u)*(r+w*cos(t)),sin(u)*(r+w*cos(t))] for u in np.arange(n)*tau/n] for t in np.arange(8)*tau/8],color,m,True)

def wheel(x,z,r,w,car=False):
    node(('WheelFront' if z<0 else 'WheelRear')+('L' if x<0 else 'R' if x else ''),(x,r,z),steering if not car and z<0 else None)
    ring((x,r,z),r-w,w,rubber)
    if car:bar((x-w,r,z),(x+w,r,z),r*.92,rubber,n=24)
    for s in [-1,1] if not car else [np.sign(x)]:
        xx=x+s*w*.93
        ring((xx,r,z),r*.67,.014,silver,2,24)
        bar((x,r,z),(xx,r,z),r*(.65 if car else .33),steel,2,n=18)
        for j in range(7):
            a=j*tau/7
            bar((xx,r,z),(xx,r+r*.66*cos(a),z+r*.66*sin(a)),.024 if car else .014,silver,2,.012,5)
        bar((xx,r,z),(xx+s*.012,r,z),.044,silver,2)

def human(i=0,bike=False):
    jacket=['ffffff','964829','678468','c9d6dc','204c66','d49254','a65165','9ba9ab'][i]
    trousers=[blue,'493d32','302e38'][i%3]
    base=.8 if bike else .91
    z=.06 if bike else 0
    node('RiderShipper' if bike else 'Walker',(0,base,z))
    tilt=.14 if bike else .015
    def torso(y,w,d):return (base+y,w,d,z-y*tilt*2)
    loft([torso(*a) for a in [(-.045,.16,.106),(.01,.177,.127),(.06,.168,.113),(.075,.18,.119),(.13,.165,.106),(.27,.187,.125),(.38,.21,.115),(.43,.204,.095),(.476,.104,.084)]],jacket,4,16,.8)
    loft([torso(.44,.099,.088),torso(.49,.095,.086)],ink)
    if bike:
        for h in [.093,.34]:
            loft([torso(h,.191,.129),torso(h+.026,.194,.13)],'d9e2af')
        for s in [-1,1]:
            bar((s*.13,.93,.119),(s*.14,1.21,.04),.017,ink)
    oval((0,base-.025,z),(.174,.115,.134),trousers)
    h=base+.61
    f=z-tilt
    bar((0,h-.19,f+.024),(0,h-.02,f),.069,skin)
    loft([(h+dy,w,d,f+o) for dy,w,d,o in [(-.122,.04,.055,-.04),(-.09,.076,.088,-.024),(-.02,.092,.102,-.01),(.06,.092,.11,.003),(.118,.065,.082,0),(.14,.026,.043,0)]],skin,n=14)
    oval((0,h-.028,f-.112),(.017,.025,.021),skin)
    oval((0,h-.067,f-.106),(.026,.005,.005),'804438')
    oval((0,h+.048,f+.037),(.104,.115,.102),ink)
    for s in [-1,1]:
        oval((.094*s,h-.02,f),(.016,.033,.021),skin,n=6)
        oval((s*.039,h,f-.105),(.014,.006,.006),ink,n=6)
        bar((s*.023,h+.018,f-.109),(s*.063,h+.022,f-.094),.005,ink)
    if bike:
        loft([(h-.025,.119,.139,f+.007),(h+.018,.13,.154,f),(h+.085,.122,.144,f),(h+.143,.089,.105,f),(h+.168,.043,.057,f)],'112d49',1,20)
        loft([(h-.035,.121,.14,f+.008),(h-.018,.124,.144,f+.006)],ivory,1,20)
        oval((0,h+.029,f-.134),(.114,.013,.081),ink,1)
        for s in [-1,1]:bar((s*.105,h,f),(s*.056,h-.121,f-.036),.009,ink)
    elif i in (0,2):
        loft([(h+.055,.272,.272,f),(h+.211,.012,.012,f)],'d9b77a',n=18)
    elif i in (5,6):oval((0,h-.04,f+.093),(.104,.196,.08),'302022')
    for s,side in [(-1,'Left'),(1,'Right')]:
        shoulder=(s*.185,base+.393,f+.021)
        elbow=(s*.253,1.03,-.24) if bike else (s*.222,1.046,.03)
        hand=(s*.284,1.014,-.442) if bike else (s*.21,.778,-.053)
        node('Arm'+side,shoulder)
        oval(shoulder,(.075,.074,.082),jacket,4)
        bar(shoulder,elbow,.072,jacket,4,.057)
        oval(elbow,(.057,.059,.058),jacket,4)
        if bike:node('Forearm'+side,elbow)
        bar(elbow,hand,.059,jacket if bike or i%2 else skin,4 if bike or i%2 else 0,.036)
        oval(hand,(.048,.045 if bike else .084,.052),ink if bike else skin)
        if bike:node("Denim"+side)
        hip=(s*.089,base-.015,z)
        knee=(s*.164,.625,-.312) if bike else (s*.097,.49,.006)
        ankle=(s*.182,.31,-.142) if bike else (s*.103,.113,0)
        if not bike:node('Leg'+side,hip)
        bar(hip,knee,.094,trousers,0,.074)
        oval(knee,(.075,.079,.083),trousers)
        bar(knee,ankle,.073,trousers,0,.055)
        x,y,k=ankle
        loft([(y-.082,.06,.138,k-.062,x),(y-.049,.063,.14,k-.062,x),(y-.015,.057,.115,k-.043,x),(y+.024,.053,.067,k,x)],ink,n=10,power=.7)
        loft([(y-.097,.061,.14,k-.062,x),(y-.077,.062,.141,k-.062,x)],ivory,n=10,power=.7)

def bike(name,scooter=False,ai=False):
    global steering
    start()
    paint='12617b' if scooter else 'a82226'
    node('BodyFrame')
    loft([(.305,.113,.21,.02),(.414,.146,.322,.044),(.606,.174,.371,.109),(.705,.181,.416,.17),(.73,.164,.399,.17)],paint,1,16,.68)
    loft([(.7,.158,.421,.17),(.748,.177,.436,.17),(.79,.15,.392,.17)],rubber,0,16,.72)
    bar((0,.31,-.49),(0,.351,.05),.093,ink)
    for s in [-1,1]:
        bar((s*.082,.29,.63),(s*.082,.375,.016),.037,steel,2)
        bar((s*.091,.303,.56),(s*.116,.642,.429),.021,silver,2)
        for j in range(7):
            a=V((s*.091,.303,.56))+V((s*.025,.339,-.131))*(.25+j*.075)
            bar(a,a+[0,.012,-.005],.035,ink)
        bar((s*.08,.38,.012),(s*.177,.38,.012),.114,steel,2,n=16)
        bar((s*.177,.38,.012),(s*.185,.38,.012),.079,silver,2,n=16)
        bar((0,.201,-.14),(s*.244,.201,-.14),.018,ink)
        bar((s*.118,.675,.31),(s*.113,.795,.762),.018,silver,2)
        oval((s*.121,.65,.778),(.045,.025,.032),'ff9922',1)
    bar((.16,.24,.085),(.171,.332,.796),.071,steel,2,.088,14)
    bar((.171,.332,.796),(.171,.335,.818),.078,silver,2)
    bar((.171,.335,.818),(.171,.337,.827),.05,ink)
    loft([(.446,.073,.055,.879),(.6,.1,.09,.816),(.68,.127,.205,.62)],ink)
    loft([(.56,.125,.01,.934),(.685,.125,.01,.934)],ivory,n=12,power=.23)
    oval((0,.72,.808),(.112,.052,.059),red,3)
    loft([(.294,.107 if scooter else .069,.124 if scooter else .082,-.457),(.486,.205 if scooter else .104,.129 if scooter else .085,-.518),(.783,.205 if scooter else .16,.117,-.561),(.94,.1,.088,-.488)],paint,1,16,.67)
    for side in [-1,1]:
        bar((.135*side,.592,-.233),(.134*side,.695,.27),.015,silver,2)
        bar((.095*side,.424,-.384),(.113*side,.686,-.503),.016,steel,2)
        bar((.093*side,.579,.821),(.091*side,.699,.783),.012,ink)
        oval((.068*side,.724,.79),(.083,.049,.057),red,3)
    steering=node('SteeringAssembly',(0,.93,-.515))
    for s in [-1,1]:
        bar((s*.072,.29,-.641),(s*.072,.858,-.505),.027,silver,2)
        bar((0,1.02,-.51),(s*.316,1.014,-.442),.022,ink)
        bar((s*.189,1.028,-.497),(s*.314,1.198,-.529),.011,steel,2)
        oval((s*.319,1.211,-.526),(.074,.048,.026),ink,1)
        oval((s*.319,1.211,-.517),(.064,.038,.021),silver,2)
    oval((0,1.012,-.535),(.193,.093,.112),paint,1,16)
    oval((0,1.016,-.617),(.132,.064,.046),ivory,1,16)
    # Arch above the steering wheel
    for j in range(10):
        def arch(k):return (0,.29+.324*sin(.26+k*.252),-.641+.324*cos(.26+k*.252))
        bar(arch(j),arch(j+1),.033,paint,1)
    wheel(0,-.641,.29,.052)
    wheel(0,.63,.29,.052)
    human(4 if ai else 0,True)
    if not ai:
        node('CargoBox',(0,.8,.58))
        for y,h,w,c in [(.778,.047,.279,ink),(.824,.415,.264,orange),(1.231,.044,.281,ink),(1.272,.026,.275,orange)]:
            loft([(y,w-.01,.222,.596),(y+.014,w,.233,.596),(y+h,w,.233,.596)],c,n=24,power=.29)
        for s in [-1,1]:
            for z in [.385,.812]:bar((s*.245,.813,z),(s*.245,1.241,z),.019,ink)
        for y in [.865,1.161]:loft([(y,.267,.237,.596),(y+.027,.267,.237,.596)],ivory,n=24,power=.29)
        sign(0,1.029,.833,.455,.137)
    save(name)

if __name__=='__main__':
    bike('underbone')
    bike('scooter',True)
    bike('commuter',False,True)
    for i in range(8):
        start()
        human(i)
        save('walker'+str(i))

def auto(name,paint,hatch=False,truck=False):
    start()
    node('Chassis')
    l=2.36 if truck else 1.92 if hatch else 2.15
    loft([(.17,.76,l-.16,0),(.24,.867,l-.042,0),(.312,.9,l,0),(.57,.907,l-.015,0),(.735,.87,l-.056,.016),(.822,.836,l-.172,.073)],paint,1,32,.32)
    roof=1.96 if truck else 1.557 if hatch else 1.396
    front=-2.23 if truck else -1.175
    back=-.69 if truck else 1.76 if hatch else 1.537
    mid=(front+back)*.5
    radius=(back-front)*.5
    t=.26 if truck else .52
    rear=.06 if truck else .135 if hatch else .47
    top=(front+t+back-rear)*.5
    d=radius-(t+rear)*.5
    loft([(.814,.836,radius,mid),(.884,.824,radius-.038,mid),(roof-.097,.694,d+.05,top),(roof-.043,.68,d,top)],glass,1,24,.34)
    loft([(roof-.074,.716,d+.029,top),(roof-.022,.695,d+.012,top),(roof,.636,d-.04,top)],paint,1,24,.34)
    for s in [-1,1]:
        for a,b in [(front+.115,front+t+.069),(mid,top),(back-.094,back-rear-.081)]:
            bar((s*.794,.808,a),(s*.682,roof-.037,b),.051,paint,1)
        bar((s*.846,.816,front+.138),(s*.846,.816,back-.136),.018,silver,2)
        oval((s*.905,.95,front+.325),(.113,.061,.092),paint,1)
        oval((s*.629,.619,-l+.059),(.219,.086,.073),ivory,1)
        oval((s*.633,.64,l-.045),(.211,.09,.077),red,3)
        for k in [mid-.116,back-.289]:bar((s*.896,.703,k),(s*.896,.703,k+.148),.018,silver,2)
        for z in [-l+.783,l-.789]:
            for j in range(12):
                def arc(k):return (s*.905,.341+.371*sin(k*pi/12),z+.371*cos(k*pi/12))
                bar(arc(j),arc(j+1),.027,ink,n=5)
    for j in range(6):
        y=.315+j*.046
        bar((-.438,y,-l),(.438,y,-l),.022,steel,2)
    if truck:
        loft([(.795,.917,1.436,.891),(.855,.948,1.463,.891),(2.256,.948,1.463,.891),(2.316,.923,1.449,.891)],'c5c6bb',2,32,.17)
        for s in [-1,1]:
            for k in range(12):
                y=.926+k*.105
                bar((s*.948,y,-.529),(s*.948,y,2.305),.015,silver,2,n=5)
            for x in [.055,.716]:bar((x*s,.854,2.369),(x*s,2.249,2.369),.023,steel,2)
        sign(0,1.65,2.397,1.29,.328)
    for s in [-1,1]:
        for z in [-l+.783,l-.789]:wheel(s*.841,z,.34,.113,True)
    save(name)

if __name__=='__main__':
    auto('sedan','265272')
    auto('hatch','a83b2a',True)
    auto('truck','ebe6cd',truck=True)

def slab(x,y,z,w,h,d,color,m=0):
    # Bevelled trim and joinery
    a=min(.025,h*.15)
    loft([(y-h*.5,w*.47,d*.46,z,x),(y-h*.5+a,w*.5,d*.5,z,x),(y+h*.5-a,w*.5,d*.5,z,x),(y+h*.5,w*.47,d*.46,z,x)],color,m,12,.19)

def shop(i):
    start()
    node('Shop')
    trim=colors[i]
    slab(0,1.33,.03,4.47,2.67,.1,ink)
    for s in [-1,1]:
        slab(s*2.12,1.32,.12,.27,2.66,.22,trim)
        slab(s*1.55,1.179,.103,.84,2.25,.09,glass,1)
        for k in range(4):
            slab(s*1.55,.38+k*.413,.164,.838,.045,.08,silver)
            for j in range(5):
                x=s*(1.25+j*.142)
                bar((x,.411+k*.413,.165),(x,.57+k*.413,.165),.048,rng.choice([trim,'b7ab83','828e72','96533b']),n=5)
    for k in range(4):
        x=(k-1.5)*.53
        slab(x,1.115,.118,.511,2.18,.073,'24323a' if i%3 else '525857',1)
        slab(x-.254,1.115,.171,.046,2.2,.048,silver)
        slab(x,.29,.175,.49,.51,.049,trim)
        if i%3==0:
            for j in range(11):slab(x,.624+j*.146,.186,.514,.018,.024,steel)
    slab(0,2.939,.142,4.58,.855,.233,trim)
    sign(i,2.94,.263,4.426,.79)
    for k in range(16):
        x=(k-7.5)*.284
        color=trim if k%4<3 else ivory
        loft([(2.141,.147,.047,.825,x),(2.282,.147,.047,.825,x),(2.585,.147,.045,.148,x)],color,n=8,power=.2)
    for k in range(3):
        bar((-2.34,3.63+k*.105,.34),(2.34,3.63+k*.105,.34),.016,ink,n=5)
    for s in [-1,1]:
        bar((2.13*s,2.034,.15),(2.13*s,2.25,.838),.021,steel)
        bar((2.13*s,3.47,.07),(2.13*s,3.92,.359),.032,steel)
    save('shop'+str(i))

def balcony(i):
    start()
    node('Balcony')
    c=['e7d7b4','aec0bb','d09a79'][i]
    slab(0,.04,.298,4.53,.165,.78,c)
    for y in [.19,.86,1.015]:
        bar((-2.175,y,.658),(2.175,y,.658),.031,ink,n=6)
        for s in [-1,1]:bar((s*2.175,y,.658),(s*2.175,y,0),.031,ink,n=6)
    for j in range(25):
        x=-2.17+j*.181
        bar((x,.12,.651),(x+.07*(j%2)*i,.994,.651),.018,steel,n=5)
    for j in range(i+1):
        plant(-1.77+j*.546,.112,.376)
    save('balcony'+str(i))

def plant(x,y,z):
    loft([(y,.121,.121,z,x),(y+.293,.185,.185,z,x),(y+.32,.194,.194,z,x)],'9c4825',n=8)
    for k in range(12):
        a=k*2.39
        bar((x,y+.23,z),(x+.292*sin(a),y+rng.uniform(.5,.923),z+.271*cos(a)),.067,rng.choice(['586c2a','334829','73883a']),0,.009,4)

def tree():
    start()
    node('RainTree')
    bar((0,0,0),(.094,2.45,0),.176,'574236',0,.094)
    for j in range(12):
        a=j*2.399
        v=V([cos(a),0,sin(a)])
        fork=V([.06,1.88+j*.077,0])
        tip=fork+v*rng.uniform(.6,1.39)+[0,rng.uniform(.84,1.96),0]
        bar(fork,tip,.079,'49382d',0,.023,6)
        for k in range(4):
            side=tip+V([rng.uniform(-.58,.58),rng.uniform(-.13,.66),rng.uniform(-.58,.58)])
            bar(tip,side,.023,'554332',0,.007,4)
            for l in range(4):
                x,y,z=side+V([rng.uniform(-.32,.32),rng.uniform(-.25,.24),rng.uniform(-.32,.32)])
                w=rng.uniform(.154,.354)
                loft([(y-.13,w*.33,w*.23,z,x),(y,w,w*.83,z,x),(y+.187,w*.23,w*.16,z+.05,x+.07)],rng.choice(['445e29','627825','254126','355b29','748337']),n=5)
    save('tree')

def wire():
    start()
    node('Line')
    for k in range(4):
        def point(j):
            return (j/12-.5,.104*k-(.26+k*.048)*sin(pi*j/12),k*.009)
        for j in range(12):bar(point(j),point(j+1),.009 if k else .017,ink,n=5)
    save('wire')

if __name__=='__main__':
    for i in range(1,10):shop(i)
    for i in range(3):balcony(i)
    tree()
    wire()
