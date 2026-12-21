"""Slipcrest, 16.384 km square. Generate the height and directional horizon fields."""
from pathlib import Path
import numpy as np

N = 4096
STEP = 4
SIZE = N * STEP
sin, cos = np.sin, np.cos
tau = 2 * np.pi
OUT = Path(__file__).resolve().parents[1] / 'assets/sand'

def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)

def ridge(cycle, lee):
    # Long convex stoss, sharp brink and shorter slip face. Blend the foot into sand sheets.
    f = np.mod(cycle, 1.)
    face = np.where(f < lee, 1-f/lee, (f-lee)/(1-lee))
    return np.maximum(0,face)**1.33

def wind_field(u, v, low, high, seed, count=12):
    # Scatter power across a band of directions and wavelengths. Whole numbers
    # of cycles on each axis keep the field continuous at the outer seam.
    rng = np.random.default_rng(seed)
    values = np.zeros(np.broadcast_shapes(u.shape, v.shape), dtype='f')
    for theta, scale, bias in zip(
        rng.uniform(0, tau, count), rng.uniform(low, high, count), rng.uniform(0, tau, count)
    ):
        kx, kz = int(round(cos(theta)*scale)), int(round(sin(theta)*scale))
        values += cos(kx*u + kz*v + bias)
    return values * np.float32(np.sqrt(2/count))


def field(x, z):
    u, v = x*tau/SIZE, z*tau/SIZE
    floor = -24+25*cos(2*u+v+1.4)+14*sin(3*v-2*u+.7)+5*cos(8*u-7*v)
    # A lateral wind meander at three scales. All phases wrap in both directions.
    a = u+.042*sin(4*v-3*u)+.011*cos(11*u+9*v)+.0027*sin(21*u-29*v)
    b = v+.057*sin(3*u-2*v)+.014*cos(9*u+7*v)+.0047*sin(17*u-13*v)
    warp = .37*sin(9*a+3*b) + .085*sin(27*a-9*b)+.037*sin(57*a+33*b)
    phase = (12*b-4*a)/tau + warp
    ergs = smooth(-.86,.85,cos(3*a+2*b+.6)+.38*sin(7*u-4*v))
    primary = ridge(phase, .218+.052*cos(7*u+v))
    cross = ridge((8*a+6*b)/tau+.19*sin(5*b+2*a),.21)
    stars = smooth(-.42,.78,sin(2*b-4*a))
    h = floor + (74+98*ergs)*primary + (29+101*stars)*cross
    # Isolated dune trains and small climbing dunes in the swales.
    crests = (41*b-13*a)/tau + .34*sin(39*a+8*b)+.035*cos(102*a-21*b)
    h += (6+31*ergs)*(1.-.66*primary)*ridge(crests,.19)
    # Small crossing dunes only accumulate in isolated sheltered patches.
    # Keep broad slip faces free from the regular corrugation of a sine train.
    drift = wind_field(u,v,17,39,2821)
    ripple = wind_field(u,v,51,107,4384,18)
    pocket = smooth(-.22,1.61,drift)*smooth(.18,.86,1-primary)
    bank = (89*b+28*a)/tau + .23*drift + .09*ripple
    h += pocket*(4. + 5.*stars)*ridge(bank,.22)
    h += 1.22*drift + .49*ripple
    return h

def shapes(h):
    # Intermittent free-standing crescent dunes. Smooth maximum with the underlying sheet.
    rng = np.random.default_rng(23560)
    for k in range(1280):
        i, j = rng.integers(0,N,size=2)
        rise = rng.uniform(12,56)
        width = 3.35*rise
        reach = int(np.ceil(width*1.84/STEP))
        ix = np.arange(-reach,reach+1)
        idx = np.ix_((i+ix)%N,(j+ix)%N)
        x, z = ix[None,:]*STEP, ix[:,None]*STEP
        angle = rng.uniform(-.87,.24)
        t = (x*cos(angle)+z*sin(angle))/width
        l = (z*cos(angle)-x*sin(angle))/rise - t*t*2.28
        crest = np.maximum(0.,1.-np.abs(t)**1.8)
        dune = crest - np.maximum(.60*l,-.227*l)
        mask = 1-smooth(.76,1.47,np.abs(t))
        original = h[idx]
        target = h[i,j]+rise*dune
        h[idx] += mask*np.maximum(0.,target-original-3.)*smooth(2.,9.,target-original)

def launch(x,z,h):
    # A valley fork opens between two nearby high spurs. Four rolling jump approaches.
    d = x+5*sin(z*.021)
    center = 18+.62*sin(x*.09)+.5*cos(z*.036)+.3*sin(z*.08+x*.026)
    for c,rise,span in [(-68,5,14),(42,3.7,10),(108,6.7,15),(208,12,24),(316,8,20)]:
        s = (z-c-.0017*x*x-1.25*sin(x*.099+c))/span
        center += rise*np.exp(-np.where(s>0,1.38*s*s,1.13*s*s))*(.91+.09*cos(.076*x))
    distance = np.hypot(x,(z-114)*.88)
    if np.min(distance)>1240:
        return h
    u, v = x*tau/SIZE, z*tau/SIZE
    broad = wind_field(u,v,9,24,722,16)
    loose = wind_field(u,v,35,77,575,18)
    apron = 12+1.75*broad
    # Each shoulder turns and steepens at a different rate. A continuous
    # skirt joins the gently convex windward slope to its steeper lee face.
    for side, summit, y, tall, turn in [
        (1,247,311,105,.17),(-1,196,487,91,.31),(1,412,857,191,.11),
        (-1,397,131,128,.42),(-1,180,1040,159,.27),(1,58,1560,235,.14)
    ]:
        dz = (z-y)/tall
        axis = side*x-summit+tall*(turn*dz + .32*np.tanh(dz*2.1) - .086*dz*dz)
        axis += broad * 7.4 + loose * 1.1
        # Rounded heads taper into low horns, keeping the brinks legible.
        spread = np.maximum(-axis*.567,axis*.27)/tall
        flank = np.hypot(spread, .203*dz)
        fall = .62*flank+.38*(spread+.214*np.abs(dz))
        height = tall*np.maximum(0.,1.-fall)**1.22
        ridge = 12 + height + broad*1.75
        blend = np.maximum(0., 1.-np.abs(apron-ridge)/7.)
        apron = np.maximum(apron,ridge) + 1.75*blend*blend*smooth(1.,12.,height)
    bed = apron + .37*loose
    outer = 1-smooth(680,1240,distance)
    h = h*(1-outer)+np.maximum(bed, h*smooth(400,880,distance))*outer
    inside = (1-smooth(25,110,abs(d)))*(1-smooth(226,464,abs(z-100)))
    return h*(1-inside)+center*inside

def limit_slopes(h):
    # A periodic lower envelope of repose cones, then small local avalanches.
    # Long steps move the excess off steep mountain-sized faces in logarithmic passes.
    for step in (64,32,16,8,4,2,1):
        for direction in (1,-1):
            for dx,dz in [(1,0),(0,1),(1,-1),(1,1)]:
                k = step*direction
                neighbour = np.roll(h,(k*dz,k*dx),(0,1))
                np.minimum(h,neighbour+np.float32(.612*STEP*step*np.hypot(dx,dz)),out=h)
    for _ in range(3):
        for axis in [0,1]:
            dif = np.roll(h,1,axis=axis)-h
            transfer = .4*(dif-np.clip(dif,-2.38,2.38))
            h+=transfer-np.roll(transfer,-1,axis=axis)

def horizon(h):
    # A parallel sun from (1, 0.608, 1). Prefix maxima along the light ray
    # find the height of the highest intervening ridge. Near shadows use real geometry.
    occ = h.copy()
    for i in range(9):
        k=1<<i
        np.maximum(occ, np.roll(occ,(-k,-k),(0,1))-np.float32(STEP*.608*k),out=occ)
    return np.rint(np.clip((occ-h)*56,0,255)).astype('u1')

if __name__ == '__main__':
    axis = ((np.arange(N,dtype='f')+N//2)%N-N//2)*STEP
    ground = np.empty((N,N),dtype='f')
    for i in range(0,N,128):
        ground[i:i+128] = field(axis[None,:],axis[i:i+128,None])
    shapes(ground)
    for i in range(0,N,128):
        ground[i:i+128]=launch(axis[None,:],axis[i:i+128,None],ground[i:i+128])
    limit_slopes(ground)
    assert ground.min()>-128 and ground.max()<384
    slope=np.hypot(*np.gradient(ground,STEP))
    print('Height range',ground.min(),ground.max(),'slope',np.percentile(slope,[50,98,100]))
    quant = np.rint((ground+128)*128).astype('<u2')
    quant.tofile(OUT/'erg.bin')
    horizon(quant.astype('f')/128-128).tofile(OUT/'horizon.bin')
