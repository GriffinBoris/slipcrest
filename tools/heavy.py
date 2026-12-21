"""Original long-travel UTV, desert truck and auxiliary lighting.
Blender --background --factory-startup -P tools/heavy.py
Coordinates in metres, +X left, +Y up, +Z forward. Spring towers, pedals,
bucket seats and the steering column register to the anchors in rig.gd.
"""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from vehicle_mesh import (V, X, Y, Z, bpy, sin, cos, pi, tau, rot, tube, box,
                          pipe, shell, solid, section, finish, beam, muffler)

sides=(-1,1)
# Race numbers drawn in planar geometry, readable in both side elevations.
digits={
    '2':[(0,7),(0,8),(2,10),(6,10),(7,9),(7,6),(2.4,2.2),(7,2.2),
         (7,0),(0,0),(0,3),(4.6,6.8),(4.6,8),(2.4,8),(2.4,7)],
    '4':[(6.4,0),(4,0),(4,2),(0,2),(0,4),(2,10),(4.3,10),(2.3,4),
         (4,4),(4,6.8),(6.4,6.8),(6.4,4),(7.4,4),(7.4,2),(6.4,2)],
    '5':[(0,10),(7,10),(7,7.8),(2.3,7.8),(2.3,6.4),(5.9,6.4),(7,5.3),
         (7,1.3),(5.7,0),(1.2,0),(0,1.2),(0,3.3),(2.4,3.3),(2.4,2.2),
         (4.6,2.2),(4.6,4.4),(0,4.4)],
    '1':[(.3,8.1),(3.2,10),(5,10),(5,0),(2.5,0),(2.5,7.2),(.3,6.1)],
}
def number(text,at,right,up,h,thickness,col='cowl'):
    for i,digit in enumerate(text):
        pts=[]
        for x,y in digits[digit]:
            u=h*(x+8.15*i-7.3+(y-5)*.148)*.1
            v=h*(y-5)*.1
            pts.append(V(at)+right*u+up*v)
        solid(pts,thickness,col)

def side(s,x,points,col,depth=.006):
    solid([(s*x,y,z) for z,y in points],(-s*depth,0,0),col)

def visor(s,x,y,z):
    tube((x*s,y,z),((x+.14)*s,y+.041,z-.059),.014,'rib')
    pos=V(((x+.176)*s,y+.061,z-.063))
    m=rot(s*.28,'Y')
    box(pos,(.184,.111,.072),'rib',m)
    box(pos+m@(-.034*Z),(.162,.096,.011),'alloy',m)
    box(pos+m@(.034*Z),(.169,.043,.01),'wire',m)

def lightbar(y,z,n,pitch=.049):
    width=pitch*n
    box((0,y,z),(width+.038,.078,.083),'rib')
    for i in range(n):
        beam(pitch*(i-(n-1)*.5),y,z+.002,pitch*.466)
    for s in sides:
        x=s*(width*.5+.029)
        box((x,y-.025,z),(.018,.12,.065),'wire')
        tube((x,y,z),(x+.016*s,y,z),.016,'alloy',6)

def roller(y,z,facing):
    # Recovery loop, welded backing plate and fairlead.
    box((0,y,z-.073*facing),(.239,.122,.111),'rib')
    for s in sides:
        tube((-.112,y+s*.036,z-.014*facing),(.112,y+s*.036,z-.014*facing),.012,'alloy')
        tube((s*.102,y-.045,z),(s*.102,y+.045,z),.014,'alloy')
    pipe([(-.037,y,z-.02*facing),(-.029,y,z+.015*facing),(0,y-.018,z+.034*facing),
          (.029,y,z+.015*facing),(.037,y,z-.02*facing)],.012,'cherry')

def cabin(x0,y0,z0):
    # Steering wheel, analog dials and the driver are separate moving rig parts.
    def p(x,y,z):return V((x+x0,y+y0,z+z0))
    tube(p(0,.949,.232),p(0,.91,.511),.038,'wire')
    tube(p(0,.944,.261),p(0,.941,.308),.054,'alloy')
    box(p(0,.958,.539),(.479,.202,.209),'rib')
    for s in sides:
        x=x0*s
        box((x,y0+.552,z0-.087),(.442,.114,.408),'woven',rot(-.042))
        box((x,y0+.844,z0-.315),(.437,.651,.119),'woven',rot(-.119))
        box((x,y0+1.216,z0-.369),(.316,.216,.102),'rib',rot(-.124))
        for k in sides:
            xx=x+.114*k
            box((xx,y0+.42,z0+.524),(.105,.198,.04),'wire',rot(.29))
            for n in range(4):
                box((xx,y0+.458+n*.022,z0+.503+n*.006),(.079,.008,.01),'rubber',rot(.29))
            box((x+.214*k,y0+.591,z0-.073),(.063,.112,.44),'rib',rot(-.053))
            box((x+.203*k,y0+.861,z0-.234),(.069,.601,.185),'rib',rot(-.153))
            box((xx,y0+1.078,z0-.285),(.077,.048,.079),'rib')
            box((xx,y0+.853,z0-.229),(.057,.481,.032),'cherry',rot(-.117))
            box((xx,y0+.801,z0-.217),(.062,.062,.044),'alloy',rot(-.117))
            tube((xx,y0+.538,z0-.296),(xx,y0+.239,z0-.287),.025,'wire')
    box((0,y0+.595,z0+.101),(.176,.313,.598),'rib',rot(-.157))
    tube((0,y0+.702,z0+.113),(0,y0+.903,z0+.045),.016,'wire')
    pipe([(0,y0+.879,z0+.051),(0,y0+.935,z0+.039)],(.034,.029),'rib')
    # Dash shoulder stays low enough to read the dials from the helmet camera.
    box((0,y0+.898,z0+.61),(1.47,.294,.218),'rib')
    box((0,y0+.938,z0+.49),(.239,.191,.062),'wire',rot(.28))
    box((0,y0+.968,z0+.454),(.177,.085,.022),'ink',rot(.28))
    for k in range(5):
        box(((k-2)*.041,y0+.891,z0+.441),(.023,.028,.029),
            'cherry' if k==2 else 'alloy',rot(.28))
    for k in range(7):
        h=.016+.005*k
        box(((k-3)*.022,y0+.937+h*.5,z0+.422+h*.148),(.014,h,.003),
            'amber' if k>4 else 'lagoon',rot(.28))
    pipe([(-x0-.216,y0+.945,z0+.535),(-x0-.177,y0+.96,z0+.385),
          (-x0+.176,y0+.96,z0+.385),(-x0+.212,y0+.945,z0+.535)],.014,'wire')
    for t in (-1,1):
        tube((-x0+t*.128,y0+.96,z0+.385),(-x0+t*.034,y0+.96,z0+.385),.02,'rubber')

def suspension(s,x,y,z,inside,base,axle,span,paint):
    # Fixed gussets, damper reservoir, subframe and control-arm pivots.
    def p(x,y,z):return V((s*x,y,z))
    for k in sides:
        foot=p(inside,base,axle+span*k)
        tube(foot,p(x,y,z),.029,'wire')
        tube(foot-.042*Z,foot+.042*Z,.036,'alloy')
        tube(foot,p(inside,base+.195,axle),.023,'wire')
    tube(p(x,y,z-.093),p(x,y,z+.093),.046,paint)
    tube(p(x,y,z-.097),p(x,y,z+.097),.022,'alloy',6)
    tube(p(x,y,z),p(.249,y+.058,z-.042),.027,'wire')
    tube(p(x+.006,y-.223,z-.092),p(x+.008,y,z-.092),.038,'gold')
    for a in (.034,.184):
        tube(p(x+.006,y-a,z-.092),p(x+.008,y-a+.018,z-.092),.04,'rib')

def cooling(y,z,width,height):
    box((0,y,z),(width+.058,height+.068,.082),'rib')
    for k in range(16):
        box((0,y+(k-7.5)*height/16,z-.045),(width,.009,.013),'wire')
    for s in sides:
        tube((s*width*.47,y-height*.49,z-.057),(s*width*.47,y+height*.49,z-.057),.009,'alloy')
        x=s*width*.244
        r=min(width*.216,height*.409)
        tube((x,y,z-.044),(x,y,z-.062),r,'rib',36)
        for k in range(9):
            m=rot(k*tau/9,'Z')
            box(V((x,y,z-.065))+m@(Y*r*.5),(r*.237,r*.85,.018),'wire',m@rot(.328,'Z'))
        tube((x,y,z-.059),(x,y,z-.088),r*.21,'alloy',12)
        for k in range(5):
            h=(k-2)*r*.344
            span=(r*r-h*h)**.5
            tube((x-span,y+h,z-.081),(x+span,y+h,z-.081),.0036,'rib',6)

# Projectors on the smaller bikes. Filled lenses and trim replace decorative LEDs.
for s in sides:
    tube((s*.096,1.13,.462),(s*.118,1.178,.446),.012,'wire')
    beam(s*.118,1.178,.448,.035)
finish('MxLamps',ao=.06)
box((0,.983,-1.014),(.145,.044,.066),'rib',rot(.069))
for i in range(5):
    box(((i-2)*.024,.982,-1.049),(.021,.019,.008),'stop')
finish('MxTail',ao=.06)
lightbar(.831,1.008,9,.045)
for s in sides:
    for j in range(6):
        box((s*(.31+j*.02),.728,-.994),(.011,.05,.007),'stop')
finish('QuadLamps',ao=.06)

# Turbo UTV. Angular door skins and the open lattice over the high tail struts
# give the side-by-side a different profile from the low, single-seat rail.
cabin(.342,.23,0)
section([(-1.65,.542,.274,.058,0),(-1.256,.483,.352,.105,0),(-.675,.421,.593,.123,0),
         (.604,.402,.598,.095,0),(1.13,.444,.331,.116,0),(1.657,.551,.256,.052,0)],'rib')
section([(.45,1.032,.619,.188,0),(.692,1.084,.754,.18,0),(.781,1.108,.724,.153,0),
         (1.07,1.068,.488,.129,0),(1.385,.989,.45,.109,0),(1.608,.931,.418,.113,0),
         (1.626,.923,.398,.099,0)],'scarlet',.293)
section([(.719,1.225,.37,.061,0),(.875,1.226,.365,.065,0),(1.286,1.115,.269,.047,0),
         (1.577,1.028,.207,.037,0),(1.611,1.014,.166,.029,0)],'rib',.42)
for i in range(5):
    box((0,1.285-.022*i,.908+i*.082),(.354-i*.034,.035,.057),'wire',rot(.305))
# Roof visor, inset dark center and longitudinal ribs.
section([(-.625,1.759,.631,.022,0),(-.593,1.781,.665,.036,0),(-.354,1.799,.677,.032,0),
         (.225,1.782,.678,.031,0),(.339,1.759,.675,.024,0),(.396,1.735,.643,.016,0)],'scarlet',.218)
box((0,1.814,-.101),(.701,.034,.772),'rib',rot(.033))
lightbar(1.736,.391,20)
number('24',V((0,1.834,-.107)),-X,rot(.033)@Z,.324,Y*.003)
# Mesh grille, central badge and a winch protector.
box((0,.785,1.559),(.626,.308,.143),'rib',rot(.18))
for i in range(16):
    box(((i-7.5)*.032,.782,1.632),(.011,.214,.016),'wire',rot(.18))
box((0,.824,1.65),(.112,.112,.021),'alloy',rot(.785,'Z'))
box((0,.824,1.661),(.08,.08,.011),'rib',rot(.785,'Z'))
roller(.534,1.683,1)
roller(.49,-1.685,-1)
# Rear plenum, charge cooler, turbo shell and wastegate.
box((0,.929,-.506),(1.269,.883,.108),'rib')
section([(-1.422,.744,.32,.123,0),(-1.29,.759,.381,.218,0),
         (-.817,.886,.451,.327,0),(-.581,.891,.422,.344,0)],'wire')
cooling(1.154,-1.397,.731,.267)
for k in range(7):
    box((0,1.285,-.672-k*.09),(.798,.065,.053),'rib',rot(.547))
tube((0,.817,-1.316),(0,.817,-1.525),.122,'alloy',28)
tube((0,.817,-1.507),(0,.817,-1.552),.079,'copper',22)
pipe([(0,.817,-1.552),(.163,.812,-1.555),(.217,.769,-1.495),
      (.22,.693,-1.359),(.203,.693,-1.259)],.047,'wire')
for s in sides:
    def p(x,y,z):return (x*s,y,z)
    def arc(points,r=.03,col='scarlet'):
        pipe([p(*pt) for pt in points],r,col)
    suspension(s,.414,.966,1.214,.249,.433,1.27,.286,'scarlet')
    suspension(s,.468,1.093,-1.015,.249,.433,-1.22,.286,'scarlet')
    # A and B pillars, crash bows, diagonal load paths and rock sliders.
    arc([(.688,.413,.627),(.708,1.122,.636),(.609,1.674,.229),(.594,1.751,.153),
         (.588,1.773,-.403),(.609,1.699,-.47),(.705,1.146,-.501),(.684,.478,-.537)],.033)
    arc([(.606,1.692,-.468),(.623,1.435,-.816),(.534,1.265,-1.355),
         (.394,1.196,-1.516),(.273,.538,-1.582)],.036)
    arc([(.699,1.141,-.531),(.548,1.234,-1.363),(.471,1.104,-1.031),
         (.343,.468,-1.323)],.024,'wire')
    arc([(.609,1.681,-.473),(-.512,1.011,-.542)],.022,'wire')
    arc([(.219,.408,-1.436),(.641,.37,-.57),(.759,.398,-.426),
         (.769,.408,.448),(.612,.406,.684),(.237,.431,1.477)],.036,'wire')
    arc([(.408,.458,-1.497),(.733,1.137,-.544),(.735,1.096,.53),(.408,.815,1.431)],.032,'wire')
    arc([(.651,.54,-.581),(.813,.459,-.371),(.813,.46,.418),(.641,.522,.651)],.024)
    arc([(.358,.448,1.197),(.286,.567,1.637),(.382,.703,1.625),
         (.466,.878,1.476),(.431,1.035,.93)],.026,'wire')
    visor(s,.688,1.328,.484)
    # Recessed wheel brows and angular scalloped fenders, swept LED signature.
    for k in sides:
        z=1.231 if k>0 else -1.173
        y=1.12 if k>0 else 1.203
        paint='scarlet' if k>0 else 'rib'
        def f(x,h,v):return p(x,h+y,z+k*v)
        solid([f(.412,.013,-.516),f(.75,.018,-.517),f(.931,.023,-.263),
               f(.915,-.021,.146),f(.697,-.074,.314),f(.366,-.062,.292)],(0,-.078,.0),paint)
        solid([f(.742,.018,-.521),f(.963,.009,-.239),f(.941,-.043,.136),
               f(.894,-.066,.163),f(.885,-.028,-.241)],(0,-.069,0),'rib')
        solid([f(.452,.119,-.454),f(.711,.094,-.422),f(.858,.022,-.192),
               f(.614,-.018,.148),f(.381,-.042,.221)],(0,-.067,0),paint)
    solid([p(.259,.903,1.624),p(.298,1.042,1.614),p(.786,1.062,1.522),
           p(.702,.937,1.54),p(.445,.88,1.589)],(0,-.021,-.104),'rib')
    for i in range(4):
        beam(*p(.387+.077*i,.968+i*.009,1.566-.014*i),.037)
    arc([(.299,1.013,1.657),(.58,1.046,1.587),(.735,1.046,1.556),
         (.669,.95,1.574)],.012,'led')
    arc([(.369,.912,1.631),(.496,.91,1.603),(.661,.931,1.571)],.009,'alloy')
    arc([(.704,.761,.639),(.794,.942,.771),(.953,1.038,.977),
         (.935,1.006,1.363)],.019,'rib')
    arc([(.924,1.123,.986),(.934,1.099,1.357),(.763,1.052,1.534)],.018,'cowl')
    for i in range(4):
        box(p(.744+.035*i,1.128-.004*i,1.056+.058*i),(.073,.034,.023),'rib',rot(.229*s,'Y'))
    # A heel guard under the two footwells.
    side(s,.716,[(.465,.478),(.685,.407),(.79,.787),(.64,1.07)],'wire',.158)
    side(s,.724,[(.531,.492),(.664,.467),(.744,.802),(.661,.938)],'rib')
    for k in range(5):
        box(p(.729,.523+.061*k,.638+.012*k),(.019,.027,.096),'wire',rot(-.17))
    # Half-doors, air extractor, pull release and mirrored 24 racing livery.
    side(s,.739,[(-.561,.442),(-.603,1.173),(-.45,1.269),(.233,1.099),
                 (.635,1.17),(.69,.768),(.483,.447)],'rib',.088)
    side(s,.757,[(-.525,.671),(-.482,1.226),(.208,1.064),(.61,1.134),
                 (.636,.887),(.191,.657),(-.256,.486)],'scarlet',.028)
    side(s,.766,[(-.491,1.166),(.144,1.027),(-.142,.652),(-.501,.54)],'rib')
    side(s,.771,[(-.496,.548),(.49,.947),(.622,.945),(-.153,.573),(-.362,.509)],'cowl')
    for j in range(4):
        side(s,.768,[(.178+j*.079,.733+j*.036),(.21+j*.079,.646+j*.042),
                     (.254+j*.079,.667+j*.042),(.225+j*.079,.751+j*.036)],'wire')
    number('24',p(.776,.942,-.218),-s*Z,Y,.277,X*s*.004)
    box(p(.778,1.156,-.354),(.051,.047,.152),'wire',rot(.194))
    side(s,.714,[(-.949,1.218),(-.529,1.277),(-.535,.541),(-.711,.879)],'wire',.187)
    for j in range(6):
        box(p(.719,1.152-.046*j,-.707+j*.012),(.021,.021,.211-.021*j),'rib',rot(.19))
    muffler(p(.331,.647,-.991),p(.331,.711,-1.64),.078)
    arc([(.324,.538,-1.228),(.383,.556,-1.573),(.296,.491,-1.647),(0,.491,-1.647)],.027,'wire')
    arc([(.393,.771,-1.459),(.457,1.104,-1.511),(.529,1.201,-1.367)],.021,'wire')
    solid([p(.461,1.024,-1.552),p(.66,1.061,-1.525),p(.87,1.119,-1.403),
           p(.88,1.182,-1.429),p(.45,1.164,-1.523)],(0,-.042,.12),'rib')
    box(p(.528,1.117,-1.457),(.251,.105,.134),'rib',rot(.17*s,'Y'))
    arc([(.535,1.207,-1.406),(.937,1.159,-1.272),(.955,1.184,-.954),
         (.736,1.238,-.72)],.027,'scarlet')
    arc([(.928,1.13,-1.294),(.952,1.154,-.947),(.751,1.179,-.69)],.014,'cowl')
    for j in range(4):
        box(p(.711,1.158,-1.492+j*.155),(.142,.048,.043),'wire',rot(.21))
    arc([(.691,.81,-.856),(.713,.876,-.831),(.789,.999,-.753),
         (.951,1.128,-.934)],.023,'wire')
    for j in range(2):
        box(p(.512,1.104+j*.035,-1.538),(.219,.022,.026),'stop',rot(.17*s,'Y'))
    box(p(.503,1.29,-1.266),(.152,.054,.27),'scarlet',rot(-.223))
    arc([(.667,1.114,-.54),(.716,1.419,-.57),(.736,1.513,-.684)],.052,'rib')
    for j in range(3):
        box(p(.734,1.522+j*.019,-.719),(.138,.011,.102),'wire')
tube((-.585,1.724,-.438),(.585,1.724,-.438),.029,'wire')
tube((-.303,.674,1.653),(.303,.674,1.653),.027,'wire')
tube((-.444,.946,-1.547),(.444,.946,-1.547),.022,'scarlet')
finish('UTV',ao=.241)

# Open-bed Trophy Truck. Form the flared fenders from cross sections around
# each wheel well. The thin dark return ends in a trim lip with rivet heads.
def fender(s,front):
    anchor=1.53 if front else -1.60
    extent=.787 if front else .729
    # Nose and tail curve inward. The back of the front well and the front
    # of the rear well end at the outer corners of the cab.
    def contour(t):
        z=anchor+extent*t
        h=.551+.759*max(0.,1.-t*t)**.58
        upper=(1.386 if front else 1.366)-.08*t**2
        upper+=(-.123*max(0,t)**3 if front else -.086*max(0,-t)**3)
        outer=1.212-(.268 if (t<0)==front else .119)*t**4
        return z,h,upper,outer
    stations=[-cos(pi*i/24) for i in range(25)]
    skin=[]
    trim=[]
    for t in stations:
        z,h,top,w=contour(t)
        inner=.649 if front else .668
        def v(x,y):return (x*s,y,z)
        skin.append([v(inner,top-.072),v(inner,top-.014),v((w+inner)*.51,top+.012),
                     v(w-.131,top+.016),v(w-.061,top-.003),v(w-.022,top-.03),
                     v(w,h+.021),v(w-.026,h),v(w-.168,h),v(inner,h+.012)])
        trim.append([v(w-.136,h-.018),v(w-.019,h-.025),v(w+.011,h-.007),
                     v(w+.011,h+.018),v(w-.005,h+.023),v(w-.141,h+.021)])
    shell(skin,'cobalt')
    shell(trim,'rib')
    # Painted edge accents follow the cooling duct contour without decals.
    for band,col in [(.046,'amber'),(.091,'cowl')]:
        rings=[]
        for t in stations[3:-3]:
            z,h,top,w=contour(t)
            x=w-.117-band
            rings.append([(s*(x+u),top+v,z) for u,v in
                          [(-.018,.008),(-.018,.019),(.018,.019),(.018,.008)]])
        shell(rings,col)
    for i in range(11):
        z,h,top,w=contour(-cos(pi*(i+.5)/11))
        tube((w*s,h,z),((w+.018)*s,h,z),.009,'alloy',6)
    # Slotted heat extractor on the forward third of the crown.
    for i in range(5):
        z,h,top,w=contour((.176+.079*i)*(-1 if front else 1))
        box((s*.914,top+.021,z),(.248-.016*i,.029,.043),'rib',rot(.21))

cabin(.38,.375,.09)
section([(-2.228,.614,.426,.088,0),(-1.653,.52,.458,.103,0),(-.703,.477,.741,.127,0),
         (.71,.47,.762,.12,0),(1.145,.506,.444,.126,0),(2.006,.56,.405,.127,0),
         (2.23,.658,.435,.087,0)],'rib')
# Front and rear bulkheads. The window net, roof and roll cage remain visible
# from outside without a translucent windscreen or a screen-space decal pass.
section([(.687,1.019,.77,.302,0),(.798,1.021,.806,.334,0),(1.317,1.09,.729,.29,0),
         (1.921,1.084,.722,.247,0),(2.196,1.028,.763,.216,0),(2.283,1.009,.702,.196,0)],'cobalt',.294)
section([(.807,1.334,.514,.054,0),(.921,1.361,.563,.081,0),
         (1.314,1.403,.534,.073,0),(1.887,1.339,.478,.091,0),
         (2.163,1.252,.416,.055,0),(2.221,1.203,.372,.033,0)],'rib',.32)
section([(1.226,1.46,.29,.029,0),(1.479,1.43,.31,.07,0),(1.563,1.435,.31,.066,0)],'cobalt',.33)
box((0,1.464,1.564),(.54,.051,.018),'rib')
for j in range(6):
    box((0,1.41-j*.019,1.814+.055*j),(.526-.035*j,.036,.034),'wire',rot(.34))
# Two-tier, pill-shaped grille with comb stiffeners and inset polished frame.
section([(2.152,.96,.802,.22,0),(2.249,.949,.865,.243,0),
         (2.304,.951,.794,.221,0),(2.316,.956,.777,.192,0)],'rib',.316,32)
box((0,.95,2.318),(1.041,.357,.021),'wire')
box((0,.95,2.334),(.997,.308,.021),'rib')
for j in range(9):
    box((0,.824+.031*j,2.347),(.99,.007,.008),'wire')
for j in range(25):
    box(((j-12)*.038,.948,2.344),(.007,.288,.011),'wire')
# Offset trio of chevron bars in lieu of branding.
for j in range(3):
    box(((j-1)*.083,.953,2.359),(.049,.129,.023),'amber' if j==0 else 'alloy',rot(-.4,'Z'))
lightbar(.767,2.302,15,.052)
roller(.638,2.336,1)
roller(.561,-2.346,-1)
for end in sides:
    for level in [0,.141]:
        pipe([(-1.011,.597+level,2.064*end),(-.817,.607+level,2.217*end),
              (-.418,.592+level,2.287*end),(.418,.592+level,2.287*end),
              (.817,.607+level,2.217*end),(1.011,.597+level,2.064*end)],.034,'wire')
    for i in range(6):
        x=(i-2.5)*.279
        tube((x,.771,2.196*end),(x,.59,2.238*end),.036,'rib')
# Pressed roof crown, race number and roof light pods.
section([(-.737,1.923,.704,.043,0),(-.681,1.948,.752,.049,0),(-.589,1.959,.771,.049,0),
         (.197,1.954,.762,.051,0),(.281,1.931,.761,.053,0),(.358,1.893,.741,.037,0)],'cobalt',.24,32)
box((0,1.994,-.223),(.986,.034,.753),'rib')
number('51',V((0,2.013,-.201)),-X,Z,.573,Y*.004)
lightbar(1.932,.341,21,.057)
box((0,1.899,-.731),(1.395,.086,.063),'rib')
for x in [-.553,-.429,0,.429,.553]:
    box((x,1.901,-.766),(.093 if x else .258,.039,.024),'amber' if x else 'stop')
# Rear bulkhead, spare bed tray, fuel tank, exhaust collector and exposed
# rear cooling pack. Tire and beadlock are real copies of the selected tire.
box((0,.937,-.715),(1.768,.839,.146),'wire')
box((0,1.172,-.813),(1.3,.271,.14),'rib',rot(-.195))
cooling(1.354,-.958,.968,.328)
box((0,.833,-1.568),(1.152,.284,1.263),'rib')
box((0,.862,-2.05),(1.45,.276,.362),'alloy')
for i in range(5):
    box((0,.747+i*.05,-2.24),(1.297,.012,.019),'wire')
box((0,.941,-2.308),(.356,.162,.04),'cowl')
box((0,.984,-2.332),(.312,.036,.011),'amber')
for j in range(6):
    box(((j-2.5)*.046,.919,-2.333),(.027,.074,.006),'ink',rot(.147,'Z'))
tube((0,.991,-1.674),(0,1.478,-1.674),.043,'wire')
tube((0,1.453,-1.674),(0,1.498,-1.674),.086,'alloy',6)
for s in sides:
    def p(x,y,z):return (s*x,y,z)
    def arc(pts,r=.031,c='wire'):
        pipe([p(*pt) for pt in pts],r,c)
    suspension(s,.529,1.196,1.456,.343,.53,1.53,.322,'cobalt')
    suspension(s,.568,1.326,-1.383,.343,.53,-1.60,.322,'cobalt')
    fender(s,True)
    fender(s,False)
    # Black wheel liners keep the lower bonnet behind the arch.
    side(s,.781,[(.849,.692),(.955,1.047),(1.281,1.285),(1.566,1.33),
                 (1.86,1.248),(2.132,1.043),(2.254,.734)],'rib',.089)
    for n in range(11):
        a=.236+2.672*n/10
        h=.564+.691*sin(a)
        z=1.538+.677*cos(a)
        box(p(.789,h,z),(.039,.079,.019),'wire',rot(-a))
    # Secondary stays, lower sill impact tubes, seat protection and dampers.
    arc([(.328,.608,-2.223),(.376,.526,-1.691),(.741,.398,-.736),
         (.761,.398,.693),(.336,.527,1.603),(.338,.581,2.217)],.042)
    arc([(.643,.428,-.743),(.893,.407,-.572),(.915,.408,.594),(.637,.421,.719)],.039)
    arc([(.787,.54,.75),(.786,1.29,.763),(.686,1.834,.207),
         (.688,1.91,.135),(.674,1.923,-.598),(.726,1.507,-.674),(.796,.44,-.657)],.034)
    arc([(.697,1.807,-.646),(-.641,1.251,-.702)],.035)
    arc([(.782,1.204,.694),(.758,.479,-.654)],.031)
    arc([(.699,1.269,-.644),(.76,.521,.718)],.031)
    arc([(.768,.607,.71),(.828,1.276,.737),(.719,1.922,.243)],.046,'cobalt')
    arc([(.671,1.918,-.574),(.616,1.529,-1.109),(.572,1.324,-1.396),(.496,.97,-2.164)],.046,'cobalt')
    arc([(.439,1.266,-.858),(.426,1.126,-1.249),(.366,.896,-1.726)],.032)
    # Broad shaped door recess, trailing C pillar and continuous belt line.
    section([(-.891,.986,.094,.364,.829*s),(-.75,.939,.126,.417,.826*s),
             (-.44,.914,.106,.42,.796*s),(.486,.903,.111,.414,.796*s),
             (.737,.921,.119,.412,.816*s),(.832,.98,.098,.344,.815*s)],'cobalt',.212,20)
    side(s,.915,[(-.637,.486),(-.631,1.297),(.469,1.304),(.671,1.207),(.643,.494)],'rib',.071)
    side(s,.924,[(-.607,.525),(-.601,1.264),(.457,1.284),(.642,1.19),(.608,.533)],'cobalt',.016)
    side(s,.936,[(-.592,1.026),(-.34,1.269),(.476,1.276),(.093,.539),(-.605,.536)],'rib',.013)
    side(s,.941,[(-.596,.692),(.324,.761),(.549,1.237),(.637,1.188),
                 (.491,.65),(-.595,.57)],'cowl',.008)
    side(s,.947,[(-.596,.679),(.421,.72),(.558,1.209),(.583,1.194),
                 (.479,.689),(-.595,.596)],'amber')
    for j in range(3):
        side(s,.95,[(-.52+j*.151,.549),(-.459+j*.151,.7),
                    (-.421+j*.151,.702),(-.473+j*.151,.548)],'cobalt')
    number('51',p(.956,.992,-.111),-Z*s,Y,.413,X*s*.005)
    box(p(.937,1.221,-.458),(.062,.041,.176),'rib')
    box(p(.966,1.223,-.465),(.024,.022,.142),'alloy')
    side(s,.812,[(-.891,1.282),(-.721,1.902),(-.527,1.968),
                 (-.494,1.331)],'cobalt',.147)
    side(s,.821,[(-1.168,1.306),(-.714,1.851),(-.588,1.811),(-.618,1.313)],'rib')
    number('51',p(.832,1.471,-.813),-Z*s,Y,.202,X*s*.004)
    arc([(.899,1.27,.741),(.774,1.892,.225),(.723,1.936,.17),(.754,1.939,-.67)],.042,'cobalt')
    arc([(.861,1.299,.741),(.736,1.878,.197),(.712,1.882,-.661)],.021,'rib')
    visor(s,.825,1.413,.617)
    # Nylon window net and release tabs.
    for n in range(6):
        z=-.476+.139*n
        arc([(.845,1.299,z),(.737,1.866,z-.047)],.009,'woven')
    for n in range(4):
        h=.119*n
        arc([(.825-h*.179,1.411+h,-.531),(.825-h*.179,1.411+h,.307-.304*h)],.009,'woven')
    tube(p(.75,1.825,-.45),p(.75,1.839,.183),.013,'cherry')
    # Matching headlamp clusters, surrounding turn strip and tail housings.
    box(p(.788,.967,2.289),(.489,.312,.137),'rib',rot(s*.041,'Y'))
    for j in range(3):
        beam(*p(.642+.125*j,.985,2.308-.006*j),.056)
    arc([(.569,1.106,2.381),(.918,1.111,2.359),(.964,1.08,2.357),
         (.964,.911,2.357),(.911,.87,2.361),(.627,.868,2.379)],.012,'led')
    box(p(.993,.999,2.357),(.031,.151,.026),'amber')
    box(p(.852,.736,2.317),(.379,.104,.042),'rib',rot(.02*s,'Y'))
    for k in range(4):
        box(p(.857,.695+k*.024,2.341),(.323,.008,.014),'wire')
    arc([(.411,.567,2.307),(.892,.58,2.276),(1.034,.601,2.214)],.032,'wire')
    arc([(.914,1.164,2.303),(1.056,1.171,2.292),(1.102,1.131,2.232)],.014,'cowl')
    # Narrow contrasting pinstripe along the formed sill.
    arc([(.687,.483,-.76),(.94,.482,-.641),(.948,.477,.617),
         (.739,.48,.781)],.018,'cobalt')
    # Slotted airbox and ribbed skirt edge.
    side(s,.931,[(-.821,.532),(-.808,1.144),(-.661,1.217),(-.66,.498)],'rib',.037)
    for k in range(7):
        box(p(.931,.616+.074*k,-.743),(.023,.033,.118),'wire',rot(-.23))
    for k in range(5):
        box(p(.935,.456,-.472+.221*k),(.042,.068,.148),'wire')
    # Protective rear fender returns.
    arc([(.703,.564,-2.311),(1.04,.559,-2.311),(1.069,.579,-2.298)],.022,'rib')
    box(p(.852,.702,-2.316),(.326,.067,.031),'wire')
    for k in range(3):
        box(p(.774+.071*k,.702,-2.333),(.029,.045,.015),'rib',rot(.238,'Z'))
    box(p(.858,1.007,-2.249),(.349,.441,.139),'rib')
    for n in range(3):
        x=.752+.103*n
        box(p(x,1.057,-2.328),(.076,.261,.047),'stop',rot(.066*s,'Z'))
        box(p(x,.865,-2.333),(.074,.042,.039),'cowl')
    box(p(.953,1.255,-2.277),(.236,.059,.047),'amber')
    # Twin trailing exhausts, bypass plumbing, spare retention and skid braces.
    muffler(p(.529,.71,-1.448),p(.534,.816,-2.337),.093)
    arc([(.333,.484,-1.854),(.435,.579,-2.237),(.497,1.012,-2.238),
         (.575,1.227,-2.121),(.571,1.322,-1.386)],.028,'wire')
    arc([(.456,1.172,-2.196),(.187,1.483,-1.84),(0,1.481,-1.681)],.021,'amber')
    arc([(.472,1.096,-1.165),(.136,1.394,-1.535),(0,1.457,-1.68)],.021,'amber')
    for k in range(2):
        z=-1.67+.196*k
        tube(p(.573,1.055,z),p(.573,1.311,z),.057,'wire')
        tube(p(.573,1.298,z),p(.573,1.355,z),.061,'alloy',10)
    box(p(.582,1.201,-1.932),(.12,.113,.424),'cherry')
    for z in [-2.059,-1.835]:
        box(p(.583,1.215,z),(.127,.117,.031),'wire')
    # Quarter panel mud flaps and small rearward splash vents.
    box(p(.981,.511,-2.214),(.338,.375,.021),'woven',rot(.089))
    box(p(.981,.393,-2.24),(.278,.032,.016),'cowl',rot(.089))
tube((-.697,1.881,-.661),(.697,1.881,-.661),.031,'wire')
tube((-.481,1.167,-2.197),(.481,1.167,-2.197),.032,'wire')
tube((-.619,.596,-2.267),(.619,.596,-2.267),.031,'wire')
finish('Truck',ao=.243)

target=Path(__file__).resolve().parents[1] / 'assets/rides/heavy.glb'
bpy.ops.export_scene.gltf(filepath=str(target),export_format='GLB',export_yup=True,
                          export_animations=False,export_vertex_color='ACTIVE')
