"""Slipcrest rally kit. Construct articulated accessories in vehicle metres in Blender."""
from pathlib import Path
from math import sin, cos, tau
import bpy
from mathutils import Vector, Matrix

bpy.ops.wm.read_factory_settings(use_empty=True)
materials = {}
for name, rgb, metal, finish in [
    ('polymer','161b20',.14,.46), ('rubber','191a1b',0,.87), ('canvas','574b3d',0,.91),
    ('aluminium','b1b3b3',.84,.32), ('titanium','766b65',.88,.245), ('orange','ed4312',.2,.285),
    ('safety','eabe26',.2,.42), ('ceramic','f4e9ce',.04,.31), ('flame','8a1d0e',.16,.42),
    ('steel','353b40',.67,.33), ('copper','a56932',.84,.27), ('lenses','fc2805',.37,.19)
]:
    mat=bpy.data.materials.new(name)
    mat.use_nodes=True
    bs=mat.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=tuple((int(rgb[i:i+2],16)/255)**2.2 for i in (0,2,4))+(1,)
    bs.inputs['Roughness'].default_value=finish
    bs.inputs['Metallic'].default_value=metal
    materials[name]=mat

vs,fs,shades=[],[],[]
def poly(points,material):
    ids=[]
    for x,y,z in points:
        ids.append(len(vs))
        vs.append((x,-z,y))
    fs.append(ids)
    shades.append(material)

def solid(loop,delta,mat):
    back=[Vector(v)+Vector(delta) for v in loop]
    poly(loop,mat)
    poly(back[::-1],mat)
    for k in range(len(loop)):
        poly([back[k-1],back[k],loop[k],loop[k-1]],mat)

def tube(a,b,r,mat,n=12,r2=None):
    a,b=Vector(a),Vector(b)
    ax=(b-a).normalized()
    l=ax.orthogonal().normalized()
    u=l.cross(ax)
    r2=r2 or r
    ring=[l*cos(i*tau/n)+u*sin(i*tau/n) for i in range(n)]
    near=[a+d*r for d in ring]
    far=[b+d*r2 for d in ring]
    poly(near,mat)
    poly(far[::-1],mat)
    for j in range(n):
        poly([near[j-1],far[j-1],far[j],near[j]],mat)

def block(p,size,mat,rot=None):
    x,y,z=[v*.5 for v in size]
    m=rot or Matrix.Identity(3)
    solid([Vector(p)+m@Vector((x*i,y*j,-z)) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],m@Vector((0,0,2*z)),mat)

def finish(name,bevel=.0018):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(vs,[],fs)
    slots=list(dict.fromkeys(shades))
    for mat in slots:mesh.materials.append(materials[mat])
    for p,key in zip(mesh.polygons,shades):p.material_index=slots.index(key)
    mesh.update()
    obj=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active=obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=.00002)
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    mod=obj.modifiers.new('Radiused edges','BEVEL')
    mod.width=bevel
    mod.segments=2 if bevel>.002 else 1
    mod.harden_normals=True
    mod.angle_limit=.79
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.select_set(False)
    vs.clear();fs.clear();shades.clear()

def panel(x,points,mat,thick=.004):
    solid([(x,y,z) for y,z in points],(-thick if x>0 else thick,0,0),mat)

# Angular radiator scoops, vents, folded tail panels, frame, milled clutch covers.
for s in [-1,1]:
    panel(s*.178,[(.97,.056),(1.012,.294),(.96,.446),(.805,.407),(.57,.211),(.65,.132)],'polymer',.032)
    panel(s*.182,[(1.,.101),(1.02,.313),(.978,.437),(.84,.388),(.622,.218),(.792,.207)],'orange')
    panel(s*.185,[(.982,.105),(.937,.412),(.914,.41),(.88,.173)],'ceramic')
    for k in range(4):
        y=.68+k*.047
        panel(s*.186,[(y,.218),(y+.06,.25+.022*k),(y+.079,.25+.022*k),(y+.027,.218)],'polymer')
    panel(s*.158,[(.993,-.175),(.973,-.781),(.898,-.739),(.748,-.327)],'polymer',.026)
    panel(s*.162,[(.976,-.234),(.957,-.769),(.906,-.696),(.775,-.342)],'ceramic')
    panel(s*.165,[(.967,-.41),(.958,-.733),(.929,-.668),(.912,-.39)],'orange')
    for j in range(3):
        z=-.44-.048*j
        panel(s*.168,[(.828+.018*j,z),(.925,z-.052),(.924,z-.021),(.817+.018*j,z+.027)],'steel')
    for y,z in [(.933,-.681),(.822,-.358),(.94,.389),(.966,.135)]:
        x=.168 if z<0 else .186
        tube((s*x,y,z),(s*(x+.007),y,z),.009,'aluminium',6)
    tube((s*.118,.25,-.172),(s*.131,.325,.252),.021,'titanium')
    tube((s*.131,.325,.252),(s*.115,.827,.303),.018,'aluminium')
    tube((s*.123,.392,-.02),(s*.151,.392,-.02),.106,'steel',36)
    tube((s*.151,.392,-.02),(s*.155,.392,-.02),.083,'titanium',32)
    for k in range(10):
        a=tau*k/10
        y,z=.392+.092*cos(a),-.02+.092*sin(a)
        tube((s*.147,y,z),(s*.158,y,z),.007,'aluminium',6)
    for k in range(7):block((s*.145,.515+.014*k,.086),(.045,.006,.131),'steel')
    tube((s*.096,.957,-.652),(s*.069,.99,-1.01),.012,'polymer')
# Two-stage muffler with crimp rings, heat shield and recessed outlet.
def muff(t):return (-.12,.659+.121*t,-.378-.521*t)
tube(muff(.014),muff(1.015),.061,'titanium',40,.053)
for t in [.075,.31,.76,.93]:
    tube(muff(t),muff(t+.04),.063-.006*t,'steel',32)
tube(muff(1.),muff(1.09),.056,'aluminium',36,.036)
tube(muff(1.07),muff(1.124),.034,'steel',36)
tube(muff(1.123),muff(1.127),.027,'rubber',32)
for i in range(6):
    block((-.177,.712+i*.006,-.615-i*.025),(.012,.009,.013),'aluminium')
for k in range(10):
    block((0,1.010,-.462+.051*k),(.16,.012,.012),'rubber')
finish('MXSides')
# Front mask, race digits, hand guards and articulated brake lines.
for s in [-1,1]:
    pts=[(s*.275,1.165,.304),(s*.437,1.155,.316),(s*.469,1.184,.278),(s*.418,1.242,.318),(s*.271,1.221,.342)]
    solid(pts,(0,-.008,-.015),'orange')
    tube((s*.41,1.194,.261),(s*.452,1.18,.308),.008,'aluminium')
    tube((s*.219,1.154,.263),(s*.304,1.185,.307),.009,'polymer')
    for j in range(2):
        tube((s*.085,.79+.043*j,.51-.022*j),(s*.084,.814+.043*j,.498-.022*j),.036,'steel')
def mask(x,y,z=.0):return (x,y,.503-.315*(y-.97)+z)
def badge(points,z,mat):
    solid([mask(x,y,z) for x,y in points],(0,0,-.007),mat)
badge([(-.132,1.18),(.132,1.18),(.106,.953),(.062,.919),(-.062,.919),(-.106,.953)],0,'polymer')
badge([(-.126,1.172),(.126,1.172),(.097,.962),(.056,.931),(-.056,.931),(-.097,.962)],.007,'ceramic')
badge([(-.12,1.157),(.123,1.157),(.118,1.128),(-.118,1.128)],.014,'orange')
badge([(-.071,1.089),(-.037,1.115),(-.013,1.115),(-.033,.982),(-.064,.982),(-.048,1.074),(-.072,1.064)],.015,'polymer')
badge([(.006,1.115),(.087,1.115),(.082,1.087),(.028,.982),(-.008,.982),(.048,1.085),(.002,1.085)],.015,'polymer')
for s in [-1,1]:
    tube((s*.064,1.122,.31),mask(s*.069,1.135),.011,'polymer')
    tube((s*.074,.943,.41),mask(s*.084,.978),.009,'polymer')
    tube(mask(.086*s,.978,.01),mask(.086*s,.978,.024),.006,'steel',8)
finish('MXSteering')
# Quad side rails, steel tread plates, guards, winch, thermal fins and marker lamps.
for s in [-1,1]:
    for y in [.73,.79]:
        tube((s*.507,y,-.862),(s*.586,y,-.71),.012,'steel')
        tube((s*.586,y,-.71),(s*.586,y,-.348),.012,'steel')
        tube((s*.586,y,-.348),(s*.455,y,-.195),.012,'steel')
        tube((s*.585,y,.467),(s*.585,y,.853),.012,'steel')
    panel(s*.242,[(.733,-.133),(.79,.314),(.451,.355),(.371,.03)],'steel',.04)
    for i in range(7):block((s*.247,.496+i*.031,.192),(.024,.013,.144),'polymer')
    for i in range(9):block((s*.328,.252,-.167+i*.059),(.159,.026,.018),'aluminium')
    tube((s*.424,.243,-.22),(s*.424,.246,.355),.016,'steel')
    tube((s*.346,.561,.996),(s*.426,.766,.927),.019,'steel')
    tube((s*.426,.766,.927),(s*.226,.781,1.06),.019,'steel')
    tube((s*.225,.779,1.059),(s*.174,.537,1.043),.02,'steel')
    block((s*.36,.721,-.948),(.184,.093,.045),'polymer')
    block((s*.36,.727,-.973),(.152,.054,.022),'lenses')
    for i in range(6):block((s*(.31+i*.02),.728,-.987),(.006,.051,.007),'flame')
    for z in [-.817,.982]:
        block((s*.411,.761,z-.052),(.092,.039,.095),'safety')
    block((s*.45,.468,-.914),(.253,.32,.022),'rubber')
    block((s*.45,.35,-.928),(.221,.026,.006),'safety')
block((0,.536,1.061),(.362,.193,.078),'polymer')
for y in range(6):block((0,.466+.028*y,1.107),(.284,.012,.025),'steel')
block((0,.513,-.987),(.34,.137,.052),'steel')
for i in range(8):block((-.135+i*.039,.513,-1.016),(.016,.088,.015),'polymer')
for i in range(11):block((-.201+i*.04,.819,.987),(.029,.034,.032),'ceramic')
finish('ATVHardware',.003)
# Tool roll on the rear luggage rack. End caps and two tension straps.
def roll(x):return (x,1.051,-.66)
tube(roll(-.354),roll(.354),.114,'canvas',32)
for side in [-1,1]:
    for r in [.21,.324]:
        tube(roll(r*side),roll((r+.032)*side),.118,'polymer',32)
    tube(roll(.352*side),roll(.366*side),.108,'rubber',28,.079)
    for z in [-.786,-.542]:
        block((.226*side,1.043,z),(.043,.192,.015),'safety')
    block((.226*side,1.175,-.66),(.043,.014,.263),'safety')
    block((.226*side,1.12,-.798),(.056,.059,.017),'steel')
    block((.226*side,1.116,-.809),(.036,.017,.014),'aluminium')
    tube((.036*side,1.156,-.723),(.036*side,1.212,-.723),.009,'polymer')
tube((-.042,1.212,-.723),(.042,1.212,-.723),.011,'rubber')
finish('ATVPack',.004)
# Each of the four wheels gets a separate copy with live rotation & steering.
for i in range(25):
    for j in [-1,1]:
        a=tau*(i+.23*j)/25
        mat=Matrix.Rotation(a,3,'X')
        for r,x,w,b in [(.315,.041,.087,.36),(.295,.092,.056,-.25)]:
            block(mat@Vector((x*j,r,0)),(w,.033,.029),'rubber',mat@Matrix.Rotation(j*b,3,'Y'))
for s in [-1,1]:
    for i in range(12):
        a=tau*i/12
        y,z=.126*cos(a),.126*sin(a)
        tube((s*.093,y,z),(s*.111,y,z),.008,'aluminium',6)
    tube((s*.074,0,0),(s*.119,0,0),.055,'steel',24)
    tube((s*.119,0,0),(s*.124,0,0),.034,'titanium',12)
finish('ATVLugs',.003)
target=Path(__file__).resolve().parents[1]/'assets/rides/equipment.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,export_animations=False)
