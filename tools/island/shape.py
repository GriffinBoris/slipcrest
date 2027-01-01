"""Shape Slipcrest Island on a 4 m grid: a breached volcano in the west, wet woods and a
river to the north, dunes and a long beach in the east, painted sandstone in the south.

World metres. x runs east and z runs south, as in the game. The formulas read more easily
with y north, so Y = 150 - z. Row j, column i lies at x = -4096 + 4i, z = -4096 + 4j."""
import pathlib
import numpy as np
from PIL import Image, ImageDraw
N, CELL, HALF = 2048, 4., 4096.
OY = 150.
HERE = pathlib.Path(__file__).parent
from concurrent.futures import ThreadPoolExecutor
from wind import C, P, enlarge, f, field, smooth, waves
axis = -HALF + CELL * np.arange(N)
X, Z = np.meshgrid(axis, axis); X = X.astype(np.float32); Y = (OY - Z).astype(np.float32)
def mix(a,b,t): return a+(b-a)*t
def bump(x,y,rx,ry=None,turn=0):
    ry=ry or rx; c,s=np.cos(turn),np.sin(turn); u=(X-x)*c+(Y-y)*s; v=-(X-x)*s+(Y-y)*c
    return np.exp(-(u/rx)**2-(v/ry)**2)
_grid={}
def noise(wave,seed,octaves=1,gain=.5,x=X,y=Y):
    out=np.zeros(x.shape,np.float32); amp=1.;total=0.
    for o in range(octaves):
        w=wave/2**o; rng=np.random.default_rng(seed*131+o); g=rng.standard_normal((256,256)).astype(np.float32)
        u=x/w+37.3*seed; v=y/w+11.7*seed; i=np.floor(u).astype(int); j=np.floor(v).astype(int); a=u-i; b=v-j
        a=a*a*a*(a*(a*6-15)+10); b=b*b*b*(b*(b*6-15)+10); i&=255; j&=255; k=(i+1)&255; l=(j+1)&255
        out+=amp*(((g[j,i]*(1-a)+g[j,k]*a)*(1-b))+((g[l,i]*(1-a)+g[l,k]*a)*b)); total+=amp*amp; amp*=gain
    return out/np.sqrt(total)
def dist(mask):
    m=np.ascontiguousarray(mask.astype(np.uint8)); out=np.empty((N,N),np.float32); C.distance(P(m),P(out),N); return out*CELL
def blur(a,metres):
    r=max(1,int(metres/CELL/2)); a=a.astype(np.float32)
    for _ in range(3):
        for ax in (0,1):
            p=np.pad(a,[(r+1,r) if k==ax else (0,0) for k in (0,1)],mode='edge'); c=np.cumsum(p,axis=ax,dtype=np.float64)
            a=((np.take(c,range(2*r+1,c.shape[ax]),axis=ax)-np.take(c,range(0,c.shape[ax]-2*r-1),axis=ax))/(2*r+1)).astype(np.float32)
    return a

COAST=[(-2.35,.95),(-2.05,1.45),(-1.65,1.93),(-1.2,2.1),(-.88,1.98),(-.66,1.62),(-.36,1.3),(-.02,1.26),(.3,1.5),(.48,1.92),(.9,2.18),(1.4,2.3),
 (1.9,2.44),(2.14,2.32),(2.02,2.0),(2.12,1.5),(2.3,.9),(2.4,.2),(2.36,-.5),(2.17,-1.15),(1.87,-1.7),(1.5,-1.98),(1.15,-1.93),(.88,-2.16),(.48,-2.3),
 (.16,-2.02),(-.2,-2.18),(-.6,-2.02),(-.85,-2.3),(-1.3,-2.2),(-1.55,-1.85),(-2.0,-1.75),(-2.3,-1.3),(-2.18,-.95),(-2.55,-.6),(-2.52,-.22),(-2.2,-.1),
 (-1.98,-.1),(-1.8,-.24),(-1.52,-.25),(-1.3,-.1),(-1.24,.1),(-1.36,.28),(-1.6,.33),(-1.82,.2),(-2.02,.1),(-2.24,.14),(-2.5,.25),(-2.6,.6)]
# The sea has laid a strip of sand in front of the old east coast since rain and rivers wore the land.
STRIP=COAST[:14]+[(2.02,2.0),(2.35,1.52),(2.76,.95),(2.98,.2),(2.94,-.55),(2.62,-1.25),(2.08,-1.75)]+COAST[21:]
def curve(p):
    p=np.array(p)*1000; out=[]
    for i in range(len(p)):
        a,b,c,d=p[i-1],p[i],p[(i+1)%len(p)],p[(i+2)%len(p)]
        for t in np.arange(0,1,.1): out.append(.5*((2*b)+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t**3))
    return np.array(out)
px=lambda q:[((x+HALF)/CELL,(OY-y+HALF)/CELL) for x,y in q]
hard=1-smooth(1400,2000,X)             # rock coasts are ragged, sand is smooth
def ashore(coast):                     # metres inland
    im=Image.new('L',(N,N)); ImageDraw.Draw(im).polygon(px(curve(coast)),fill=1); m=np.array(im)
    return blur(dist(m==0)-dist(m==1)+hard*(38*noise(330,3,3)+13*noise(80,4,2))+8*noise(700,5)*(1-hard),10)
sd=ashore(STRIP)
crater=(-1520.,30.)
R=np.hypot(X-crater[0],Y-crater[1]); A=np.arctan2(Y-crater[1],X-crater[0])
islet=(190-np.hypot((X-2560)/1.15,Y-2800)+26*noise(160,8,2))
land=np.maximum(sd,islet)

# How steep the shore is, by place.
beach=smooth(1500,1900,X)*smooth(-1900,-1600,Y)
cliffs=np.clip(smooth(-900,-1500,X)+smooth(-1500,-1850,Y)*smooth(1300,900,X)*smooth(-900,-500,X),0,1)*(1-beach)
flats=np.clip(bump(-150,1650,760,560)*1.3,0,1)
cove=smooth(.1,.9,noise(520,21,2))*.7   # pocket beaches between the headlands
cliffs*=1-cove*(R>650)

# The volcano: concave flanks, a sharp rim, a drowned floor open to the west.
gap=np.exp(-((np.arctan2(np.sin(A-np.pi),np.cos(A-np.pi)))/.36)**2)
rim=455+34*noise(420,31,2)
out=np.exp(-np.maximum(0,R-rim)/520.)*(1-smooth(1500,2050,R))
wall=np.clip(1-(rim-R)/215.,0,1); wall=wall**1.35
cone=np.where(R>rim,out,np.minimum(out,wall))*(372+34*np.sin(2*A+.6)+26*noise(500,32,2))*(1-.97*gap*smooth(1500,300,R))
hills=130*bump(-1150,1420,520,330,.5)+95*bump(-1750,1330,330)+118*bump(-650,-1010,250)+92*bump(-1150,-1430,330,250)+74*bump(-1880,-1160,240)+60*bump(-250,200,520,420)
for cx,cy,r,h in ((-650,-1010,60,38),(-1880,-1160,55,26)):   # small cones with pits
    hills-=h*np.exp(-(np.hypot(X-cx,Y-cy)/r)**2)
def along(points):
    seg=np.full((N,N),1e9,np.float32)
    for p,q in zip(np.array(points,float),np.array(points[1:],float)):
        w=q-p; k=np.clip(((X-p[0])*w[0]+(Y-p[1])*w[1])/(w@w),0,1); seg=np.minimum(seg,np.hypot(X-p[0]-k*w[0],Y-p[1]-k*w[1]))
    return seg
# the river that drains the wet side, with two feeders
RIVER=[(-880,300),(-760,430),(-640,470),(-560,640),(-400,760),(-330,930),(-190,1040),(-140,1250)]
FEED=[(-1050,900),(-820,860),(-640,820),(-480,720)]
way=np.minimum(along(RIVER),along(FEED)+25)
def rise(sd):
    inland=np.maximum(0,sd); base=(30*(1-np.exp(-inland/420.))+9*noise(900,41,3)*smooth(80,500,inland))*(1-.86*flats)
    raw=base+cone+hills*smooth(0,300,inland)*(1-.9*flats)
    raw+=smooth(30,200,raw)*(20*noise(330,42,5,.55))+smooth(10,60,inland)*(3.4*noise(120,43,4,.6))*(1-.8*flats)
    raw=raw-(raw*.55)*np.exp(-(way/130.)**2)*smooth(0,250,inland)
    # Sand coasts rise gently. In the west the mountains may start 190 m behind them.
    shore=mix(.045*inland+.13*np.maximum(0,inland-110)+.75*np.maximum(0,inland-190)*smooth(1200,500,X),mix(5,42,smooth(-900,-1500,X))+.8*inland,cliffs)
    raw=np.minimum(raw,np.maximum(0,shore)+1.2)
    return np.where(sd>0,np.maximum(raw,.25+.004*inland),-1).astype(np.float32)
inland,raw=np.maximum(0,sd),rise(sd)

# Dunes. The Blow takes the whole east, highest in its middle. Ash dunes lie on the lava plain.
# They grow while the mountains wear down, and leave the doors of the slots open.
stone=smooth(.12,.5,bump(90,-1610,840,470,-.05)*smooth(20,160,inland))
plain=smooth(1.35,.9,np.sqrt(((X-60)/620)**2+((Y+520)/260)**2)+.1*noise(300,83))
bed=smooth(60,480,X+230*noise(600,71,2)-260*bump(100,1500,420,500))*smooth(-1900,-1500,Y+90*noise(400,73,2))*(1-smooth(1750,2150,Y+90*noise(400,74,2)))
erg=bed*smooth(60,230+280*bump(2700,250,800,1500),inland)
ash=smooth(.42,.75,bump(-1420,-1120,520,330,.25)+.13*noise(260,75,2)); erg=np.maximum(erg*(1-stone)*(1-plain),ash)
lake=lambda x,y,rx,ry,t,seed:np.sqrt((((X-x)*np.cos(t)+(Y-y)*np.sin(t))/rx)**2+((-(X-x)*np.sin(t)+(Y-y)*np.cos(t))/ry)**2)+.13*noise(170,seed,2)
glass=lake(1130,760,250,150,.5,81)
def grow(x,z,n,great,sand,winds,stars,seed,**maps):
    at=slice(int((z+HALF)/CELL),int((z+HALF)/CELL)+n),slice(int((x+HALF)/CELL),int((x+HALF)/CELL)+n)
    out=np.zeros((2*N,2*N),np.float32); out[tuple(slice(2*k.start,2*k.stop) for k in at)]=field(great[at],sand[at],[(np.radians(way),power[at]) for way,power in winds],[s[at] for s in stars],seed,**{k:v[at] for k,v in maps.items()}); return out
# The trade wind blows from the north. A storm wind from the west rules the western sand and
# the sea breeze the dunes behind the beach. They swing from place to place, so crests curve and cross.
bend,wiggle=waves(1024,1,3,51,10),waves(1024,2,6,91,12); turned=lambda way,fan,a,b:way+fan*np.roll(bend,a,(0,1))+8*np.roll(wiggle,b,(0,1))
swing=np.zeros((N,N),np.float32); swing[512:1536,848:1872]=bend; stars=[np.exp(-((X-x)**2+(Y-y)**2)/r**2) for x,y,r in ((1190,-140,325),(1270,1440,310))]
meet=1-np.prod([1-s for s in stars],0); west=smooth(1150,450,X+200*swing)*smooth(1650,1050,Y); east=smooth(1350,1900,X+200*swing)
winds=(turned(-12,26,(0,0),(0,0)),np.maximum(1-.64*np.maximum(west,east),.8*meet)),(turned(110,18,(300,0),(0,200)),np.maximum(.8*meet,.12+.8*west)),(turned(-125,18,(0,500),(500,0)),np.maximum(.8*meet,.12+.8*east))
# In the south one great dune would run as straight as a wall: the wind has pushed parts of it on to the
# south, and it has two saddles to ride through. The one that would close off the beach is broken up.
shut=smooth(1000,700,inland)*smooth(0,-350,Y)*smooth(1250,1550,X)*smooth(1650,2050,X-.4*(Y+900)); ridge_=smooth(420,160,np.abs(Y+900))*smooth(750,1000,X)*smooth(2500,2150,X)*(1-shut)
push=95*shut*noise(430,87)+90*ridge_*smooth(-1.1,.4,noise(430,87)[int((1000+HALF)/CELL)]); low=(1-.62*shut*smooth(.1,.9,noise(400,88)+.7*noise(170,89)))*(1-.6*ridge_*(np.exp(-((X-1080)/110)**2)+np.exp(-((X-1880)/120)**2)))
# Middle dunes stand closer to the beach than the great ones. Some floors stay open, for speed and for landings.
doors=smooth(1.5,2.1,glass)*smooth(.2,.04,bump(90,-1610,840,470,-.05))*(1-np.clip(1.8*bump(1905,1945,120,120),0,1)); fill=(bed*(1-.3*bump(1500,-1290,480,170))*(1-stone)*(1-plain)*(1-ash)*doors*smooth(70,170,inland)*np.prod([1-np.clip(1.7*bump(x,y,a,b),0,1) for x,y,a,b in ((1250,-1090,190,90),(1950,580,130,170),(2420,330,170,110),(620,-250,120,150))],0)).astype(np.float32)
work=ThreadPoolExecutor(2)
gold=work.submit(grow,-704,-2048,1024,np.clip(.35+.95*bump(1450,-150,600,950),0,1),np.clip(erg-ash,0,1)*doors,winds,stars,8,fill=fill,push=push,low=low)
swing=waves(256,1,3,52,6); one=np.ones((N,N),np.float32)
black=work.submit(grow,-1936,760,256,.35*one,ash,((-20+25*swing,one),(100+25*np.roll(swing,90,0),.4*one)),(),4)

before=ashore(COAST); worn=rise(before)
rain=(.45+1.3*smooth(900,-200,X)*smooth(-900,700,Y)+.8*smooth(120,300,worn)).astype(np.float32)
soft=(5.5e-5*(1+.6*noise(300,51,2)+.25*noise(60,52,2)).clip(.1)*np.where(before>0,1,0)*(1-.75*smooth(rim+30,rim-40,R))*(1-beach*smooth(420,250,np.maximum(0,before)))).astype(np.float32).clip(3e-6)
h=np.ascontiguousarray(worn.copy()); soft=np.ascontiguousarray(soft); rain=np.ascontiguousarray(rain)
hold=np.ascontiguousarray(np.full((N,N),.95,np.float32))
for k in range(4):
    C.erode(P(h),P(soft),P(rain),N,f(CELL),f(620.),5,f(4.)); C.slump(P(h),P(hold),N,f(CELL),12)
h=np.where(sd>0,mix(h+raw-worn,blur(np.maximum(raw,.25),12),smooth(200,60,before)*smooth(0,8,sd-before)),h).astype(np.float32)
# Rock shows through where the ground is steep.
gy,gx=np.gradient(h,CELL); h=(h+smooth(.3,.8,np.hypot(gx,gy))*smooth(3,14,h)*1.1*noise(52,44,3,.55)).astype(np.float32)

# Painted sandstone: flat beds, stepped walls and slots along two joint sets.
top=88+20*noise(700,61,2)+16*bump(450,-1750,300)
u=X*.92+Y*.39+46*noise(300,62,2); v=-X*.39+Y*.92+46*noise(260,63,2)
def slots(w,every,seed):
    k=np.floor(w/every); jitter=np.random.default_rng(seed).uniform(-.33,.33,4096)[(k.astype(int)+2048)&4095]
    return np.abs(w-(k+.5+jitter)*every)
# Slot canyons: a sandy floor that drains to the sea, then steep walls. Their ledges
# are finer than this grid and come from the height function in the game.
far=np.minimum(slots(u,290,5),slots(v,350,6)+60*smooth(.4,-.4,noise(420,64))); wide=8+3.5*noise(90,65,2)
floor=5+.026*np.maximum(0,inland-60)+.8*noise(60,66,2); climb=np.clip((far-wide)/22.,0,1)
climb=.55*climb+.45*smooth(0,1,climb)
mesa=np.minimum(floor,top)+np.maximum(0,top-floor)*climb; mesa=np.minimum(mesa,1.25*inland*smooth(0,60,inland)+6)
h=mix(h,mesa,stone).astype(np.float32)

gold,black=gold.result(),black.result()
# What the dunes have finer than this grid goes on top at the end.
grain=gold+black; gold,black=gold[::2,::2],black[::2,::2]; grain-=enlarge(grain[::2,::2])
# Sand buries the gullies: only the broad lie of the land shows through it.
buried=smooth(0,.6,np.maximum(erg,smooth(0,5,gold+black))); ragged=1+.45*noise(70,76,2)
h=(mix(h,blur(h,150),buried)*(1-.55*erg)+erg*12*smooth(60,700,inland)+gold+black).astype(np.float32)
ash=np.maximum(ash,smooth(.3,3.5,black*ragged)); erg=np.maximum(np.maximum(erg,smooth(.3,3.5,gold*ragged))*(1-stone),ash)

# Lakes, a grass plain, and mud that the tide can cover.
def level(mask,height): 
    global h; h=mix(h,height,mask).astype(np.float32)
level(smooth(1.9,1.1,glass),24); h-=7*smooth(1.03,.2,glass)
reed=lake(-140,520,150,95,-.4,82); 
level(plain,31+1.5*noise(300,84,2))
# the old airstrip across it, west to east
strip=smooth(75,14,np.abs(Y+650))*smooth(-440,-352,X)*smooth(720,635,X)
row=h[int((OY+650+HALF)/CELL)]; level(strip,np.convolve(np.pad(row,60,'edge'),np.ones(121)/121,'valid').clip(30,32)[None,:])
salt=smooth(1.25,.85,np.sqrt((((X+1290)*.87+(Y+1800)*.5)/500)**2+((-(X+1290)*.5+(Y+1800)*.87)/255)**2)+.12*noise(210,86,2)); level(salt,2.6)
mud=smooth(.35,.8,flats)*smooth(-60,60,sd); camp=np.exp(-(np.hypot(X+60,Y-1190)/75)**4)
level(mud*(sd<650),np.minimum(.75,-.4+.0031*inland)+.3*noise(200,85,3)+1.5*camp)
hold=np.ascontiguousarray((.64+9*stone+.6*smooth(1100,700,R)*(1-erg)).astype(np.float32)); h=np.ascontiguousarray(h.astype(np.float32)); C.slump(P(h),P(hold),N,f(CELL),24)

# The black beach inside the crater, on its south and east side.
turned=np.degrees(np.arctan2(Y-crater[1],X-crater[0])); strand=smooth(-120,-95,turned)*smooth(30,5,turned)*smooth(520,420,R)
h=np.where(sd>0,mix(h,np.minimum(h,.6+.07*inland+1.5*np.maximum(0,inland-55)),strand),h)

# Below the tide: a shelf, the drowned crater, and a sandbar to the islet.
tip=np.maximum(0,islet)
isle=np.minimum(.55*tip,17+4*noise(120,91,2)); h=np.where(islet>0,isle,h)
sea=np.maximum(0,-land); depth=-(.022*sea+.00002*sea**2+smooth(0,120,sea)*2.5)*mix(1,1.9,cliffs)
pool=smooth(430,150,R); depth=np.minimum(depth,-np.minimum(34*pool,mix(.45*sea,.09*sea+.5*np.maximum(0,sea-45),strand))); depth=mix(depth,-60,smooth(3600,4040,np.maximum(np.abs(X),np.abs(Z))))
spit=np.array([[2010,2400],[2170,2480],[2330,2610],[2470,2720]],float); seg=np.full((N,N),1e9,np.float32)
for p,q in zip(spit,spit[1:]):
    w=q-p; k=np.clip(((X-p[0])*w[0]+(Y-p[1])*w[1])/(w@w),0,1); seg=np.minimum(seg,np.hypot(X-p[0]-k*w[0],Y-p[1]-k*w[1]))
bar=smooth(95,20,seg+20*noise(150,92)); depth=mix(depth,-.25+.35*noise(120,93),bar)
tide=smooth(760,120,np.hypot(X+120,(Y-1960)*1.0)); depth=mix(depth,-.5+.42*noise(160,94,3),tide*(land<0)*smooth(700,200,sea))
# stacks off the lava coast and the painted cliffs
rng=np.random.default_rng(9); stack=np.zeros((N,N),np.float32)
for cx,cy,n in ((-2690,-430,7),(-2300,-1540,6),(-2520,980,5),(620,-2460,6),(-1000,-2430,5)):
    for _ in range(n):
        x,y=cx+rng.normal()*110,cy+rng.normal()*95; r=rng.uniform(9,24); e=rng.uniform(12,38)
        stack=np.maximum(stack,e*np.clip(1.25-(np.hypot(X-x,Y-y)+4*noise(30,95))/r,0,1)**.35)
# Land and sea bed run on past each other a little and cross over along the coast itself,
# so cliffs do not follow the grid.
known=land>0; high=np.where(known,h,0)
for _ in range(3):
    near=lambda a:sum(np.roll(a,(j,i),(0,1)) for j in (-1,0,1) for i in (-1,0,1))
    count=near(known.astype(np.float32)); high=np.where(known,high,near(np.where(known,high,0))/np.maximum(count,1)); known=count>0
h=mix(mix(depth,stack,smooth(.5,3,stack)),high,smooth(-6,6,land)).astype(np.float32)
# Small streams have worn soft beds. Sand drinks them. They and the named tracks were laid once and stay
# where riders know them, whatever changes elsewhere. What is taken out of the file is laid anew.
LAID=HERE/'laid.paths'; laid=dict(np.load(LAID)) if LAID.exists() else {}
if 'wet' not in laid:
    area=np.empty((N,N),np.float32); fill=np.empty((N,N),np.float32); hh=np.ascontiguousarray(h); C.rivers(P(hh),P(rain),P(area),P(fill),N,f(CELL)); gy,gx=np.gradient(h,CELL)
    wet=smooth(1.0e5,6e5,area)*(h>.2)*smooth(.3,0,np.maximum(erg,beach*smooth(420,250,inland)))*(1-stone)*smooth(.015,.05,np.hypot(gx,gy))*(islet<=0)*(1-salt)
    laid.update(at=np.flatnonzero(wet),wet=wet[wet>0].astype(np.float32))
wet=np.zeros((N,N),np.float32); wet.flat[laid['at']]=laid['wet']; wet*=erg<.3
h-=1.3*np.minimum(1,3*blur(wet,20))*(R>600)*smooth(.2,1.5,h)
way=np.minimum(along(RIVER),along(FEED)+6)
