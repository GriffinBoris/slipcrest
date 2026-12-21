"""Blender --background --factory-startup -P tools/running_gear.py

MX hardware in metres. Rotors and rear sprocket live on the spinning
axles. Calipers and chain runs have their own non-spinning mounts.
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from vehicle_mesh import V, bpy, cos, sin, tau, box, tube, pipe, rot, ring_x, finish


def disc(name, radius, front):
    x = -.065 if front else -.074
    # Floating wave rotor with a machined outer edge and six forged arms.
    ring_x([(x-.0027, radius), (x+.0027, radius), (x+.0027, radius-.024),
            (x-.0027, radius-.024)], 'alloy', 84)
    ring_x([(x-.003, .059), (x+.003, .059), (x+.003, .036), (x-.003, .036)], 'wire')
    for k in range(6):
        m = rot(tau*k/6)
        for sign in (-1, 1):
            tube(m@V((x, .045, 0)), m@V((x, radius-.019, sign*.022)), .007, 'wire', 8)
        for r in (.052, radius-.02):
            tube(m@V((x+.004, r, 0)), m@V((x-.005, r, 0)), .006, 'gold', 12)
            tube(m@V((x-.004, r, 0)), m@V((x-.007, r, 0)), .0036, 'rib', 6)
    for k in range(36):
        m = rot(tau*k/36)
        r = radius-.008-(k%3)*.004
        tube(m@V((x-.003, r, 0)), m@V((x+.003, r, 0)), .0027, 'rib', 8)
    # Retainer and axle washer.
    tube((x-.012, 0, 0), (x+.019, 0, 0), .031, 'wire', 18)
    tube((x-.019, 0, 0), (x-.011, 0, 0), .0195, 'alloy', 6)
    tube((x-.022, 0, 0), (x-.019, 0, 0), .011, 'rib', 12)
    finish(name, ao=.065)
    m = rot(-.87 if front else .59)
    box(m@V((x, radius-.006, 0)), (.041,.05,.084), 'wire', m)
    box(m@V((x-.018, radius-.003, 0)), (.023,.043,.068), 'scarlet', m)
    for offset in (-.019, .019):
        tube(m@V((x-.021,radius-.003,offset)),m@V((x-.031,radius-.003,offset)), .013,'scarlet',16)
        tube(m@V((x-.03,radius-.003,offset)),m@V((x-.034,radius-.003,offset)), .005,'alloy',6)
    pipe([m@V((x-.008, radius, .028)), m@V((x-.023,radius+.027,.043)),
          m@V((x-.016,radius+.012,.074)), (x-.003,.071,.028)],.0038,'rubber',8)
    finish(name+'Caliper', .003, ao=.052)


disc('FrontRotor', .131, True)
disc('RearRotor', .116, False)
# 48 teeth at a nominal 15.875 mm pitch.
x = .098
ring_x([(x-.0035,.118),(x+.0035,.118),(x+.0035,.095),(x-.0035,.095)],'gold',96)
ring_x([(x-.007,.058),(x+.006,.058),(x+.006,.033),(x-.007,.033)],'wire')
tube((.049,0,0),(.104,0,0),.036,'wire',24)
tube((.103,0,0),(.114,0,0),.023,'alloy',6)
tube((.113,0,0),(.116,0,0),.014,'rubber',12)
for k in range(48):
    m = rot(k*tau/48)
    box(m@V((x,.119,0)),(.006,.011,.007),'gold',m)
    if k%8 == 0:
        for z in [-.026,.026]:
            tube(m@V((x,.045,0)),m@V((x,.098,z)),.007,'gold',8)
        tube(m@V((x,.05,0)),m@V((x+.01,.05,0)),.0065,'alloy',6)
    if k%2:
        tube(m@V((x-.004,.106,0)),m@V((x+.004,.106,0)),.004,'rib',9)
finish('RearSprocket',ao=.064)


def roller(m, center, shade):
    box(center,(.0125,.016,.008),'rib',m)
    for side in [-1,1]:
        box(center+V((side*.007,0,0)),(.0025,.016,.008),shade,m)
    point = center + m@V((0,.006,0))
    tube(point-V((.009,0,0)),point+V((.009,0,0)),.003,'alloy',7)


# Straight runs change length with the live suspension. A backing strip
# keeps the chain continuous when viewed at grazing incidence.
for i in range(36):
    roller(rot(0),V((0,-.016*(i+.5),0)),'copper' if i%2 else 'wire')
finish('RollerChain',ao=.021)
for i in range(26):
    m = rot(-(i-.5)*tau/48)
    roller(m@rot(tau/4),m@V((x,.122,0)),'copper' if i%2 else 'wire')
finish('ChainWrap',ao=.021)
tube((.077,.414,-.156),(.109,.414,-.156),.039,'wire',24)
tube((.104,.414,-.156),(.116,.414,-.156),.018,'alloy',6)
for i in range(9):
    pad=V((.098,.414,-.156))+rot(i*tau/16)@V((0,.04,0))
    roller(rot(i*tau/16+tau/4),pad,'copper')
# Filter housing, coolant vent hoses and skid plate bolts.
for sign in [-1,1]:
    for y in [.38,.416,.455,.511]:
        tube((.128*sign,y,.106),(.149*sign,y,.106),.0065,'alloy',6)
    pipe([(.061*sign,.61,.175),(.128*sign,.573,.169),(.14*sign,.463,.15),
          (.131*sign,.383,.015),(.092*sign,.393,-.069)],.009,'rubber',10)
    for y in [.557,.54,.523]:
        tube((.128*sign,y,.167),(.13*sign,y-.006,.166),.012,'wire',12)
finish('Countershaft',ao=.048)
target=Path(__file__).resolve().parents[1]/'assets/rides/running_gear.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,
                          export_animations=False,export_vertex_color='ACTIVE')
