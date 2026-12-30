"""Slipcrest rally kit. Construct articulated accessories in vehicle metres in Blender."""
from pathlib import Path
from math import sin, cos, tau
import bpy
from mathutils import Vector

bpy.ops.wm.read_factory_settings(use_empty=True)
materials = {}
for name, rgb, metal, finish in [
    ('polymer','161b20',.14,.46), ('rubber','191a1b',0,.87), ('canvas','574b3d',0,.91),
    ('aluminium','b1b3b3',.84,.32),
    ('safety','eabe26',.2,.42), ('ceramic','f4e9ce',.04,.31), ('flame','8a1d0e',.16,.42),
    ('steel','353b40',.67,.33), ('lenses','fc2805',.37,.19)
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

def block(p,size,mat):
    x,y,z=[v*.5 for v in size]
    solid([Vector(p)+Vector((x*i,y*j,-z)) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],Vector((0,0,2*z)),mat)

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
target=Path(__file__).resolve().parents[1]/'assets/rides/equipment.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,export_animations=False)
