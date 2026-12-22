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
    # The long waves describe the basin floor. Local relief and distance
    # between brinks come from shorter, wind-aligned dunes on that floor.
    floor = 29 + 8*cos(2*u+v+1.4) + 6*sin(3*v-2*u+.7) + 3*cos(8*u-7*v)
    broad = wind_field(u,v,6,18,841)
    drift = wind_field(u,v,19,45,2821)
    ripple = wind_field(u,v,56,116,4384,18)
    mass = smooth(-1.1,1.2,broad + .34*drift)
    # An intermittent higher backbone, with smaller cross dunes in the lee.
    axis = (29*v-10*u)/tau + .115*broad + .042*drift
    spine = ridge(axis, .215 + .035*sin(7*u+v))
    h = floor + (5+34*mass)*spine + 2.3*broad
    # ~140 m pitch before local bending. Interference splits or joins
    # individual crests so they don't read as rows across a whole valley.
    wind = (112*v-39*u)/tau + .32*broad + .225*drift + .054*ripple
    cross = (85*v+64*u)/tau + .29*drift - .165*broad
    oblique = smooth(.30,1.66,drift-.46*broad)
    main = ridge(wind, .20+.043*sin(11*u+8*v))
    crossing = ridge(cross,.23)
    sheet = (1-oblique)*main + oblique*crossing
    height = (5.6 + 8.7*mass + 1.5*drift) * (1.-.35*spine)
    h += np.maximum(2.5,height)*sheet
    # Short, discontinuous shoulders and small hummocks in the troughs.
    pocket = smooth(-.2,1.08,ripple)*smooth(.16,.72,1-sheet)
    h += pocket*(1.1+2.6*mass)*ridge(2.7*wind+.21*ripple,.28)
    return h + .68*drift + .27*ripple


def shapes(h):
    # Intermittent free-standing crescent dunes. Smooth maximum with the underlying sheet.
    rng = np.random.default_rng(23560)
    for k in range(2450):
        i, j = rng.integers(0,N,size=2)
        rise = 6 + 28*rng.random()**2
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
        h[idx] += mask*np.maximum(0.,target-original-1.5)*smooth(1.5,5.,target-original)

def launch(x,z,h):
    # Four rounded starter lips and an open runout between low spurs.
    d = x+5*sin(z*.021)
    center = 18+.62*sin(x*.09)+.5*cos(z*.036)+.3*sin(z*.08+x*.026)
    for c,rise,span in [(-68,3,13),(42,1.8,11),(89,1.9,14),(146,2.4,17),(213,2.2,20)]:
        s = (z-c-.0017*x*x-1.25*sin(x*.099+c))/span
        roll = rise*np.exp(-np.where(s>0,1.38*s*s,1.13*s*s))*(.91+.09*cos(.076*x))
        center += roll*smooth(16,28,abs(z))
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
        (1,118,168,31,.17),(-1,116,310,24,.31),(1,174,502,44,.11),
        (-1,154,53,37,.42),(-1,104,705,42,.27),(1,55,947,51,.14)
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
    outer = 1-smooth(340,940,distance)
    h = h*(1-outer)+np.maximum(bed, h*smooth(110,495,distance))*outer
    inside = (1-smooth(25,84,abs(d)))*(1-smooth(294,490,abs(z-170)))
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

def secondary(h, trials=31200):
    """Isolated smaller crescents in open troughs, preserving the big brinks."""
    rng = np.random.default_rng(783734)
    # Avoid the formed jump lines and the park's western transition.
    starts = [(1130, 928), (-828, -1104), (-1990, 2106), (-5216, 7240), (44, 1148)]
    base = h.copy()
    count = 0
    for attempt in range(trials):
        i, j = rng.integers(0, N, size=2)
        x0, z0 = ((int(a) + N//2) % N - N//2 for a in (j, i))
        x0 *= STEP
        z0 *= STEP
        if (abs(x0) < 126 and abs(z0-165) < 580) or (abs(x0+4096) < 1080 and abs(z0) < 1080):
            continue
        if any(abs(x0-x) < 140 and abs(z0-z-120) < 335 for x,z in starts):
            continue
        # Reject sharp slopes, high points and recently placed neighbours.
        test = h[np.ix_((i+np.arange(-5,6,2)) % N, (j+np.arange(-5,6,2)) % N)]
        if np.ptp(test) > 8.6 or h[i,j] - test.mean() > .72 or h[i,j] > base[i,j]+.2:
            continue
        rise = rng.uniform(4.5, 11.8)
        half = rise * rng.uniform(3.4, 5.6)
        angle = rng.uniform(-.91, .34)
        r = int(np.ceil(max(half * 1.5, 6.8 * rise) / STEP))
        # Keep the original 26,200 candidates and their order, including
        # around the prepared road, Six Pack and jump approaches.
        if attempt >= 26200 and abs(x0) < 550 + r*STEP and abs(z0-225) < 640 + r*STEP:
            continue
        line = np.arange(-r, r+1)
        xy = np.ix_((i+line) % N, (j+line) % N)
        x, z = line[None,:]*STEP, line[:,None]*STEP
        t = (x*cos(angle)+z*sin(angle))/half
        tail = (z*cos(angle)-x*sin(angle))/rise - 1.52*t*t - .32*t
        ridge_line = 1 - np.abs(t)**1.74 - np.maximum(.455*tail, -.193*tail)
        # Carry part of the underlying slope into the new formation.
        # Use a C1 blend at the toe instead of a clipped pyramid.
        bed = base[xy]
        excess = rise*ridge_line + .58*(base[i,j]-bed)
        relief = np.maximum(0, excess) * smooth(0., 2.1, excess)
        relief *= 1-smooth(.81, 1.13, np.abs(t))
        relief *= 1-smooth(.74*r, r, np.maximum(abs(x),abs(z))/STEP)
        h[xy] = np.maximum(h[xy], bed + relief)
        count += 1
    # Limit only the new material. Do not shift existing jump geometry.
    unchanged = (h == base)
    limit_slopes(h)
    np.maximum(h,base,out=h)
    h[unchanged] = base[unchanged]
    print("Secondary crescents", count, "coverage above 30 cm", round(np.mean(h > base+.3)*100, 2), "%")


def transport(h):
    """Fixed wind seasons on the periodic 4 m bed, before light baking.

    Transfer a thin layer at each step. Flow accelerates over a stoss slope
    and separates behind a brink. Short hops stop in its wind shadow. Use
    paired fluxes so that each landing has an equal upwind debit.
    """
    a = ((np.arange(N,dtype="f")+N//2)%N-N//2)*STEP
    x,z = a[None,:],a[:,None]
    # Exclude prepared roads, start lines and the timing strip transitions.
    mask = smooth(52,150,np.maximum(abs(x),abs(z-162)-388))
    for px,pz,rx,rz in [(-214,-238,90,110),(338,370,93,90),(-484,540,62,268),
                        (-4096,0,1080,1060),(1130,928,55,205),(-828,-1104,55,205),
                        (-1990,2106,55,205),(-5216,7240,55,205),(44,1148,55,205)]:
        mask *= smooth(0,88,np.maximum(abs(x-px)-rx,abs(z-pz)-rz))
    # Lift existing brinks relative to a local basin floor. Extending the
    # same seeded crescent pass fills gaps without moving the old crests.
    # Smooth across the periodic boundary, then reapply the slope limit.
    floor = h.copy()
    for distance in (1, 2, 4, 8, 16):
        for axis in (0, 1):
            floor = (np.roll(floor,distance,axis) + 2*floor + np.roll(floor,-distance,axis)) * .25
    raised = h + np.float32(.05) * (h-floor)
    limit_slopes(raised)
    h += mask * (raised-h)
    before = h.copy()
    # Use broad, spatially varying fetch to interrupt long lines of brinks.
    supply = .67 + .18*sin(133*x*tau/SIZE+1.7*sin(56*z*tau/SIZE)) + .15*cos(119*z*tau/SIZE-76*x*tau/SIZE)
    for dx,dz in [(-1,3),(-1,2),(1,3),(-2,3),(-1,3),(-1,2),(1,3),(-1,3)]:
        def up(field, k=1):
            return np.roll(field,(k*dz,k*dx),(0,1))
        fetch = np.float32(STEP*np.hypot(dx,dz))
        rise = (h-up(h))/fetch
        shade = np.maximum(-rise, (up(h,3)-h)/(3*fetch))
        carry = supply * mask * (.096+.48*np.clip(rise,-.16,.49)) * (1-smooth(.035,.27,shade))
        # Long hops from higher exposed shoulders. Suppress transport both ways at a pad.
        fraction = .18+.54*smooth(.012,.35,rise)
        for k,part in [(1,1-fraction),(2,fraction)]:
            mass = carry * part * up(mask,-k)
            h += up(mass,k)-mass
        for axis in (0,1):
            d = h-np.roll(h,1,axis)
            slide = .41*(d-np.clip(d,-2.38,2.38))*mask*np.roll(mask,1,axis)
            h += np.roll(slide,-1,axis)-slide
    d = h-before
    error = d.mean(dtype=np.float64)
    assert abs(error)<1e-6 and np.isfinite(h).all()
    assert np.all(d[mask==0]==0)
    print("Wind transport, mean signed error",error,"m, changes",np.percentile(d,[0,5,50,95,100]))


def twilight(h):
    occ=h.copy()
    for i in range(10):
        k=1<<i
        np.maximum(occ,np.roll(occ,(-k,-k),(0,1))-np.float32(STEP*.162*k),out=occ)
    shade=np.clip((occ-h)*38,0,255)
    return shade.reshape(2048,2,2048,2).mean((1,3)).astype("u1")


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
    ground = np.rint((ground+128)*128)/128-128
    secondary(ground)
    # Start each wind season from the same stored 1/128 m survey.
    ground=np.rint((ground+128.)*128.)/128.-128.
    transport(ground)
    assert ground.min()>-128 and ground.max()<384
    slope=np.hypot(*np.gradient(ground,STEP))
    print('Height range',ground.min(),ground.max(),'slope',np.percentile(slope,[50,98,100]))
    quant = np.rint((ground+128)*128).astype('<u2')
    quant.tofile(OUT/'erg.bin')
    horizon(quant.astype('f')/128-128).tofile(OUT/'horizon.bin')
    twilight(quant.astype('f')/128-128).tofile(OUT/'twilight.bin')
