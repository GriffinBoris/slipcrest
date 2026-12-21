"""Build Slipcrest's tube-frame rail, two-stroke quad and modular tire library.
Run with Blender --background --factory-startup -P tools/motorsport.py.
Coordinates match game metres (+X left, +Y up, +Z forward). Wheels are unit
radius and unit width so contact dimensions can come from the physics rig.
"""
from pathlib import Path
from math import sin, cos, tau, pi, copysign
import bpy
import bmesh
from mathutils import Vector as V, Matrix
from mathutils.bvhtree import BVHTree

bpy.ops.wm.read_factory_settings(use_empty=True)
materials = {}
for name, hexcode, metallic, roughness in [
    ('rib', '181b21', .13, .42), ('rubber', '302f2e', 0, .88),
    ('wire','414950', .72, .34), ('alloy','c0c6c7',.85,.29),
    ('amber','ffad09',.31,.26), ('cowl','fdf9ee',.16,.22),
    ('lagoon','008ea1',.26,.24), ('ink','162550',.35,.28),
    ('cherry','ed241c',.16,.24), ('copper','a9603a',.87,.28),
    ('gold','d39a3e',.79,.31), ('led','f9ffef',.14,.27),
    ('stop','fc1d09',.35,.24), ('woven','242325',0,.78)
]:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF').inputs
    base = tuple((int(hexcode[i:i+2],16)/255)**2.2 for i in (0,2,4))+(1,)
    bs['Base Color'].default_value = base
    bs['Metallic'].default_value = metallic
    bs['Roughness'].default_value = roughness
    if name in ('led','stop'):
        bs['Emission Color'].default_value = base
        bs['Emission Strength'].default_value = 1.3 if name == 'stop' else .8
    materials[name] = m

verts, faces, ids, smooth = [], [], [], []
X,Y,Z = V((1,0,0)),V((0,1,0)),V((0,0,1))
I = Matrix.Identity(3)
def rot(a,d='X'):
    return Matrix.Rotation(a,3,d)

def loop(pts):
    base = len(verts)
    verts.extend([(x,-z,y) for x,y,z in pts])
    return list(range(base,len(verts)))

def face(pts,mat,soft=False):
    faces.append(pts)
    ids.append(mat)
    smooth.append(soft)

def shell(rings,mat,soft=True,closed=False):
    first, prev = None, None
    for ring in rings:
        cur = loop(ring)
        if prev is not None:
            for k in range(len(cur)):
                face((prev[k-1],prev[k],cur[k],cur[k-1]),mat,soft)
        else: first=cur
        prev=cur
    if closed:
        for k in range(len(first)):
            face((prev[k-1],prev[k],first[k],first[k-1]),mat,soft)
    else:
        face(first[::-1],mat)
        face(prev,mat)

def solid(pts,extent,mat):
    shell([pts,[V(p)+V(extent) for p in pts]],mat,False)

def box(p,size,mat,m=I):
    x,y,z = V(size)*.5
    solid([V(p)+m@V((x*i,y*j,-z)) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],m@(2*z*Z),mat)

def pipe(pts,r,mat,n=12,soft=True):
    pts=list(map(V,pts))
    radii = r if isinstance(r,(tuple,list)) else [r]*len(pts)
    dirs = [(b-a).normalized() for a,b in zip(pts,pts[1:])]
    axis = dirs[0].orthogonal().normalized()
    rings=[]
    for k,p in enumerate(pts):
        t=(dirs[max(0,k-1)]+dirs[min(k,len(dirs)-1)]).normalized()
        axis=(axis-t*axis.dot(t)).normalized()
        u=t.cross(axis)
        rings.append([p+radii[k]*(axis*cos(i*tau/n)+u*sin(i*tau/n)) for i in range(n)])
    shell(rings,mat,soft)

def tube(a,b,r,mat,n=12):
    pipe([a,b],r,mat,n,n>7)

def ring_x(points,mat,n=56,soft=True):
    shell([[(x,r*cos(i*tau/n),r*sin(i*tau/n)) for i in range(n)]
           for x,r in points],mat,soft,True)

def ring_z(x,y,z,r,t,mat,n=40):
    shell([[(x+(r+t*cos(j*tau/8))*cos(i*tau/n),
             y+(r+t*cos(j*tau/8))*sin(i*tau/n), z+t*sin(j*tau/8))
           for i in range(n)] for j in range(8)],mat,True,True)

def section(profiles,mat,power=.52,n=20):
    def k(a):return copysign(abs(a)**power,a)
    shell([[(x+width*k(cos(i*tau/n)),y+h*k(sin(i*tau/n)),z)
           for i in range(n)] for z,y,width,h,x in profiles],mat)

def bake(mesh,reach):
    # Object-local ambient occlusion. Axles, bodywork and steering move independently.
    tree=BVHTree.FromPolygons([v.co for v in mesh.vertices],[f.vertices[:] for f in mesh.polygons])
    attr=mesh.color_attributes.new(name='Cavity',type='BYTE_COLOR',domain='POINT')
    rays=[]
    for i in range(10):
        z=(i+.5)/10
        r=(1.-z*z)**.5
        rays.append(V((r*cos(i*2.39996),r*sin(i*2.39996),z)))
    for v in mesh.vertices:
        q=Z.rotation_difference(v.normal)
        score=0.
        for d in rays:
            t=tree.ray_cast(v.co+v.normal*.001,q@d,reach)[3]
            if t is not None: score+=(1.-t/reach)*d.z
        shade=max(.19,1.-score/5.35)
        attr.data[v.index].color=(shade,shade,shade,1.)

def finish(name,bevel=0,origin=(0,0,0),ao=.185):
    x,y,z=origin
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata([(a-x,b+z,c-y) for a,b,c in verts],[],faces)
    slots=list(dict.fromkeys(ids))
    for key in slots:mesh.materials.append(materials[key])
    for p,key,soft in zip(mesh.polygons,ids,smooth):
        p.material_index=slots.index(key)
        p.use_smooth=soft
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    if bevel:
        edges=[e for e in bm.edges if e.is_manifold and e.calc_face_angle()>.85]
        bmesh.ops.bevel(bm,geom=edges,offset=bevel,segments=1,affect='EDGES',clamp_overlap=True)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    bake(mesh,ao)
    o=bpy.data.objects.new(name,mesh)
    o.location=(x,-z,y)
    bpy.context.collection.objects.link(o)
    print(name,len(mesh.vertices),len(mesh.polygons))
    verts.clear()
    faces.clear()
    ids.clear()
    smooth.clear()

# Semi-slick carcass with moulded shoulders, raised reinforcing rings and sidewall marks.
def carcass(bead,name):
    shape=[(0,.923),(.25,.914),(.36,.89),(.438,.832),(.482,.768),(.492,.699),
           (.475,.60),(.436,bead+.018),(.405,bead),(.37,bead-.022)]
    if bead>.55:
        shape=shape[:6]+[(.466,bead+.056),(.432,bead+.017),(.39,bead-.022)]
    ring_x(shape+[(-x,r) for x,r in reversed(shape[1:])],'rubber',64)
    for s in [-1,1]:
        for rr in (.716,.747):
            ring_x([(s*x,rr+t) for x,t in [(.485,-.009),(.495,-.003),(.495,.002),(.485,.008)]],'rib')
        for a in [tau*k/62 for k in range(62)]:
            m=rot(a)
            box(m@V((s*.481,.787,0)),(.014,.048,.012),'rib',m@rot(.32*s))
        # Molded block marks and two stencil motifs on the crown of the sidewall.
        for k in [-1,1]:
            for j in range(-4,5):
                m=rot(k*pi/2+j*.052)
                box(m@V((s*.491,.67,0)),(.008,.034,.022),'woven',m@rot(.25))
        for offset in (0.,pi):
            # SC, two small flags and a direction arrow, in relief on the rubber.
            for index,rows in enumerate([("111","100","111","001","111"),("111","100","100","100","111")]):
                for j,row in enumerate(rows):
                    for h,g in enumerate(row):
                        if g=="1":
                            m=rot(offset-s*((index*4+h)-3)*.026)
                            box(m@V((s*.492,.804-j*.021,0)),(.014,.021,.021),'cowl',m@rot(-s*.1,'Z'))
            for h in [-1,1]:
                for j in range(4):
                    m=rot(offset+h*(.132+.041*j))
                    box(m@V((s*.491,.76,0)),(.014,.066-.011*j,.019),'rubber',m@rot(.245*h))
    finish(name,ao=.4)

def rim(mx):
    r = .605 if mx else .433
    w = .374
    ring_x([(-w,r),(w,r),(w,r-.028),(-w,r-.028)],'wire')
    tube((-.34,0,0),(.34,0,0),.125 if mx else .164,'wire',24)
    for s in [-1,1]:
        ring_x([(x*s,r+dr) for x,dr in [(.36,.027),(.414,.023),(.416,-.011),(.361,-.023)]],'gold')
        tube((s*.339,0,0),(s*.424,0,0),.083 if mx else .096,'alloy',12)
        tube((s*.42,0,0),(s*.439,0,0),.055,'rib',8)
        if mx:
            for k in range(18):
                a=tau*k/18
                tube(rot(a)@V((.22*s,.107,0)),rot(a+.49*(-1)**k+.079*s)@V((.06*s,.597,0)),.008,'alloy',6)
        else:
            ring_x([(x*s,r+dr) for x,dr in [(.405,.063),(.428,.058),(.428,-.014),(.404,-.02)]],'gold')
            for k in range(8):
                a=tau*k/8
                for d in [-1,1]:
                    tube(rot(a)@V((s*.305,.128,.025*d)),
                         rot(a+.136*d)@V((s*.373,.417,.03*d)),(.046,.029),'wire',8)
                tube(rot(a)@V((s*.326,.123,0)),rot(a)@V((s*.364,.123,0)),.021,'alloy',6)
        for k in range(20):
            m=rot(tau*k/20)
            tube(m@V((s*.406,r+.014,0)),m@V((s*.445,r+.014,0)),.013,'alloy',6)
    # Brake rotor, clocked ventilation holes, fastener caps.
    ring_x([(-.22,.245),(-.185,.245),(-.185,.122),(-.22,.122)],'alloy',32)
    for k in range(19):
        m=rot(tau*k/19)
        tube(m@V((-.225,.213,0)),m@V((-.18,.213,0)),.014,'rib',6)
    finish('EnduroHub' if mx else 'BeadHub',ao=.32)

for mx in [True,False]:
    carcass(.605 if mx else .433,'Enduro' if mx else 'Balloon')
    rim(mx)

# Tread modules share the same pitch circle. No part extends beyond the solver's tire radius.
for t,n in [('Trail',27),('Hardpack',39)]:
    hard=t=='Hardpack'
    for i in range(n):
        for s in [-1,1]:
            m=rot(tau*(i+.21*s)/n)
            for j,(x,y) in enumerate([(.103,.943),(.277,.927),(.406,.865)]):
                if not hard and j==1 and i%2==0:continue
                axis=m@rot((-.19 if j==0 else .36)*s,'Y')@rot(-.55*s if j==2 else -.075*s,'Z')
                box(m@V((s*x,y,.034*j)),(.152 if hard else .163,.085 if hard else .102,.073 if hard else .098),'rubber',axis)
    finish(t,.009,ao=.22)
# Swept blades on driven tires. Steering ribs on front tires.
for i in range(13):
    m=rot(tau*i/13)
    rings=[]
    for x in [-.444,-.351,-.215,0,.215,.351,.444]:
        radius=.996-.091*(x/.444)**2
        curve=.116*(abs(x)/.444)**1.5
        rings.append([m@V((x,radius+y,z+curve)) for y,z in
                      [(-.135,-.044),(-.064,-.04),(0,-.025),(.001,.002),(-.078,.018),(-.134,.032)]])
    shell(rings,'rubber',False)
finish('Scoop',.007,ao=.4)
for x in [0,-.284,.284]:
    h=.995-.17*x*x
    ring_x([(x-.062,.87),(x-.028,h),(x+.028,h),(x+.061,.87)],'rubber',64)
finish('Ribbed',ao=.22)

# A common coilover. Local Y=0 is the chassis mount, Y=-1 the moving upright.
tube((0,-1.,0),(0,-.28,0),.016,'alloy')
tube((0,-.1,0),(0,-.63,0),.028,'gold',18)
for y in [-.145,-.79]:
    tube((0,y-.027,0),(0,y+.028,0),.053,'wire',18)
for y in [-.992,-.025]:
    tube((0,y,-.034),(0,y,.034),.026,'wire')
    tube((0,y,-.042),(0,y,.042),.016,'alloy',6)
pipe([(.046*cos(tau*i/12),-.156-i*.605/108,.046*sin(tau*i/12)) for i in range(109)],.0084,'cherry',7)
finish('Coil',ao=.14)
tube((0,0,0),(0,-1,0),.017,'wire',10)
for y in [-.035,-.93]:
    tube((0,y,0),(0,y-.035,0),.021,'alloy',10)
finish('Link',ao=.1)

# The welded long-travel rail is built around the hip point (0,.625,-.145).
# Its wishbones and shocks are attached to the actual moving wheel hubs by the rig.
sides=(-1,1)
def beam(x,y,z,r):
    tube((x,y,z),(x,y,z+.047),r,'wire',16)
    tube((x,y,z+.041),(x,y,z+.052),r*.93,'alloy',16)
    tube((x,y,z+.05),(x,y,z+.07),r*.72,'led',12)
    tube((x,y,z+.069),(x,y,z+.073),r*.47,'led',12)

def muffler(a,b,r):
    a,b=V(a),V(b)
    def p(t):return a.lerp(b,t)
    tube(a,p(.14),(r*.55,r),'copper',20)
    tube(p(.135),p(.88),(r,r*.92),'alloy',28)
    tube(p(.86),p(.946),(r*.94,r*.55),'wire',24)
    tube(p(.92),b,r*.51,'alloy',24)
    tube(p(.99),p(1.004),r*.427,'rib',24)
    for t in [.18,.22,.65,.84]:
        tube(p(t),p(t+.029),r*(1.027-.081*t),'wire',22)

def number(f,ink):
    for pts in [
        [(-.92,.58),(-.57,.93),(-.25,.93),(-.46,-.9),(-.87,-.9),(-.7,.407),(-.94,.215)],
        [(-.046,.93),(.962,.93),(.914,.558),(.336,-.9),(-.122,-.9),(.472,.494),(-.094,.494)]
    ]:
        solid([f(x,y) for x,y in pts],(.0014 if f(0,0)[0]>0 else -.0014,0,0),ink)

section([(-1.42,.432,.296,.044,0),(-.766,.426,.346,.093,0),
         (.21,.404,.375,.113,0),(.83,.431,.295,.118,0),
         (1.31,.433,.234,.055,0)],'rib')
# Cage left and right sides, impact braces, window rails and shock towers.
for s in sides:
    def p(x,y,z):return (s*x,y,z)
    def arc(points,r=.0245,mat='amber'):
        pipe([p(*pt) for pt in points],r,mat,12)
    arc([(.31,.393,-1.51),(.402,.343,-.547),(.401,.344,.641),(.257,.42,1.352)],.026,'wire')
    arc([(.275,.468,-1.486),(.338,.716,-1.221),(.394,.809,-.646),(.412,.85,-.453),
         (.416,.812,.334),(.388,.728,.757),(.282,.722,1.213),(.24,.607,1.423)])
    arc([(.411,.344,-.413),(.405,.827,-.441),(.343,1.485,-.374),(.328,1.563,-.335),
         (.323,1.602,-.267),(.31,1.616,.177),(.329,1.569,.264),(.377,1.009,.601),
         (.398,.809,.642),(.401,.347,.535)],.028)
    arc([(.342,1.488,-.365),(.36,1.003,-.873),(.325,.702,-1.31)],.024)
    arc([(.336,.72,-1.186),(.416,.36,-.429)],.017,'wire')
    arc([(.332,.386,-1.362),(.345,.81,-.81)],.018,'wire')
    arc([(.412,.816,-.415),(.402,.358,.478)],.02)
    arc([(.399,.36,-.343),(.397,.821,.408)],.019,'wire')
    arc([(.38,1.014,.592),(.319,.809,1.131),(.251,.614,1.376)],.019)
    arc([(.258,.407,1.248),(.323,.807,1.172),(.34,.423,.899)],.019,'wire')
    # Notched side panels and painted cut-outs.
    def side_panel(x,pts,mat):
        solid([p(x,y,z) for y,z in pts],(-.005*s,0,0),mat)
    side_panel(.414,[(.376,-.373),(.373,.58),(.694,.686),(.797,.293),(.827,-.409)],'rib')
    side_panel(.422,[(.71,-.357),(.773,.363),(.716,.587),(.552,.2),(.398,-.326)],'amber')
    side_panel(.425,[(.689,-.363),(.732,.262),(.685,.27),(.556,-.321)],'cowl')
    for k in range(4):
        offset=k*.072
        side_panel(.427,[(.435,.08+offset),(.697,.311+offset),
                         (.674,.341+offset),(.435,.104+offset)],'wire')
    for y,z in [(.41,-.306),(.407,.51),(.749,.313),(.748,-.35)]:
        tube(p(.414,y,z),p(.437,y,z),.011,'alloy',6)
    # Number board at the cage, not over the driver's field of vision.
    side_panel(.38,[(1.236,-.408),(1.014,-.394),(.999,-.813),(1.229,-.649)],'cowl')
    number(lambda x,y:p(.384,1.118+.102*y,-.557-.094*x*s),'rib')
    arc([(.335,1.115,-.437),(.381,1.115,-.437)],.018,'alloy')
    # Mirrors, retractable restraints and a formed bucket seat.
    arc([(.363,1.147,.525),(.474,1.178,.456)],.012,'wire')
    box(p(.49,1.18,.453),(.133,.082,.046),'rib',rot(s*.265,'Y'))
    box(p(.49,1.18,.435),(.117,.069,.022),'alloy',rot(s*.265,'Y'))
    box(p(.214,.82,-.309),(.055,.526,.168),'woven',rot(-.123))
    box(p(.206,.585,-.081),(.055,.119,.412),'woven')
    box(p(.14,1.064,-.325),(.066,.31,.057),'cherry',rot(-.133))
    arc([(.213,.592,-.231),(.124,.592,.095),(.074,.651,.539)],.016,'wire')
    # Tail guard and LED running lights.
    arc([(.388,.519,-1.496),(.485,.544,-1.34),(.482,.585,-.438),(.392,.516,-.358)],.016,'wire')
    box(p(.305,.705,-1.298),(.162,.084,.046),'wire')
    for k in range(3):
        box(p(.257+.048*k,.705,-1.333),(.041,.044,.023),'stop')
    for k in range(2):
        beam(*p(.184+.106*k,.867,1.092-.015*k),.051)
    tube(p(.178,.719,1.110),p(.224,.879,1.104),.019,'wire')
    # Fouled brass / nickel exhaust headers from opposing cylinder banks.
    box(p(.146,.578,-1.102),(.114,.255,.43),'wire',rot(s*.68,'Z'))
    for k in range(4):
        z=-.915-k*.108
        arc([(.176,.582,z),(.236,.566,z),(.303,.598,z-.023),(.359,.684,z-.072),
             (.361,.757,z-.033),(.307,.789,-1.13)],.021,'copper')
        arc([(.25,.57,z-.008),(.271,.576,z-.014)],.024,'alloy')
        tube(p(.175,.679,z),p(.264,.704,z),.036,'wire')
    box(p(.167,.706,-1.092),(.148,.086,.438),'alloy',rot(s*.453,'Z'))
    for k in range(10):
        box(p(.173,.745,-.91-.04*k),(.117,.016,.013),'wire',rot(s*.453,'Z'))
    arc([(.318,.788,-1.135),(.299,.817,-1.067),(.251,.814,-.934)],.045,'wire')
    muffler(p(.253,.819,-.948),p(.248,.884,-1.525),.064)
    # Billet air trumpets.
    for k in range(3):
        z=-.971-.117*k
        pipe([p(.058,.68,z),p(.111,.827,z),p(.124,.858,z)],[.042,.041,.055],'gold',20)
        tube(p(.121,.85,z),p(.128,.867,z),.046,'rib',16)
# Torsion braces forming the main safety cell and lower bumper.
for y,z,w in [(.391,-1.482,.297),(.413,1.368,.243),(.601,1.406,.237),(.761,1.139,.306),
              (.829,-.543,.392),(1.004,.584,.379),(1.566,-.325,.324),(1.611,.189,.311)]:
    tube((-w,y,z),(w,y,z),.022,'amber')
for s in sides:
    tube((.351*s,1.451,-.395),(-.397*s,.816,-.467),.017,'wire')
    tube((.298*s,1.606,-.227),(-.294*s,1.613,.166),.016,'amber')
    tube((.39*s,.83,-.514),(.31*s,.679,-1.266),.016,'wire')
    tube((.278*s,.43,1.227),(.55*s,.448,1.461),.022,'wire')
pipe([(-.282,.48,1.332),(-.472,.517,1.479),(.472,.517,1.479),(.282,.48,1.332)],.027,'wire')
# Scalloped bonnet, center stripe and adjustable roof shade.
section([(.514,.817,.353,.119,0),(.734,.791,.361,.097,0),(1.12,.728,.264,.079,0),
         (1.308,.677,.219,.058,0),(1.386,.599,.201,.031,0)],'amber',.382)
section([(.516,.935,.172,.01,0),(.74,.885,.158,.012,0),(1.119,.807,.098,.012,0),
         (1.308,.739,.055,.008,0)],'rib')
for k in range(5):
    box((0,.89-k*.009,.758+.046*k),(.23-.011*k,.023,.026),'wire',rot(.18))
box((0,1.636,-.063),(.716,.021,.535),'rib',rot(.041))
for s in sides:
    box((s*.262,1.648,-.063),(.115,.008,.49),'amber',rot(.041))
    box((s*.177,1.648,-.063),(.022,.009,.491),'cowl',rot(.041))
box((0,1.607,.244),(.663,.077,.077),'rib')
for k in range(13):
    beam((k-6)*.047,1.608,.262,.022)
# Pedals, steering column and dash binnacle.
for s in sides:
    box((s*.11,.492,.531),(.112,.148,.034),'alloy',rot(-.387))
    for k in range(5):
        box((s*.11,.448+k*.022,.524-k*.009),(.094,.008,.009),'rib')
box((0,.524,-.102),(.414,.094,.51),'woven')
box((0,.88,-.356),(.456,.679,.101),'rib',rot(-.107))
box((0,.93,-.32),(.367,.576,.093),'woven',rot(-.107))
box((0,1.247,-.382),(.269,.156,.093),'rib')
tube((0,.833,.547),(0,.953,.244),.029,'wire')
box((0,.943,.425),(.395,.12,.119),'rib')
box((0,.582,-1.088),(.239,.243,.549),'wire')
tube((0,.557,-1.373),(0,.557,-1.409),.127,'rib',32)
for k in range(7):
    a=tau*k/7
    tube((.095*cos(a),.557+.095*sin(a),-1.393),(.095*cos(a),.557+.095*sin(a),-1.423),.011,'alloy',6)
# Slatted rear cooler. Red rear beacon is visible from chase view.
box((0,.949,-.655),(.612,.314,.089),'rib',rot(.124))
for k in range(18):
    box((0,.824+k*.015,-.72+.00188*k),(.558,.006,.024),'wire',rot(.124))
for k in [-1,0,1]:
    box((k*.179,.956,-.727),(.019,.303,.021),'alloy',rot(.124))
box((0,1.11,-.659),(.326,.046,.075),'wire')
box((0,1.112,-.7),(.276,.027,.013),'stop')
finish('Rail',.0028)
# Local Z is the steering axis. The rig rotates the wheel and grip targets together.
ring_z(0,.949,.234,.161,.017,'rib',48)
for a in (0,pi,-pi/2):
    tube((0,.949,.234),(.159*cos(a),.949+.159*sin(a),.234),.02,'wire')
tube((0,.949,.243),(0,.949,.211),.047,'alloy',20)
tube((0,.949,.211),(0,.949,.196),.029,'rib',16)
box((0,1.109,.234),(.023,.036,.036),'amber')
finish('RailWheel',.0018,(0,.949,.234))

# Two-stroke sport quad. The two narrow expansion chambers sweep forward and
# then turn back along the lower frame into a pair of upswept outlet cans.
section([(-.679,.608,.146,.05,0),(-.166,.5,.183,.14,0),(.26,.463,.166,.179,0),
         (.551,.489,.108,.103,0)],'wire')
section([(-.765,.795,.115,.041,0),(-.616,.804,.154,.062,0),(-.377,.756,.164,.061,0),
         (-.132,.71,.129,.058,0),(.109,.789,.086,.075,0)],'woven')
for k in range(11):
    z=-.66+k*.029
    box((0,.868-k*.006,z),(.271,.012,.016),'rib',rot(.202))
section([(-.071,.708,.142,.039,0),(.085,.773,.179,.105,0),(.265,.746,.19,.101,0),
         (.498,.718,.143,.086,0),(.777,.643,.082,.046,0)],'lagoon')
tube((0,.856,.129),(0,.892,.129),.058,'rib',26)
tube((0,.89,.129),(0,.897,.129),.041,'alloy',16)
for s in sides:
    def p(x,y,z):return (s*x,y,z)
    # Wide swept fenders with pinstripe and cast-in lower lips. Raised top ridges
    # catch the sun and stay well above the full-bump tire envelope.
    front=[(.096,.394,.15,.168,.025),(.234,.567,.164,.238,.035),(.482,.731,.177,.344,.049),
           (.701,.761,.205,.39,.039),(.869,.716,.189,.366,.03),(.932,.681,.155,.362,.016)]
    rear=[(-.947,.675,.186,.357,.025),(-.898,.742,.195,.376,.045),(-.731,.797,.207,.388,.057),
          (-.561,.777,.199,.39,.053),(-.338,.686,.166,.369,.046),(-.231,.478,.104,.343,.031),
          (-.19,.288,.069,.344,.02)]
    for profile in [front,rear]:
        section([(z,y,w,h,s*x) for z,y,w,x,h in profile],'cowl',.473)
        section([(z,y-.026,w+.003,h*.82,s*x) for z,y,w,x,h in profile],'ink',.474)
        section([(z,y+h*.966,w*.318,.008,s*(x+.18*w)) for z,y,w,x,h in profile],'lagoon',.4)
        section([(z,y+h*.84,w*.086,.005,s*(x+.625*w)) for z,y,w,x,h in profile],'cherry',.4)
        for z,y,w,x,h in profile[1:4]:
            tube(p(x-w*.4,y+h*.85,z),p(x-w*.4,y+h*1.13,z),.008,'alloy',6)
    # Number boards and lower shrouds.
    def panel(x,yz,d,mat):
        solid([p(x,y,z) for y,z in yz],p(-d,0,0),mat)
    panel(.201,[(.71,.427),(.81,.236),(.711,.053),(.503,.131),(.42,.361)],.044,'lagoon')
    panel(.207,[(.695,.361),(.767,.253),(.67,.184),(.49,.318)],.006,'cowl')
    for k in range(3):
        panel(.211,[(.542+.036*k,.299),(.563+.036*k,.293),(.613+.036*k,.179),
                    (.591+.036*k,.188)],.006,'ink')
    panel(.217,[(.723,-.138),(.759,-.382),(.665,-.519),(.5,-.209)],.052,'ink')
    panel(.221,[(.7,-.188),(.736,-.367),(.666,-.47),(.539,-.238)],.008,'cowl')
    number(lambda x,y:p(.226,.644+y*.06,-.293-.062*x*s),'ink')
    # Racing nerf bars with a crossed-web footbed and serrated peg.
    pipe([p(.167,.22,-.212),p(.404,.22,-.235),p(.461,.22,-.18),p(.467,.22,.214),
          p(.239,.22,.354),p(.162,.22,.306)],.014,'alloy')
    for k in range(5):
        box(p(.316,.212,-.171+.094*k),(.273,.011,.034),'woven')
    for k in range(3):
        box(p(.234+.091*k,.211,.017),(.033,.012,.408),'woven')
    box(p(.279,.245,-.065),(.206,.039,.071),'wire')
    for k in range(7):
        box(p(.201+.026*k,.269,-.063),(.01,.015,.067),'alloy')
    pipe([p(.401,.25,-.17),p(.381,.312,-.184),p(.341,.506,-.24),
          p(.272,.711,-.48),p(.246,.749,-.809)],.015,'alloy')
    pipe([p(.166,.31,.484),p(.165,.591,.346),p(.12,.751,.186),p(.118,.762,-.36),
          p(.148,.744,-.704)],.019,'cherry')
    pipe([p(.148,.687,-.639),p(.162,.393,-.155),p(.14,.209,-.134),
          p(.145,.214,.348),p(.136,.28,.675),p(.154,.417,.782)],.018,'alloy')
    pipe([p(.121,.639,.301),p(.168,.562,.604),p(.155,.488,.78)],.021,'cherry')
    # Finned cylinder barrels and clutch covers.
    tube(p(.132,.361,-.029),p(.18,.361,-.029),.131,'wire',28)
    tube(p(.177,.361,-.029),p(.207,.361,-.029),(.116,.099),'alloy',28)
    tube(p(.206,.361,-.029),p(.212,.361,-.029),.077,'wire',24)
    for k in range(8):
        a=tau*k/8
        y=.361+.111*sin(a)
        z=-.029+.111*cos(a)
        tube(p(.186,y,z),p(.209,y,z),.008,'alloy',6)
    tube(p(.091,.334,.084),p(.091,.559,.161),.082,'wire',16)
    for k in range(9):
        box(p(.088,.421+.017*k,.116+.005*k),(.164,.007,.195),'alloy',rot(.269))
    pipe([p(.085,.438,.204),p(.142,.429,.316),p(.18,.399,.39),
          p(.213,.343,.405),p(.23,.3,.312),p(.224,.304,.202),p(.224,.347,.133),
          p(.18,.396,-.074),p(.154,.524,-.218),p(.176,.61,-.446)],
         [.023,.034,.039,.049,.056,.05,.043,.033,.026,.029],'copper',16)
    for k in range(3):
        tube(p(.228,.302,.227+.034*k),p(.228,.302,.232+.034*k),.056,'alloy',16)
    muffler(p(.173,.587,-.341),p(.186,.703,-.977),.059)
    pipe([p(.253,.675,-.702),p(.244,.675,-.914),p(.184,.673,-1.021),
          p(0,.673,-1.023)],.014,'alloy')
    # Twin projector lamps and nose brush guard.
    beam(*p(.154,.753,.555),.071)
    tube(p(.16,.71,.544),p(.151,.595,.568),.016,'wire')
    pipe([p(.18,.408,.765),p(.257,.487,.861),p(.222,.565,.918),p(0,.565,.931)],.021,'alloy')
    pipe([p(.124,.244,.518),p(.159,.292,.796),p(.106,.491,.923),p(.094,.572,.931)],.016,'wire')
    box(p(.12,.713,-.873),(.156,.054,.043),'rib')
    box(p(.119,.717,-.896),(.112,.024,.013),'stop')
box((0,.483,.829),(.31,.188,.047),'ink',rot(-.114))
for i in range(7):
    box((0,.417+.021*i,.865-.002*i),(.246-.004*i,.008,.027),'wire')
box((0,.635,-.761),(.221,.109,.055),'wire')
for j in range(5):
    box((-.086+.043*j,.636,-.792),(.026,.068,.014),'rib')
pipe([(0,.685,.411),(0,.778,.33),(0,.939,.285)],.032,'wire')
finish('Twin',.0019)
for s in sides:
    pipe([p(0,.961,.292),p(.135,.961,.292),p(.211,1.034,.307),p(.422,1.034,.241)],.014,'alloy')
    tube(p(.29,1.035,.282),p(.427,1.035,.237),.022,'rib',16)
    for k in range(6):
        tube(p(.306+.018*k,1.035,.277-.006*k),p(.31+.018*k,1.035,.276-.006*k),.023,'rubber',12)
    pipe([p(.277,1.036,.288),p(.302,1.034,.34),p(.397,1.032,.297)],.008,'wire')
    pipe([p(.443,1.031,.24),p(.45,1.018,.329),p(.282,1.003,.392)],.011,'alloy')
    solid([p(.456,.991,.31),p(.454,1.042,.341),p(.42,1.074,.366),p(.266,1.071,.407),
           p(.278,.998,.399)],(0,-.006,-.012),'lagoon')
    solid([p(.458,1.014,.339),p(.451,1.034,.346),p(.297,1.061,.405)],(0,0,-.01),'cowl')
    tube(p(.067,.919,.29),p(.066,.955,.29),.019,'alloy')
tube((-.106,.993,.294),(.106,.993,.294),.042,'ink',20)
for k in [-1,1]:
    tube((.081*k,.993,.294),(.091*k,.993,.294),.044,'cherry',16)
finish('TwinBars',.0015,(0,.938,.292))

# Crossmembers, bearing carriers and bodywork. The inner pivots match the
# inboard anchors that the runtime suspension uses for every moving link.
def subframe(rail):
    offset,height,fore,aft,span,up = (.218,.381,1.18,-1.06,.272,.143) if rail else (.117,.264,.69,-.6,.123,.091)
    for z in (fore,aft):
        for s in sides:
            x=s*offset
            tube((x,height,z-span-.025),(x,height,z+span+.025),.027,'wire')
            tube((x,height,z),(x,height+up+.028,z),.025,'wire')
            for zz in [z-span,z+span]:
                tube((x-s*.029,height,zz),(x+s*.024,height,zz),.029,'wire')
                tube((x+s*.023,height,zz),(x+s*.037,height,zz),.016,'alloy',6)
            tube((x,height+up,z),(x,.51 if rail else .42,z-.143),.021,'wire')
        for zz in [z-span,z+span]:
            tube((-offset,height,zz),(offset,height,zz),.022,'wire')
        tube((-offset,height+up,z),(offset,height+up,z),.021,'wire')
        # Transaxle housing, CV joints and differential filler plug.
        slope=.095 if rail else .072
        tube((-offset,height+.018,z),(offset,height+.018,z),slope*.71,'wire',16)
        tube((-.066,height+.018,z),(.066,height+.018,z),slope,'wire',16)
        for s in sides:
            for k in range(4):
                x=s*(.063+.013*k)
                tube((x,height+.018,z),(x+.006*s,height+.018,z),slope*.89,'rib',20)
            tube((s*.107,height+.018,z),(s*.128,height+.018,z),.055,'alloy',16)
            for k in range(5):
                x=s*(.14+.013*k)
                tube((x,height+.018,z),(x+.006*s,height+.018,z),.055-.003*k,'rib',14)
        tube((0,height+.018,z-.06),(0,height+.018,z-slope-.014),.017,'alloy',6)
        if not rail:
            if z<0:
                pipe([(0,.277,z),(0,.311,z+.196),(0,.309,-.156)],.057,'wire')
            for s in sides:
                tube((s*.117,.28,z),(s*.13,.55,z+.106),.024,'cherry')
                tube((s*.123,.35,z),(s*.174,.426,z-.129),.017,'wire')

subframe(True)
# Cage-mounted bracket tabs, corner bolts, riveted sail panel, cooling hose,
# accessible jack points and heat shields on the driver-facing rear bulkhead.
for s in sides:
    for y,z in [(.817,-.39),(.803,.602),(.366,-.335),(.367,.544)]:
        tube((.412*s,y,z),(.432*s,y,z),.024,'wire')
        tube((.431*s,y,z),(.44*s,y,z),.011,'alloy',6)
    for k in range(14):
        z=-.303+k*.063
        tube((s*.418,.411,z),(s*.432,.411,z),.0058,'alloy',6)
    pipe([(s*.252,.667,-1.239),(s*.312,.708,-1.214),(s*.322,.797,-1.034),
          (s*.294,.983,-.818),(s*.268,1.029,-.655)],.018,'rib')
    tube((.257*s,.649,-1.298),(.334*s,.598,-1.366),.021,'wire')
    tube((.267*s,.653,-1.277),(.332*s,.656,-1.208),.018,'wire')
    for z in [1.148,-.895]:
        y=.811 if z>0 else .836
        tube((s*.283,y,z),(s*.358,y,z),.047,'wire')
        tube((s*.355,y,z),(s*.37,y,z),.023,'alloy',6)
    # Pair of retaining straps on the front anti-roll bar.
    tube((s*.294,.71,1.134),(s*.353,.498,1.382),.016,'wire')
    tube((s*.119,.589,1.421),(s*.118,.481,1.44),.019,'wire')
    for k in range(5):
        y=.487+k*.023
        tube((s*.036,y,-1.403),(s*.035,y,-1.425),.006,'alloy',6)
    # Side marker lights and the coat stripe tucked under the sweep of the cage.
    box((s*.408,.715,.675),(.017,.028,.091),'amber',rot(-.22))
    solid([(s*.426,.781,.291),(s*.426,.752,.311),(s*.426,.716,-.324),
           (s*.426,.743,-.357)],(s*.002,0,0),'rib')
    for k in range(3):
        z=.21+.051*k
        solid([(s*.429,.524,z),(s*.429,.589,z+.071),(s*.429,.599,z+.094),(s*.429,.516,z+.025)],
              (s*.002,0,0),'cowl')
for k in range(7):
    box((0,.491+.017*k,1.425),(.218,.008,.021),'rib',rot(.163))
for k in range(4):
    box((0,.633+k*.036,-1.324),(.19,.017,.016),'wire')
box((0,.393,-1.511),(.234,.097,.018),'wire')
box((0,.392,-1.524),(.212,.083,.019),'amber')
for k in range(7):
    box((-.083+.027*k,.392,-1.535),(.018,.047,.006),'rib',rot(.15,'Z'))
for s in sides:
    tube((s*.294,.422,-1.44),(s*.297,.678,-1.302),.017,'wire')
    # Recessed headlight shrouds with small protective crossbars.
    box((s*.243,.857,1.078),(.234,.127,.067),'rib')
    for k in range(2):
        x=s*(.184+.106*k)
        z=1.169-.015*k
        tube((x-.044,.868,z),(x+.044,.868,z),.005,'wire',6)
        tube((x,.822,z),(x,.914,z),.004,'wire',6)
        tube((x-.044,.864,z-.08),(x+.044,.864,z-.08),.048,'wire')
# External fire bottle with safety labels, pressure head and quick release.
tube((.386,.718,-.643),(.368,1.003,-.518),.045,'cherry',20)
for k in [.12,.82]:
    def bottle(t):return (.386-.018*t,.718+.285*t,-.643+.125*t)
    tube(bottle(k),bottle(k+.059),.048,'alloy',16)
tube(bottle(1),bottle(1.085),(.043,.024),'alloy',18)
tube(bottle(1.085),bottle(1.132),.019,'rib')
box((.403,1.033,-.502),(.08,.013,.034),'cherry')
box((.428,.849,-.589),(.008,.074,.053),'cowl',rot(.41))
finish('RailCarrier',.0012)
subframe(False)
for s in sides:
    # Twin fender support stays. A pair of lamp guards tie the grille to the tank.
    pipe([(s*.158,.598,.38),(s*.195,.644,.48),(s*.312,.665,.511),(s*.45,.697,.58)],.014,'wire')
    pipe([(s*.178,.514,-.302),(s*.237,.652,-.423),(s*.354,.705,-.58)],.017,'wire')
    pipe([(s*.159,.62,-.751),(s*.246,.646,-.788),(s*.405,.718,-.813)],.013,'alloy')
    for y in [.732,.767]:
        tube((s*.087,y,.633),(s*.221,y,.633),.0045,'wire',6)
    tube((s*.154,.691,.636),(s*.154,.819,.636),.0045,'wire',6)
    # CV boots and trailing-arm retainers.
    for z,y in [(-.478,.667),(.604,.563)]:
        tube((s*.117,y,z),(s*.202,y,z),.037,'wire')
        tube((s*.196,y,z),(s*.213,y,z),.018,'alloy',6)
    box((s*.222,.623,-.617),(.027,.249,.047),'wire',rot(.33))
    tube((s*.237,.641,-.657),(s*.248,.641,-.657),.012,'alloy',6)
    pipe([(s*.148,.669,-.896),(s*.149,.575,-.781),(s*.086,.53,-.601)],.015,'wire')
    for k in range(3):
        box((s*.244,.625-.04*k,-.398+.03*k),(.008,.019,.072),'alloy',rot(.51))
    # Clipped fender ends and fasteners.
    for k in [-1,1]:
        for x in [.324,.477]:
            tube((x*s,.68,.851*k),(x*s,.754,.851*k),.006,'wire',6)
box((0,.504,-.733),(.166,.077,.038),'wire')
box((0,.505,-.756),(.149,.063,.013),'cowl')
for k in range(5):
    box((-.058+.027*k,.502,-.764),(.015,.042,.005),'ink',rot(-.18,'Z'))
finish('TwinCarrier',.0015)
# Each hub gets a moving upright. Brake hose, knuckle and two mounting bolts
# meet the wishbone ends throughout travel.
tube((0,-.53,0),(0,.522,0),.135,'wire',16)
for y in [-.485,.479]:
    tube((-.209,y,0),(.209,y,0),.133,'alloy',12)
    tube((-.222,y,0),(.222,y,0),.085,'wire',6)
finish('Upright')

# Gauges are authored in their own plane. The Tach and Speed needles are
# children rotated by the live engine and chassis speeds.
dial_font = {
    '0':('111','101','101','101','111'), '1':('010','110','010','010','111'),
    '2':('111','001','111','100','111'), '3':('111','001','111','001','111'),
    '4':('101','101','111','001','001'), '5':('111','100','111','001','111'),
    '6':('111','100','111','101','111'), '7':('111','001','010','010','010'),
    '8':('111','101','111','101','111'), '9':('111','101','111','001','111'),
    'M':('101','111','111','101','101'), 'P':('111','101','111','100','100'),
    'H':('101','101','111','101','101'), 'R':('111','101','110','101','101'),
}
def lettering(x,y,z,chars,scale,color):
    for k,c in enumerate(chars):
        for j,row in enumerate(dial_font[c]):
            for h,state in enumerate(row):
                if state=='1':
                    xx=x+scale*(1-h-4*(k-(len(chars)-1)*.5))
                    box((xx,y+(2-j)*scale,z),(scale*1.07,scale*1.07,.0007),color)

box((0,-.017,.044),(.373,.16,.094),'rib')
box((0,-.095,.034),(.307,.054,.082),'wire')
for s in sides:
    x=s*.092
    tube((x,0,.086),(x,0,-.007),.084,'wire',48)
    ring_z(x,0,-.009,.073,.006,'alloy',48)
    tube((x,0,-.006),(x,0,-.011),.071,'rib',48)
    sectors=6 if s==1 else 5
    for i in range(4*sectors+1):
        a=2.27*(2*i/(4*sectors)-1)
        is_main=i%4==0
        tint='stop' if s<0 and i>=17 else ('led' if is_main else 'cowl')
        m=rot(a,'Z')
        box(V((x,0,-.012))+m@V((0,.061,0)),(.003 if is_main else .002,.01 if is_main else .005,.0013),tint,m)
        if is_main:
            label=str((20 if s>0 else 2)*(i//4))
            lettering(x-.043*sin(a),.043*cos(a),-.012,label,.0021,'led')
    lettering(x,-.038,-.012,"MPH" if s>0 else "RPM",.0026,'led')
    for h in [-1,1]:
        tube((x+.072*h,-.068,-.002),(x+.072*h,-.068,-.01),.003,'alloy',8)
for h in range(-2,3):
    box((.011*h,-.064,-.004),(.008,.009,.008),'cherry' if h>=1 else 'amber')
finish('Cluster',ao=.064)
solid([(-.0033,-.016,0),(-.002,.063,0),(.002,.063,0),(.0033,-.016,0)],(0,0,-.002),'stop')
tube((0,0,0),(0,0,-.005),.009,'alloy',16)
tube((0,0,-.005),(0,0,-.007),.006,'amber',16)
finish('Needle',ao=.01)

target = Path(__file__).resolve().parents[1] / 'assets/rides/motorsport.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,
                          export_animations=False,export_vertex_color='ACTIVE')
