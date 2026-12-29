"""Mesh primitives, finishes and vertex AO shared by the Blender vehicle builders."""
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
    ('stop','fc1d09',.35,.24), ('woven','242325',0,.78),
    ('scarlet','e83813',.28,.25), ('cobalt','1863df',.39,.22)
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
    for i in range(40):
        z=(i+.5)/40
        r=(1.-z*z)**.5
        rays.append(V((r*cos(i*2.39996),r*sin(i*2.39996),z)))
    for v in mesh.vertices:
        q=Z.rotation_difference(v.normal)
        score=0.
        for d in rays:
            t=tree.ray_cast(v.co+v.normal*.001,q@d,reach)[3]
            if t is not None: score+=(1.-t/reach)*d.z
        shade=max(.19,1.-score/20.8)
        attr.data[v.index].color=(shade,shade,shade,1.)

def finish(name,bevel=0,origin=(0,0,0),ao=.185,bevel_clearance=0):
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
        if bevel_clearance:
            # A tiny fastener can clamp every chamfer on the same mesh.
            # Keep the cut on substantial edges with room at both ends.
            edges = [e for e in edges if all(other.calc_length() > bevel_clearance
                     for v in e.verts for other in v.link_edges)]
        bmesh.ops.bevel(bm,geom=edges,offset=bevel,segments=2,affect='EDGES',clamp_overlap=True)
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
