"""Build the Slipcrest MX rider. Run Blender --background --factory-startup -P tools/rider.py."""
import bpy
from math import pi,sin,cos
from pathlib import Path
from mathutils import Vector
from mathutils.bvhtree import BVHTree
def occlusion(mesh):
    # Per-part vertex occlusion. Keeping the limbs separate avoids baking a
    # shadow from a reference pose onto moving joints or the steering hands.
    tree=BVHTree.FromPolygons([v.co for v in mesh.vertices],[face.vertices[:] for face in mesh.polygons])
    attr=mesh.color_attributes.new(name='Occlusion',type='BYTE_COLOR',domain='POINT')
    rays=[]
    for i in range(24):
        z=(i+.5)/24
        r=(1-z*z)**.5
        rays.append(Vector((r*cos(i*2.39996),r*sin(i*2.39996),z)))
    for v in mesh.vertices:
        q=Vector((0,0,1)).rotation_difference(v.normal)
        score=0.
        for d in rays:
            hit=tree.ray_cast(v.co+v.normal*.001,q@d,.113)[3]
            if hit is not None:score+=(1-hit/.113)*d.z
        tint=max(.24,1-score/13.1)
        attr.data[v.index].color=(tint,tint,tint,1)

bpy.ops.wm.read_factory_settings(use_empty=True)
materials={}
def mat(name,hexcode,rough=.58,metal=0):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    bs=m.node_tree.nodes.get("Principled BSDF")
    bs.inputs['Base Color'].default_value=tuple((int(hexcode[i:i+2],16)/255)**2.2 for i in [0,2,4])+(1,)
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Roughness'].default_value=rough
    materials[name]=m
for item in [('weave','202331'),('sole','11131a'),('mold','333741',.32),('team','ee4318',.49),('milk','eeebe2',.54),('shell','f6f3ec',.22),('carbon','10111b',.24),('stripe','ff4210',.22),('iridium','ffb032',.13,.87),('lemon','edff34'),('trim','7d8894',.24,.51)]:
    mat(*item)

def vec(p):
    x,y,z=p
    return (x,-z,y)
def begin():
    global vs,fs,ids
    vs=[];fs=[];ids=[]
def face(f,colour):
    fs.append(f);ids.append(colour)
def end(name):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(vs,[],fs)
    slots=list(dict.fromkeys(ids))
    for m in slots:mesh.materials.append(materials[m])
    for f,c in zip(mesh.polygons,ids):
        f.material_index=slots.index(c)
        f.use_smooth=len(f.vertices)<=4
    mesh.update()
    entity=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(entity)
    bpy.context.view_layer.objects.active=entity
    entity.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    entity.select_set(False)
    mesh.update()
    occlusion(mesh)

def loft(profiles,col,at=(0,0,0),n=32,power=1,detail=None,warp=None,cloth=False):
    origin=len(vs)
    if cloth:
        # Sample fabric folds along the arm and leg while retaining the original
        # pattern boundaries and exact attachment rings on either end.
        rings=[(0,profiles[0])]
        for j in range(1,len(profiles)):
            a,b=profiles[j-1:j+1]
            count=max(2,round((b[0]-a[0])/.009))
            for k in range(1,count+1):
                rings.append((j,tuple(x+(y-x)*k/count for x,y in zip(a,b))))
        profiles=[r for _,r in rings]
    for j,row in enumerate(profiles):
        y,rx,rz=row[:3]
        for i in range(n):
            a=i*2*pi/n
            def shape(u):return abs(u)**power*(1 if u>0 else -1)
            x=rx*shape(sin(a)); z=rz*shape(cos(a))+(row[3] if len(row)>3 else 0)
            pos=(x,y,z)
            if cloth:
                grain=.037*sin(y*148+4*sin(a+.7))+.028*cos(y*92-3*a)+.021*sin(y*243+2*a)
                grain*=.58+.39*cos(2*a+1)
                pos=(x*(1+grain),y+.007*sin(3*a+9*y),z*(1+grain))
            if warp:pos=warp(j,a,x,y,z)
            vs.append(vec(tuple(b+c for b,c in zip(at,pos))))
            if j:
                k=origin+j*n+i; l=origin+j*n+(i+1)%n
                tag=rings[j][0] if cloth else j
                colour=detail(tag,i,n,col) if detail else (col if type(col)==str else col[tag-1])
                face((k,l,l-n,k-n),colour)
    face(tuple(origin+i for i in range(n)),ids[-1])
    face(tuple(origin+n*(len(profiles)-1)+i for i in reversed(range(n))),ids[-1])
def oval(p,r,col,segments=24):
    rows=[(r[1]*sin(i*pi/14),r[0]*cos(i*pi/14),r[2]*cos(i*pi/14)) for i in range(-6,7)]
    loft(rows,col,p,segments)
def pad(p,size,c,power=.34):
    rx,ry,rz=[v*.5 for v in size]
    loft([(ry*y,rx*k,rz*k) for y,k in [(-1,.83),(-.82,.96),(-.58,1),(.58,1),(.82,.96),(1,.83)]],c,p,16,power)
def stripe(y,rx,rz,thick,c,off=0):
    loft([(y-thick/2,rx,rz,off),(y+thick/2,rx,rz,off)],c)
def bolt(x,y,z):
    oval((x,y,z),(.009,.009,.009),'trim',12)

# Low-profile extruded seams, rubber ribs and edge mouldings. Follow the
# panel in rider space (+Z is forward) and close the ends on each strip.
def welt(points,wide,depth,c):
    a=Vector(wide)*.5
    b=Vector(depth)*.5
    for j,pt in enumerate(points):
        i=len(vs)
        for edge in (-a-b,a-b,a+b,-a+b):
            vs.append(vec(Vector(pt)+edge))
        if j:
            for k in range(4):
                m=i+(k+1)%4
                face((i+k,m,m-4,i+k-4),c)
        else:face((i,i+1,i+2,i+3),c)
    face((i+3,i+2,i+1,i),c)

# The spine rotates from the hip. Tailoring uses asymmetrically folded fabric at the waist.
begin()
loft([(-.091,.104,.086),(-.042,.165,.118),(.013,.171,.125),(.092,.149,.108),(.112,.147,.115),(.139,.144,.107),(.166,.155,.123),(.182,.143,.109),(.197,.151,.118),(.225,.15,.117),(.302,.17,.135),(.379,.189,.135),(.436,.212,.122),(.475,.203,.11),(.51,.147,.095),(.534,.092,.08)],
    'team',detail=lambda j,i,n,c:'weave' if j<5 or (8<=j<14 and min(abs(i-n//4),abs(i-3*n//4))<3) else 'milk' if j in [6,13] else c,
    warp=lambda j,a,x,y,z:(x,y+.013*sin(a*3+j*.34),z+.004*sin(6*a+j*3)))
stripe(.066,.161,.124,.038,'sole')
pad((0,.065,-.125),(.126,.029,.013),'mold')
oval((0,.509,0),(.084,.118,.085),'weave')
stripe(.518,.102,.102,.038,'carbon')
# Moulded back protector and ribbing.
loft([(.142,.072,.014),(.181,.116,.023),(.385,.137,.026),(.432,.16,.024),(.466,.141,.018),(.489,.073,.016)],'weave',(0,0,-.12),24,.46)
for i in range(5):
    pad((0,.19+.017*i,-.146),(.168+i*.008,.011,.013),'mold')
for side in [-1,1]:
    for y in [.311,.345,.379,.413]:
        pad((.114*side,y,-.142),(.018,.021,.009),'team')
    pad((side*.158,.427,.007),(.054,.145,.227),'mold')
    pad((side*.159,.443,-.104),(.042,.074,.017),'milk')
    pad((side*.157,.425,-.116),(.046,.011,.009),'team')
# Race number 17 at the back
for x,y,w,h in [(-.042,.356,.024,.135),(-.059,.407,.022,.022),(.038,.411,.079,.024),(.066,.385,.022,.032)]:
    pad((-x,y,-.151),(w,h,.01),'milk')
for i in range(9):
    pad((-.064+i*.0045,.376-i*.01,-.151),(.024,.015,.01),'milk')
pad((0,.447,-.149),(.14,.009,.007),'lemon')
# Segmented front stone guard, perforations, webbing and team insignia.
loft([(.179,.09,.013),(.216,.115,.023),(.357,.144,.032),(.41,.158,.026),(.449,.145,.019),(.463,.072,.013)],'carbon',(0,0,.12),28,.56)
for s in [-1,1]:
    pad((s*.114,.433,.122),(.043,.096,.031),'mold')
    pad((s*.114,.459,.134),(.046,.023,.013),'team')
    bolt(s*.115,.411,.143)
    for i in range(5):
        pad((s*(.078+i*.005),.224+i*.022,.145),(.026,.011,.01),'team')
    for i in range(3):
        pad((.077*s,.373-.019*i,.151),(.032,.009,.009),'mold')
for i in range(4):
    pad((0,.213+i*.024,.146),(.104+i*.009,.013,.012),'mold')
for x in [-.036,0,.036]:
    loft([(.334,.012,.004,-.018),(.386,.012,.004,.018)],'milk',(x,0,.158),12,.35,
        warp=lambda j,a,x,y,z:(x+z-(.018 if j else -.018)+(.017 if j else -.017),y,z-(.018 if j else -.018)))
pad((0,.321,.155),(.153,.008,.008),'lemon')
# Lumbar brace, buckles, contrasting bound edges and flexible back plates.
for s in (-1,1):
    welt([(s*x,y,z) for x,y,z in [
        (.065,.47,-.142),(.133,.43,-.141),(.132,.39,-.139),
        (.123,.31,-.138),(.108,.21,-.138),(.07,.155,-.132)]],
        (.009,0,0),(0,0,.011),'mold')
    pad((s*.101,.454,-.134),(.041,.029,.017),'sole')
    pad((s*.101,.454,-.145),(.029,.019,.008),'trim')
    pad((s*.101,.454,-.15),(.017,.009,.006),'carbon')
    welt([(s*.047,.064,-.124),(s*.101,.061,-.1),(s*.148,.064,-.059)],
        (0,.029,0),(0,0,.008),'mold')
    for j in range(4):
        # Shingled vent covers on the front of the chest armour.
        welt([(s*.057,.25+.021*j,.152),(s*.098,.257+.021*j,.145)],
            (0,.007,0),(0,0,.009),'mold')
    for j in range(3):
        welt([(s*.114,.295+j*.033,-.13),(s*.127,.305+j*.033,-.126)],
            (0,.012,0),(0,0,.014),'carbon')
for j in range(4):
    welt([(-.073,.184+j*.017,-.154),(-.021,.177+j*.017,-.156),
           (.021,.177+j*.017,-.156),(.073,.184+j*.017,-.154)],
           (0,.005,0),(0,0,.006),'carbon')
end('Jacket')

begin()
# Offset dome, rim, peak, rear vents, goggle strap, floating lens and jaw guard.
loft([(-.127,.085,.102),(-.11,.117,.136),(-.073,.136,.154),(-.01,.145,.164),(.053,.14,.164),(.098,.126,.148),(.133,.101,.128),(.155,.058,.076),(.161,.029,.038)],
    'shell',n=48,detail=lambda j,i,n,c:'carbon' if j==1 or (16<i<31 and j==3) else 'stripe' if j in [5,6] or min(abs(i-18),abs(i-29))<2 else c)
stripe(.002,.148,.167,.051,'carbon')
stripe(.014,.149,.168,.009,'stripe')
pad((0,-.002,-.166),(.104,.041,.012),'shell')
pad((0,.0,-.174),(.067,.02,.005),'carbon')
for s in [-1,1]:
    oval((.139*s,-.04,.037),(.008,.028,.034),'weave')
    bolt(s*.149,-.035,.038)
    for j in range(3):
        pad((s*(.042+.018*j),.058,-.155+.008*j),(.011,.022,.009),'carbon')
loft([(-.088,.118,.037,.136),(-.062,.112,.047,.154),(-.013,.11,.036,.139),(.04,.109,.041,.126),(.059,.098,.032,.121)],'carbon')
loft([(-.034,.108,.031,.127),(-.021,.126,.04,.135),(.037,.124,.044,.133),(.059,.106,.035,.122)],'stripe')
loft([(-.025,.094,.033,.144),(-.012,.116,.045,.14),(.034,.111,.045,.14),(.047,.089,.036,.144)],'iridium')
loft([(-.132,.078,.092,.122),(-.11,.112,.142,.083),(-.075,.126,.116,.096),(-.06,.106,.089,.111)],['carbon','shell','stripe'],power=.72)
pad((0,-.098,.223),(.078,.053,.015),'mold')
for i in range(3):pad((0,-.108+i*.013,.229),(.047,.006,.006),'sole')
loft([(.066,.133,.142,.096),(.076,.139,.151,.097),(.085,.134,.148,.096)],['carbon','shell'],power=.60,warp=lambda j,a,x,y,z:(x,y+.13*z+.019*cos(2*a),z))
pad((0,.151,-.038),(.084,.014,.1),'carbon')
for s in [-1,1]:
    # Flush vent ribs, goggle strap buckle, filter and visor fastener.
    pad((s*.148,.003,-.011),(.013,.046,.072),'carbon')
    for j in range(3):
        pad((s*.155,.002,.008-j*.021),(.005,.029,.009),'milk')
        pad((s*.126,-.092,.117+j*.014),(.012,.029,.007),'weave')
    bolt(s*.132,.073,.091)
    for i in range(4):
        pad((s*(.025+.014*i),.136-.005*i,.083),(.007,.011,.061),'carbon')
# Peak underside and trim. The swept cheek bars connect the chin guard
# to its pivots rather than floating a separate mask below the goggles.
loft([(.061,.133,.143,.096),(.067,.134,.144,.096)],'carbon',power=.6,
    warp=lambda j,a,x,y,z:(x,y+.13*z+.019*cos(2*a),z))
for s in (-1,1):
    welt([(s*x,y,z) for x,y,z in [
        (.129,-.07,-.044),(.141,-.055,.029),(.132,-.077,.11),
        (.113,-.081,.165),(.043,-.089,.217)]],
        (.012,0,.006),(0,.036,0),'carbon')
    welt([(s*x,y,z) for x,y,z in [
        (.138,-.062,.025),(.136,-.083,.11),(.115,-.09,.165),(.046,-.10,.219)]],
        (.012,0,.005),(0,.012,0),'stripe')
    welt([(s*x,y,z) for x,y,z in [
        (.133,.075,-.035),(.14,.073,.055),(.119,.083,.182),(.081,.087,.224)]],
        (.009,0,.005),(0,.012,0),'stripe')
    oval((s*.142,.067,.051),(.006,.015,.015),'carbon',12)
    oval((s*.148,.067,.051),(.005,.01,.01),'trim',12)
    # Exhaust vents above the goggle strap, with tapered outlet lips.
    welt([(s*.018,.103,-.138),(s*.055,.099,-.126),(s*.097,.083,-.096)],
        (0,.026,0),(0,0,.028),'carbon')
    for j in range(2):
        welt([(s*.018,.10+j*.009,-.15),(s*.055,.096+j*.009,-.138),
              (s*.097,.08+j*.009,-.108)],(0,.004,0),(0,0,.008),'mold')
    welt([(s*.081,.114,-.053),(s*.078,.139,.003),(s*.072,.13,.081)],
        (.02,0,0),(0,.011,0),'stripe')
    pad((s*.023,.0,-.181),(.006,.028,.008),'trim')
    for j in range(3):
        welt([(s*(.035+j*.019),-.054,-.151),
              (s*(.054+j*.019),-.047,-.146+j*.009)],(0,.01,0),(0,0,.009),'carbon')
    # Tear-off stud and reflective piping.
    oval((s*.097,.006,.17),(.004,.005,.005),'trim',10)
    welt([(s*.148,.026,-.026),(s*.122,.026,-.093),(s*.07,.026,-.148),
          (s*.029,.026,-.165)],(0,.006,0),(0,0,.009),'shell')
end('Helmet')

for s,suffix in [(1,'L'),(-1,'R')]:
    begin()
    loft([(-.34,.05,.054),(-.307,.061,.056),(-.277,.059,.061),(-.241,.073,.07),(-.228,.069,.066),(-.182,.081,.076),(-.130,.082,.081),(-.064,.091,.09),(-.025,.094,.094),(.025,.089,.086),(.064,.063,.056),(.074,.024,.031)],
        ['weave','milk','team','team','weave','team','team','milk','weave','team','team'],cloth=True)
    oval((s*.061,-.046,0),(.047,.104,.091),'mold')
    pad((s*.101,-.044,.0),(.018,.095,.061),'team')
    for j in range(3):
        welt([(s*.11,-.072+.021*j,-.025),(s*.117,-.072+.021*j,.01),
            (s*.108,-.065+.021*j,.045)],(.006,0,0),(0,.008,0),'mold')
    end('Sleeve'+suffix)
    begin()
    loft([(-.27,.037,.042),(-.248,.044,.048),(-.214,.048,.048),(-.192,.052,.054),(-.166,.054,.057),(-.097,.063,.066),(-.079,.069,.065),(-.034,.065,.067),(.008,.066,.063),(.042,.045,.041)],
        ['sole','team','milk','milk','team','weave','mold','mold','weave'],cloth=True)
    oval((0,-.027,-.039),(.067,.093,.052),'mold')
    for j in range(3):pad((0,-.078+j*.018,-.080),(.074,.008,.015),'sole')
    end('GloveSleeve'+suffix)
    begin()
    oval((0,0,0),(.059,.051,.059),'sole')
    for j in range(4):
        pad(((j-1.5)*.023,.008,.031),(.021,.059,.056),'team')
        oval(((j-1.5)*.023,.036,.022),(.011,.012,.018),'milk',12)
    for j in range(4):
        welt([((j-1.5)*.023,-.018,.055),((j-1.5)*.023,.012,.061),
              ((j-1.5)*.023,.034,.045)],(.015,0,0),(0,0,.006),'sole')
    oval((-s*.045,.002,-.02),(.019,.032,.047),'team',12)
    end('Grip'+suffix)
    begin()
    loft([(-.43,.061,.067),(-.389,.074,.081),(-.354,.076,.083),(-.339,.08,.078),(-.313,.081,.084),(-.289,.083,.09),(-.2,.086,.102),(-.076,.095,.114),(.006,.092,.111),(.058,.068,.08)],
        'weave',detail=lambda j,i,n,c:'team' if j in [4,5] or (j in [6,7] and abs(i-(8 if s>0 else 24))<4) else 'milk' if j==3 else c,cloth=True)
    oval((s*.036,-.377,.046),(.079,.112,.066),'carbon')
    pad((.058*s,-.379,.102),(.074,.105,.026),'mold')
    for j in range(3):
        welt([(s*.099,-.42+j*.03,.06),(s*.119,-.417+j*.03,.02)],
             (.011,0,0),(0,.014,0),'mold')
    end('Pants'+suffix)
    begin()
    loft([(-.406,.049,.052),(-.37,.055,.054),(-.33,.059,.065),(-.27,.062,.074),(-.18,.079,.089),(-.14,.079,.087),(-.09,.079,.091),(-.071,.081,.09),(-.019,.074,.071),(.031,.06,.067)],
         ['sole','mold','shell','milk','weave','shell','team','mold','weave'])
    for j in range(3):
        y=-.145-.069*j
        stripe(y,.083-j*.008,.095-j*.007,.024,'carbon')
        pad((s*(.079-.007*j),y,.035),(.018,.031,.059),'trim')
    pad((0,-.19,.076),(.094,.196,.039),'shell')
    for i in range(3):
        pad((s*(.084-.007*i),-.144-.069*i,.044),(.012,.013,.035),'carbon')
        pad((s*(.074-.007*i),-.127-.069*i,-.027),(.014,.012,.064),'team')
    oval((.064*s,-.292,.003),(.017,.037,.038),'mold',16)
    bolt(s*.081,-.292,.003)
    for j in range(3):
        y=-.145-.069*j
        x=(.091-.007*j)*s
        welt([(x,y+.01,.043),(x,y,.014),(x,y-.002,-.027)],
            (.012,0,0),(0,.013,0),'trim')
        pad((x,y,-.018),(.014,.024,.016),'mold')
        for k in range(3):
            welt([(x,y-.004,-.05-.01*k),(x,y+.009,-.05-.01*k)],
                (.006,0,0),(0,0,.004),'carbon')
    for j in range(4):
        welt([(-.034,-.262-j*.021,-.057),(0,-.264-j*.021,-.069),
              (.034,-.262-j*.021,-.057)],(0,.009,0),(0,0,.012),'mold')
    end('Boot'+suffix)
    begin()
    loft([(-.069,.062,.143,.055),(-.06,.066,.151,.055),(-.033,.067,.151,.055),(-.016,.064,.146,.055),(.025,.065,.12,.031),(.066,.057,.069,.006)],['sole','sole','milk','shell','mold'],power=.68)
    pad((0,-.02,.188),(.107,.043,.041),'mold')
    # Rubber tread runs around the arch so peg height stays unchanged.
    for j in range(10):
        if j in (3,4): continue
        z=-.064+j*.027
        width=.06 if 1<=j<=8 else .045
        welt([(-width,-.069,z),(0,-.07,z+.012),(width,-.069,z)],
            (0,0,.016),(0,.013,0),'sole')
    welt([(-.046,-.044,.192),(-.03,-.047,.204),(.03,-.047,.204),
          (.046,-.044,.192)],(0,.018,0),(0,0,.01),'trim')
    end('Sole'+suffix)

target=Path(__file__).resolve().parents[1]/'assets/rides/pilot.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,export_animations=False,export_vertex_color='ACTIVE')
