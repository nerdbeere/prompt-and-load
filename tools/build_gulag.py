#!/usr/bin/env python3
"""Builds scenes/game/gulag.tscn, the arena of 1v1 Tournament and 1v1 Duel.

Run it from the project root: python3 tools/build_gulag.py
Do not edit the scene by hand, change this file: all decoration sits in three MultiMeshes.
half() describes one half of the hall. It is built twice, turned by 180 degrees, so that both
sides are exactly the same. Metres, the floor of the pit is at 0, west is -x.
"""
import math
import random
rnd=random.Random(7)
def hexc(h): h=h.lstrip("#"); return tuple(int(h[i:i+2],16)/255 for i in (0,2,4))
def vary(c,a): k=1+rnd.uniform(-a,a); return tuple(min(1,max(0,v*k)) for v in c)
def mul(A,B): return [[sum(A[i][k]*B[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def rx(a): c,s=math.cos(a),math.sin(a); return [[1,0,0],[0,c,-s],[0,s,c]]
def ry(a): c,s=math.cos(a),math.sin(a); return [[c,0,s],[0,1,0],[-s,0,c]]
def rz(a): c,s=math.cos(a),math.sin(a); return [[c,-s,0],[s,c,0],[0,0,1]]
def app(A,v): return [sum(A[i][k]*v[k] for k in range(3)) for i in range(3)]
class Map:
    def __init__(s): s.inst={"box":[],"cyl":[],"glow":[]}; s.sub=[]; s.keys=set(); s.solid=[]; s.nodes=[]; s.base=0; s.n=0; s.ext=[]
    def tf(s,p,yaw=0,pitch=0,roll=0):
        b=mul(ry(yaw+s.base),mul(rx(pitch),rz(roll))); return b,app(ry(s.base),p)
    def add(s,kind,p,size,col,yaw=0,pitch=0,roll=0,var=.0):
        b,o=s.tf(p,yaw,pitch,roll); c=vary(hexc(col),var) if var else hexc(col)
        r=[]
        for i in range(3): r+= [b[i][0]*size[0],b[i][1]*size[1],b[i][2]*size[2],o[i]]
        s.inst[kind].append(r+list(c)+[1.0])
    def box(s,p,size,col,solid=False,vis=True,**k):
        if vis: s.add("box",p,size,col,**k)
        if solid:
            k.pop("var",None); s.shape(p,size,**k)
    def cyl(s,p,r,h,col,axis="y",**k):
        e={"y":{},"x":dict(roll=math.pi/2),"z":dict(pitch=math.pi/2)}[axis]; s.add("cyl",p,(2*r,h,2*r),col,**e,**k)
    def glow(s,p,size,col,**k): s.add("glow",p,size,col,**k)
    def res(s,typ,size):
        i=("m_" if typ=="BoxMesh" else "s_")+"_".join(f"{v:.3f}" for v in size).replace(".","p")
        if i not in s.keys: s.keys.add(i); s.sub.append(f'[sub_resource type="{typ}" id="{i}"]\nsize = Vector3({size[0]:.4g}, {size[1]:.4g}, {size[2]:.4g})\n\n')
        return i
    def t3(s,b,o): return "Transform3D("+", ".join(f"{(0 if abs(v)<1e-9 else v):.5g}" for v in [*b[0],*b[1],*b[2],*o])+")"
    def shape(s,p,size,**k):
        b,o=s.tf(p,**k); s.n+=1
        s.solid.append(f'[node name="Shape{s.n}" type="CollisionShape3D" parent="Solid"]\ntransform = {s.t3(b,o)}\nshape = SubResource("{s.res("BoxShape3D",size)}")\n\n')
    def breakable(s,name,p,size,mat,yaw=0,cap=None):
        """a wall Destruction can split; material name -> colour. Always runs along its own x."""
        if size[2]>size[0]: size=(size[2],size[1],size[0]); yaw+=math.pi/2
        b,o=s.tf(p,yaw); s.n+=1; nm=f"{name}{s.n}"; kind,colr=mat
        i="mat_"+colr
        if i not in s.keys:
            s.keys.add(i); c=hexc(colr); s.sub.append(f'[sub_resource type="StandardMaterial3D" id="{i}"]\nalbedo_color = Color({c[0]:.4g}, {c[1]:.4g}, {c[2]:.4g}, 1)\nroughness = 1.0\nmetallic_specular = 0.2\n\n')
        capn=""
        if cap:
            j="mat_"+cap
            if j not in s.keys:
                s.keys.add(j); c=hexc(cap); s.sub.append(f'[sub_resource type="StandardMaterial3D" id="{j}"]\nalbedo_color = Color({c[0]:.4g}, {c[1]:.4g}, {c[2]:.4g}, 1)\nroughness = 1.0\nmetallic_specular = 0.2\n\n')
            capn=f'[node name="Cap" type="MeshInstance3D" parent="Cover/{nm}"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {size[1]/2+.045:.5g}, 0)\nmesh = SubResource("{s.res("BoxMesh",(size[0],.09,size[2]+.1))}")\nsurface_material_override/0 = SubResource("{j}")\n\n'
        s.nodes.append(f'[node name="{nm}" type="StaticBody3D" parent="Cover" groups=["breakable"]]\ntransform = {s.t3(b,o)}\ncollision_mask = 0\nmetadata/material = "{kind}"\n'+('metadata/cap = NodePath("Cap")\n' if cap else '')+f'\n[node name="Mesh" type="MeshInstance3D" parent="Cover/{nm}"]\nmesh = SubResource("{s.res("BoxMesh",size)}")\nsurface_material_override/0 = SubResource("{i}")\n\n[node name="Shape" type="CollisionShape3D" parent="Cover/{nm}"]\nshape = SubResource("{s.res("BoxShape3D",size)}")\n\n'+capn)
    def prop(s,file,p,yaw=0,meta=None,parent="Cover"):
        b,o=s.tf(p,yaw); s.n+=1
        if file not in s.ext: s.ext.append(file)
        g=' groups=["breakable"]' if meta else ''
        s.nodes.append(f'[node name="{file.title().replace("_","")}{s.n}" parent="{parent}"{g} instance=ExtResource("p_{file}")]\ntransform = {s.t3(b,o)}\n'+(meta or "")+"\n")
    def label(s,text,p,size,col,yaw=0,px=.01):
        b,o=s.tf(p,yaw); s.n+=1; c=hexc(col)
        s.nodes.append(f'[node name="Sign{s.n}" type="Label3D" parent="Decor"]\ntransform = {s.t3(b,o)}\npixel_size = {px}\nshaded = true\ndouble_sided = false\nmodulate = Color({c[0]:.4g}, {c[1]:.4g}, {c[2]:.4g}, 1)\noutline_size = 0\nfont_size = {size}\ntext = "{text}"\n\n')
    def light(s,p,col,e,rng_,typ="OmniLight3D",extra=""):
        b,o=s.tf(p); s.n+=1; c=hexc(col)
        s.nodes.append(f'[node name="Light{s.n}" type="{typ}" parent="Lights"]\ntransform = {s.t3(b,o)}\nlight_color = Color({c[0]:.4g}, {c[1]:.4g}, {c[2]:.4g}, 1)\nlight_energy = {e}\nlight_specular = 0.0\nomni_range = {rng_}\n{extra}\n')
    def marker(s,parent,name,p,yaw):
        b,o=s.tf(p,yaw); s.nodes.append(f'[node name="{name}" type="Marker3D" parent="{parent}"]\ntransform = {s.t3(b,o)}\n\n')
CON="807d76"; CON_D="6f6e6a"; CON_L="979388"; TEAL="4d6f6c"; TEAL_D="3a5553"; STEEL="4a4e52"; STEEL_D="33363a"; DARK="17181b"; TILE="a9b3ad"; TILE_T="5f8580"; ORANGE="b8582f"; BLUE="3c668f"; YEL="b98f33"; WARM="ffd9a0"; SKY="cfe3ee"; WOOD="80593a"; RUST="7d4f38"
m=Map(); PI=math.pi
PX,PZ=15.0,9.5   # pit, half
GX,GZ=20.5,15.0  # hall, half
GY=4.2; TOP=10.2
def twice(f):
    for a in (0,PI): m.base=a; f(ORANGE if a==0 else BLUE,a!=0)
    m.base=0
# --- ground: worn slabs
m.box((0,-.3,0),(2*PX+1.2,.5,2*PZ+1.2),CON_D); m.shape((0,-.25,0),(2*PX+1.2,.5,2*PZ+1.2))
nx,nz=15,10; sx,sz=2*PX/nx,2*PZ/nz
for i in range(nx):
    for j in range(nz):
        x=-PX+(i+.5)*sx; z=-PZ+(j+.5)*sz
        if abs(x)<4 and abs(z)<3 : continue
        m.box((x,-.05,z),(sx-.035,.1+rnd.uniform(0,.006),sz-.035),CON,var=.075)
# tiled shower floor
for i in range(16):
    for j in range(12):
        x=-4+(i+.5)*.5; z=-3+(j+.5)*.5
        m.box((x,-.045,z),(.48,.1,.48),TILE_T if (i+j)%7==0 else TILE,var=.06)
def half(col,mirrored):
    # ---- pit walls (each half makes one long and one short one)
    m.shape((0,GY/2,-PZ-.3),(2*PX+1.2,GY,.6)); m.shape((-PX-.3,GY/2,0),(.6,GY,2*PZ+1.2))
    n=12
    for i in range(n):
        x=-PX+(i+.5)*2*PX/n; w=2*PX/n
        m.box((x,2.95,-PZ-.3),(w-.03,2.5,.6),CON,var=.05); m.box((x,.85,-PZ-.29),(w-.03,1.7,.6),TEAL,var=.05)
    n=8
    for i in range(n):
        z=-PZ+(i+.5)*2*PZ/n; w=2*PZ/n
        m.box((-PX-.3,2.95,z),(.6,2.5,w-.03),CON,var=.05); m.box((-PX-.29,.85,z),(.6,1.7,w-.03),TEAL,var=.05)
    m.box((0,1.74,-PZ+.02),(2*PX,.07,.05),CON_L); m.box((-PX+.02,1.74,0),(.05,.07,2*PZ),CON_L)
    m.box((0,.09,-PZ+.03),(2*PX,.18,.06),TEAL_D); m.box((-PX+.03,.09,0),(.06,.18,2*PZ),TEAL_D)
    # pilasters
    for x in (-10,-5,5,10): m.box((x,2.1,-PZ+.06),(.55,GY,.14),CON_L,var=.03)
    for z in (-6.3,6.3): m.box((-PX+.06,2.1,z),(.14,GY,.55),CON_L,var=.03)
    # pipes along the walls
    m.cyl((0,3.62,-PZ+.17),.07,2*PX-.2,RUST,"x"); m.cyl((0,3.38,-PZ+.13),.045,2*PX-.2,STEEL,"x")
    for x in range(-14,15,4): m.box((x,3.55,-PZ+.12),(.08,.4,.24),STEEL_D)
    m.cyl((-7.6,1.8,-PZ+.17),.07,3.6,RUST); m.cyl((-7.6,1.2,-PZ+.26),.17,.05,ORANGE,"z")
    # barred windows into the cells behind the walkway
    for x in (-2.5,2.5): cellfront(x,2.55,-PZ+.03,1.9,1.3,8)
    cellfront(-12.5,1.15,-PZ+.03,1.6,2.3,7,True); cellfront(12.5,1.15,-PZ+.03,1.6,2.3,7,True)
    # ---- walkway: stairs in the west, a step in the east
    m.shape((0,.65,-8.3),(10,1.3,2.4)); m.box((0,.6,-8.3),(10,1.2,2.38),CON_D)
    for i in range(10): m.box((-4.5+i,1.25,-8.3),(.97,.11,2.44),STEEL,var=.07)
    for i in range(20): m.box((-4.75+i*.5,1.255,-7.075),(.5,.12,.03),YEL if i%2 else STEEL_D)
    for i in range(5): m.box((-4+i*2,.6,-7.09),(.16,1.2,.06),STEEL_D)
    ln=math.hypot(4,1.3); an=math.atan2(1.3,4)
    m.shape((-7+math.sin(an)*.1,.65-math.cos(an)*.1,-8.3),(ln,.2,2.4),roll=an)
    for i in range(8):
        h=1.3*(i+1)/8; m.box((-8.75+i*.5,h/2-.04,-8.3),(.49,h-.02,2.38),CON,var=.06); m.box((-8.98+i*.5,h-.065,-8.3),(.05,.05,2.4),YEL)
    m.box((5.6,.325,-8.3),(1.2,.65,1.9),CON_L,solid=True); m.box((5.6,.655,-8.3),(1.1,.02,1.8),STEEL)
    m.box((0,2.6,-9.0),(.9,2.6,1.0),CON_L,solid=True); m.box((0,1.42,-9.0),(.96,.24,1.06),YEL); m.box((0,3.85,-9.0),(1.0,.1,1.1),CON_D)
    for x in (-3.0,3.0): m.breakable("Barricade",(x,1.3+.45,-7.25),(1.9,.9,.2),("wood",WOOD))
    # ---- holding cell
    for z in (-2.35,2.35):
        m.box((-11,1.5,z),(.4,3.0,2.3),CON_L,solid=True); m.box((-10.79,.6,z),(.03,1.2,2.3),col); m.box((-10.785,1.22,z),(.03,.05,2.3),CON_L)
    for z in (-2.35,2.35):   # the inside of the cell
        for i in range(3): m.box((-11.21,2.12,z-.77+i*.77),(.03,1.72,.74),CON,var=.05); m.box((-11.215,.62,z-.77+i*.77),(.04,1.24,.74),TEAL,var=.05)
        m.box((-11.225,1.26,z),(.05,.06,2.3),CON_L)
    m.label("<  DOOR",(-11.23,2.0,-2.0),34,"d8d2c4",-PI/2,.005)
    m.label("DOOR  >",(-11.23,2.0,2.0),34,"d8d2c4",-PI/2,.005)
    m.box((-11.215,2.75,0),(.03,.34,2.3),STEEL_D)
    for z in (-3.28,3.28):
        m.box((-14.2,.62,z),(1.56,1.24,.04),TEAL,var=.05); m.box((-14.2,1.26,z),(1.56,.06,.05),CON_L)
    m.box((-11,2.75,0),(.4,.5,2.42),CON_L,solid=True); m.box((-10.785,2.75,0),(.03,.34,2.2),col)
    for z in (-3.5,3.5):
        m.box((-14.2,1.5,z),(1.6,3.0,.4),CON_L,solid=True); m.box((-11.1,1.5,z),(.6,3.0,.4),CON_L,solid=True)
        m.box((-12.4,2.75,z),(2.0,.5,.4),CON_L,solid=True); m.box((-12.4,.012,z),(1.9,.02,.4),col)
    for i in range(9): m.cyl((-13,3.02,-3.2+i*.8),.035,4.0,STEEL_D,"x")
    m.box((-11,3.03,0),(.5,.07,7.4),STEEL_D)
    for z in (-3.5,3.5): m.box((-13,3.03,z),(4.0,.07,.5),STEEL_D)
    m.box((-14.65,.45,-2.3),(.6,.08,1.7),STEEL_D); m.box((-14.65,.53,-2.3),(.56,.1,1.6),"8c8a78")  # bunk
    m.box((-14.65,1.55,-2.3),(.6,.08,1.7),STEEL_D); m.box((-14.65,1.63,-2.3),(.56,.1,1.6),"8c8a78")
    for z in (-3.1,-1.5): m.cyl((-14.4,.85,z),.03,1.7,STEEL_D)
    for i in range(5): # tally marks
        for k in range(4): m.box((-14.975,2.25-(i%2)*.4,1.0+(i//2)*.75+k*.11),(.02,.26,.025),CON_L)
        m.box((-14.973,2.25-(i%2)*.4,1.165+(i//2)*.75),(.02,.025,.46),CON_L,pitch=.45)
    m.box((-11,.012,0),(.5,.02,2.3),col)
    m.glow((-13,2.93,0),(.9,.06,.14),WARM); m.light((-13,2.6,0),"ffc98a",1.1,5.5)
    # ---- shower room
    P=("concrete",TILE.lower()); T=("concrete","6d918b")
    m.breakable("Room",(-4,1.5,-1.35),(.4,3.0,3.7),P,cap="5f8580"); m.breakable("Room",(-4,1.5,2.85),(.4,3.0,.7),P,cap="5f8580")
    m.breakable("Room",(-2.7,1.5,-3),(2.2,3.0,.4),P,cap="5f8580"); m.breakable("Sill",(-.4,.525,-3),(2.4,1.05,.4),T,cap="979388"); m.breakable("Room",(1.2,1.5,-3),(.8,3.0,.4),P,cap="5f8580")
    # ---- the lanes
    B=("brick","8a5647"); C=("concrete","8f8b81"); L=("concrete","7d878b")
    m.breakable("Wall",(-7.4,1.3,-5.1),(.4,2.6,2.6),B,cap="979388")
    m.breakable("Wall",(2.4,1.3,-5.95),(.4,2.6,2.1),L,cap="4a4e52")
    m.breakable("Block",(-7.5,.55,1.5),(.55,1.1,2.4),C)
    m.breakable("Wall",(-9.4,1.3,5.6),(2.6,2.6,.4),B,cap="979388"); m.breakable("Wall",(-10.5,1.3,6.6),(.4,2.6,1.6),B,cap="979388")
    m.breakable("Crate",(-13.9,.6,8.4),(1.2,1.2,1.2),("wood",WOOD),); m.breakable("Crate",(-12.7,.45,8.75),(.9,.9,.9),("wood","8f6a47"))
    m.breakable("Block",(-1.9,.55,5.2),(2.2,1.1,.5),C)
    met='metadata/material = "barrel"\nmetadata/debris = Color(0.2, 0.35, 0.5, 1)\n'
    red='metadata/material = "barrel"\nmetadata/debris = Color(0.75, 0.2, 0.15, 1)\nmetadata/explosive = true\n'
    m.prop("barrel",(-5.0,0,3.7),.4,met); m.prop("barrel",(-5.15,0,4.5),1.3,met); m.prop("red_barrel",(-7.2,0,-3.2),0,red)
    m.prop("sandbags",(-11.9,0,-6.6),0)
    # ---- markings
    m.box((-10.35,.004,0),(.14,.02,2*PZ-.4),col); 
    for x in (-9.6,): 
        for z in (-3.3,3.3): m.box((x,.006,z),(1.4,.02,.1),CON_L)
    for (x,z) in ((-6.0,-1.2),(-12.5,5.2),(6.3,-5.6)):
        m.box((x,.004,z),(.9,.02,.9),STEEL_D)
        for i in range(5): m.box((x-.32+i*.16,.012,z),(.05,.02,.78),STEEL)
    # ---- gallery floor and edge
    m.shape((0,GY-.2,-(PZ+GZ)/2-.3),(2*GX+1,.4,GZ-PZ+.4)); m.shape((-(PX+GX)/2-.3,GY-.2,0),(GX-PX+.4,.4,2*PZ+1))
    for i in range(16):
        x=-GX+(i+.5)*2*GX/16
        for j in range(2): m.box((x,GY-.2,-PZ-.4-1.4-j*2.75+.05),(2*GX/16-.03,.4,2.72),CON_D,var=.06)
    for i in range(7):
        z=-PZ+(i+.5)*2*PZ/7
        for j in range(2): m.box((-PX-.4-1.4-j*2.75+.05,GY-.2,z),(2.72,.4,2*PZ/7-.03),CON_D,var=.06)
    m.box((0,GY+.25,-PZ-.15),(2*PX+.6,.5,.3),CON_L,solid=True); m.box((-PX-.15,GY+.25,0),(.3,.5,2*PZ),CON_L,solid=True)
    m.box((0,GY+.05,-PZ+.012),(2*PX+.0,.34,.03),col); m.box((-PX+.012,GY+.05,0),(.03,.34,2*PZ),col)
    for i in range(16): m.cyl((-PX+i*2.0,GY+.72,-PZ-.15),.025,.5,STEEL_D)
    for i in range(10): m.cyl((-PX-.15,GY+.72,-9+i*2.0),.025,.5,STEEL_D)
    m.cyl((0,GY+.96,-PZ-.15),.04,2*PX+.3,STEEL_D,"x"); m.cyl((-PX-.15,GY+.96,0),.04,2*PZ+.3,STEEL_D,"z")
    # ---- hall walls
    m.shape((0,(GY+TOP)/2,-GZ-.3),(2*GX+1.2,TOP-GY+1,.6)); m.shape((-GX-.3,(GY+TOP)/2,0),(.6,TOP-GY+1,2*GZ+1.2))
    for i in range(16):
        x=-GX+(i+.5)*2*GX/16; w=2*GX/16-.03
        m.box((x,GY+.8,-GZ-.29),(w,1.6,.6),TEAL,var=.05); m.box((x,GY+3.85,-GZ-.3),(w,4.5,.6),CON,var=.05)
    for i in range(12):
        z=-GZ+(i+.5)*2*GZ/12; w=2*GZ/12-.03
        m.box((-GX-.29,GY+.8,z),(.6,1.6,w),TEAL,var=.05); m.box((-GX-.3,GY+3.85,z),(.6,4.5,w),CON,var=.05)
    m.box((0,GY+1.64,-GZ+.02),(2*GX,.07,.05),CON_L); m.box((-GX+.02,GY+1.64,0),(.05,.07,2*GZ),CON_L)
    bay=2*GX/8
    for i in (0,1,2,3,5,6,7,8): m.box((-GX+i*bay,(GY+TOP)/2,-GZ+.12),(.6,TOP-GY,.3),CON_L,var=.03)
    for i in (0,1,2,4,5,6): m.box((-GX+.12,(GY+TOP)/2,-GZ+i*5.0),(.3,TOP-GY,.6),CON_L,var=.03)
    num=0
    for i in range(8):
        x=-GX+(i+.5)*bay
        if i in (3,4): continue
        num+=1; cellfront(x,GY+1.3,-GZ+.03,2.5,2.5,10,True)
        m.label(f"{num+(6 if mirrored else 0):02d}",(x-1.75,GY+2.2,-GZ+.05),64,"d8d2c4",0,.006)
        m.glow((x,GY+2.95,-GZ+.16),(.5,.1,.16),WARM); m.box((x,GY+3.05,-GZ+.17),(.62,.08,.26),STEEL_D)
        window(x,GY+4.55,2.8,1.1)
    # logo wall
    m.box((0,GY+2.6,-GZ+.06),(9.6,2.6,.08),STEEL_D); m.box((0,GY+3.95,-GZ+.08),(9.7,.1,.12),col); m.box((0,GY+1.25,-GZ+.08),(9.7,.1,.12),col)
    b,o=m.tf((0,GY+2.6,-GZ+.13)); m.nodes.append(f'[node name="Logo{int(mirrored)+1}" type="MeshInstance3D" parent="Decor"]\ntransform = {m.t3(b,o)}\ncast_shadow = 0\nmesh = SubResource("logo_quad")\nsurface_material_override/0 = SubResource("logo_material")\n\n')
    # short side: banner between two cells
    for z in (-7.5,7.5):
        m.base+=PI/2; cellfront(-z,GY+1.3,-GX+.03,2.5,2.5,10,True); m.glow((-z,GY+2.95,-GX+.16),(.5,.1,.16),WARM); window(-z,GY+4.55,2.8,1.1,-GX); m.base-=PI/2
    m.box((-GX+.1,GY+3.4,0),(.06,4.6,3.2),col); m.box((-GX+.14,GY+3.4,-1.35),(.03,4.6,.12),CON_L); m.box((-GX+.14,GY+3.4,1.35),(.03,4.6,.12),CON_L)
    m.cyl((-GX+.14,GY+5.72,0),.05,3.6,STEEL_D,"z")
    m.label("EAST" if mirrored else "WEST",(-GX+.17,GY+3.5,0),150,"f4ead5",PI/2,.008)
    # benches
    for x in (-15.4,-10.2,10.2,15.4): 
        m.box((x,GY+.42,-GZ+1.1),(2.6,.09,.5),WOOD,solid=True,var=.05)
        for d in (-1.05,1.05): m.box((x+d,GY+.2,-GZ+1.1),(.1,.4,.42),STEEL_D)
    # ---- roof
    m.box((0,TOP+.25,-(8.8+GZ)/2-.3),(2*GX+1.2,.5,GZ-8.8+.6),CON_D,solid=True); m.box((-(13.8+GX)/2-.3,TOP+.25,0),(GX-13.8+.6,.5,17.6),CON_D,solid=True)
    m.box((0,TOP-.1,-8.8),(27.8,.7,.25),STEEL_D); m.box((-13.8,TOP-.1,0),(.25,.7,17.6),STEEL_D)
    for x in (-9.2,-3.1):
        m.box((x,TOP+.1,0),(.22,.16,17.6),STEEL_D); m.box((x,TOP-.75,0),(.18,.14,17.6),STEEL_D)
        for i in range(12): m.box((x,TOP-.32,-8.07+i*1.467),(.09,1.05,.09),STEEL_D,pitch=.62*(1 if i%2 else -1))
    for z in (-5.9,-2.95): m.box((0,TOP+.16,z),(27.6,.09,.09),STEEL_D)
    for x in (-9.2,-3.1):
        z=-2.6 if x<-5 else 2.6
        m.cyl((x,TOP-1.55,z),.02,1.6,STEEL_D); m.box((x,TOP-2.35,z),(1.5,.14,.42),STEEL_D); m.glow((x,TOP-2.44,z),(1.36,.05,.3),"fff0d2"); m.light((x,TOP-2.9,z),"ffe6c0",1.5,10.5)
    m.light((-11.5,GY+3.2,-12.6),"ffc98a",1.1,9); m.light((0,GY+3.4,-12.4),"ffd9a8",1.0,9); m.light((11.5,GY+3.2,-12.6),"ffc98a",1.1,9)
    m.light((-17.8,GY+3.2,0),"ffc98a",1.0,8)
    # searchlight on the rail
    m.cyl((-13.4,GY+1.0,-PZ-.9),.05,2.0,STEEL_D); m.box((-13.4,GY+2.05,-PZ-.85),(.6,.5,.5),STEEL,yaw=-.6,pitch=.35); m.glow((-13.25,GY+1.96,-PZ-.63),(.46,.36,.04),"fff4dc",yaw=-.6,pitch=.35)
    # spectators and fighters cannot cross the rail; food can
    m.solidb.append(((0,9.2,-PZ-.2),(2*PX+.7,10,.3))); 
def cellfront(x,y,z,w,h,bars,door=False):
    m.box((x,y,z-.02),(w,h,.05),DARK)
    f=.1
    for sx in (-1,1): m.box((x+sx*(w/2),y,z+.05),(f,h+f,.18),STEEL_D)
    for sy in (-1,1): m.box((x,y+sy*(h/2),z+.05),(w+f,f,.18),STEEL_D)
    for i in range(1,bars): m.cyl((x-w/2+i*w/bars,y,z+.07),.025,h,STEEL)
    m.box((x,y-.05,z+.07),(w,.06,.05),STEEL)
    if door: m.box((x+w*.16,y-.1,z+.12),(.16,.26,.08),YEL)
def window(x,y,w,h,z=None):
    z=-GZ if z is None else z
    m.glow((x,y,z+.02),(w,h,.04),SKY)
    for sx in (-1,1): m.box((x+sx*w/2,y,z+.06),(.1,h+.1,.14),CON_L)
    for sy in (-1,1): m.box((x,y+sy*h/2,z+.06),(w+.1,.1,.16),CON_L)
    for i in range(1,7): m.cyl((x-w/2+i*w/7,y,z+.08),.03,h,STEEL_D)
m.solidb=[]
twice(half)
# --- shower column
m.box((0,1.5,0),(1.1,3.0,1.1),CON_L,solid=True)
for k in range(4):
    m.base=k*PI/2
    for i in range(4):
        for j in range(11): m.box((-.4125+i*.275,.14+j*.27,.555),(.262,.257,.03),TILE_T if j in(4,5) else TILE,var=.05)
    m.cyl((0,1.75,.63),.03,2.2,STEEL); m.cyl((0,2.85,.83),.03,.42,STEEL,"z"); m.cyl((0,2.78,1.03),.12,.07,STEEL_D); m.box((0,1.15,.64),(.2,.08,.08),STEEL_D)
m.base=0; m.box((0,3.04,0),(1.25,.1,1.25),STEEL_D)
m.cyl((0,5.2,0),.09,4.3,RUST)
for (x,z) in ((-2.2,1.6),(2.2,-1.6)):
    m.box((x,.012,z),(.6,.02,.6),STEEL_D)
    for i in range(4): m.box((x-.2+i*.13,.02,z),(.04,.02,.5),STEEL)
for a in (0,PI):
    m.base=a; m.marker("Pit","East" if a else "West",(-13.0,.05,0),-PI/2)
m.base=0; k=0
for a in (0,PI):
    m.base=a
    for x in (-11,-5.5,0,5.5,11): k+=1; m.marker("Stands",f"Seat{k}",(x,GY+.05,-11.3),PI)
for a in (0,PI):
    m.base=a
    for z in (-4,4): k+=1; m.marker("Stands",f"Seat{k}",(-17.0,GY+.05,z),-PI/2)
m.base=0
def build():
    out=['[gd_scene format=3]\n\n','[ext_resource type="Texture2D" path="res://assets/brand/logo_wordmark.svg" id="logo"]\n','[ext_resource type="Script" path="res://scripts/gamemode/arena_gate.gd" id="gate"]\n']
    out+=[f'[ext_resource type="PackedScene" path="res://assets/models/town/{e}.scn" id="p_{e}"]\n' for e in m.ext]+["\n"]
    out.append("""[sub_resource type="StandardMaterial3D" id="painted"]
vertex_color_use_as_albedo = true
vertex_color_is_srgb = true
roughness = 1.0
metallic_specular = 0.2

[sub_resource type="StandardMaterial3D" id="glowing"]
shading_mode = 0
vertex_color_use_as_albedo = true
vertex_color_is_srgb = true
albedo_color = Color(1.7, 1.7, 1.7, 1)

[sub_resource type="StandardMaterial3D" id="logo_material"]
transparency = 1
albedo_texture = ExtResource("logo")
texture_filter = 5
roughness = 1.0

[sub_resource type="QuadMesh" id="logo_quad"]
size = Vector2(8.4, 1.225)

[sub_resource type="BoxMesh" id="unit_box"]
material = SubResource("painted")

[sub_resource type="CylinderMesh" id="unit_cylinder"]
material = SubResource("painted")
top_radius = 0.5
bottom_radius = 0.5
height = 1.0
radial_segments = 8
rings = 1

[sub_resource type="BoxMesh" id="unit_glow"]
material = SubResource("glowing")

[sub_resource type="ProceduralSkyMaterial" id="sky_material"]
sky_top_color = Color(0.42, 0.56, 0.65, 1)
sky_horizon_color = Color(0.86, 0.84, 0.78, 1)
ground_bottom_color = Color(0.3, 0.3, 0.3, 1)
ground_horizon_color = Color(0.86, 0.84, 0.78, 1)

[sub_resource type="Sky" id="sky"]
sky_material = SubResource("sky_material")

[sub_resource type="Environment" id="environment"]
background_mode = 2
sky = SubResource("sky")
ambient_light_source = 2
ambient_light_color = Color(0.66, 0.7, 0.74, 1)
ambient_light_energy = 0.62
tonemap_mode = 2
ssao_enabled = true
ssao_radius = 1.2
ssao_intensity = 2.4
glow_enabled = true
glow_intensity = 0.5
glow_bloom = 0.03
glow_hdr_threshold = 1.1
fog_enabled = true
fog_light_color = Color(0.72, 0.7, 0.64, 1)
fog_density = 0.0045
fog_sky_affect = 0.0
adjustment_enabled = true
adjustment_saturation = 0.94
adjustment_contrast = 1.05

""")
    mm=[]
    for kind,mesh in (("box","unit_box"),("cyl","unit_cylinder"),("glow","unit_glow")):
        buf=", ".join(f"{(0 if abs(v)<1e-6 else v):.5g}" for i in m.inst[kind] for v in i)
        mm.append(f'[sub_resource type="MultiMesh" id="many_{kind}"]\ntransform_format = 1\nuse_colors = true\ninstance_count = {len(m.inst[kind])}\nmesh = SubResource("{mesh}")\nbuffer = PackedFloat32Array({buf})\n\n')
    barrier=[]
    m.sub.append('[sub_resource type="BoxShape3D" id="rail_long"]\nsize = Vector3(30.7, 10, 0.3)\n\n[sub_resource type="BoxShape3D" id="rail_short"]\nsize = Vector3(0.3, 10, 19.1)\n\n[sub_resource type="BoxMesh" id="gate_bar"]\nmaterial = SubResource("gate_material")\nsize = Vector3(0.06, 2.5, 0.06)\n\n[sub_resource type="BoxMesh" id="gate_rung"]\nmaterial = SubResource("gate_material")\nsize = Vector3(0.09, 0.1, 2.4)\n\n')
    out.append('[sub_resource type="StandardMaterial3D" id="gate_material"]\nalbedo_color = Color(0.2, 0.21, 0.225, 1)\nroughness = 1.0\nmetallic_specular = 0.2\n\n')
    out+=m.sub+mm
    out.append('[node name="Gulag" type="Node3D"]\n\n[node name="WorldEnvironment" type="WorldEnvironment" parent="."]\nenvironment = SubResource("environment")\n\n')
    # steep, a little from the side: bars of light on the floor
    pitch,yaw=math.radians(-63),math.radians(28); b=mul(ry(yaw),rx(pitch))
    out.append(f'[node name="Sun" type="DirectionalLight3D" parent="."]\ntransform = {m.t3(b,[0,14,0])}\nlight_color = Color(1, 0.92, 0.78, 1)\nlight_energy = 1.2\nshadow_enabled = true\nshadow_blur = 0.6\ndirectional_shadow_max_distance = 60.0\n\n')
    out.append('[node name="Decor" type="Node3D" parent="."]\n\n')
    for kind,nm in (("box","Boxes"),("cyl","Pipes"),("glow","Glow")):
        out.append(f'[node name="{nm}" type="MultiMeshInstance3D" parent="Decor"]\n'+('cast_shadow = 0\n' if kind=="glow" else '')+f'multimesh = SubResource("many_{kind}")\n\n')
    out.append('[node name="Solid" type="StaticBody3D" parent="."]\ncollision_mask = 0\n\n'); out+=m.solid
    out.append('[node name="Rail" type="StaticBody3D" parent="."]\ncollision_layer = 4\ncollision_mask = 0\n\n')
    for i,(p,s) in enumerate((((0,9.2,-9.7),"long"),((0,9.2,9.7),"long"),((-15.2,9.2,0),"short"),((15.2,9.2,0),"short"))):
        out.append(f'[node name="Shape{i+1}" type="CollisionShape3D" parent="Rail"]\ntransform = {m.t3(ry(0),p)}\nshape = SubResource("rail_{s}")\n\n')
    out.append('[node name="Lights" type="Node3D" parent="."]\n\n[node name="Cover" type="Node3D" parent="."]\n\n[node name="Pit" type="Node3D" parent="."]\n\n[node name="Stands" type="Node3D" parent="."]\n\n')
    out+=m.nodes
    for nm,x in (("GateWest",-11),("GateEast",11)):
        out.append(f'[node name="{nm}" type="Node3D" parent="."]\ntransform = {m.t3(ry(0),(x,0,0))}\nscript = ExtResource("gate")\n\n')
        for i in range(9): out.append(f'[node name="Bar{i+1}" type="MeshInstance3D" parent="{nm}"]\ntransform = {m.t3(ry(0),(0,1.25,-1.12+i*.28))}\nmesh = SubResource("gate_bar")\n\n')
        for i,y in enumerate((.35,1.3,2.35)): out.append(f'[node name="Rung{i+1}" type="MeshInstance3D" parent="{nm}"]\ntransform = {m.t3(ry(0),(0,y,0))}\nmesh = SubResource("gate_rung")\n\n')
    return "".join(out)


if __name__ == "__main__":
    with open("scenes/game/gulag.tscn", "w") as file:
        file.write(build())
