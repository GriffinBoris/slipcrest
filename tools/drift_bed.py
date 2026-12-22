"""Generate the independent, slower-moving layer under the sand ripples.

A periodic 67.91 m patch stores signed rise, two slopes, and loose material.
The game bends this patch with a second wind field in world coordinates.
"""
from pathlib import Path
import numpy as np

N = 512
AXIS = np.hypot(211.,117.)
STEP = 16384. / (N * AXIS)
DEST = Path(__file__).resolve().parents[1] / 'assets/sand/drifts.bin'


def build():
    rng = np.random.default_rng(61877039)
    x = np.fft.rfftfreq(N, STEP)[None, :]
    z = np.fft.fftfreq(N, STEP)[:, None]

    def blur(h, across, along, angle=0.):
        a = x*np.cos(angle) + z*np.sin(angle)
        b = z*np.cos(angle) - x*np.sin(angle)
        filt = np.exp(-2*np.pi**2*((a*across)**2 + (b*along)**2))
        return np.fft.irfft2(np.fft.rfft2(h)*filt)

    def material(across, along, angle):
        h = blur(rng.standard_normal((N, N)), across, along, angle)
        return (h-h.mean())/h.std()

    # No repeating wave train. Spurs and scallops start with isotropic
    # hollows of different ages, then get stretched by lateral transport.
    old = material(4.2, 4.7, -.53)
    basin = material(2.2, 1.45, .67)
    shelter = material(1.27, 2.86, .32)
    lenses = material(.79, .68, -.46)
    shallow = material(.37, .57, .92)
    depth = .66*basin + .37*old
    h = .048*np.tanh(depth)+.035*np.tanh(lenses*.91)+.012*np.tanh(shallow)
    soft = .5+.5*np.tanh(.91*shelter+.58*basin-.63*old+.26*lenses)
    mass = h.sum()
    for i in range(44):
        # Two wind episodes. The stoss erodes where the upstream surface
        # falls away. Previously deposited ridges shelter a dry lee pocket.
        side = 1 if i < 30 else -1
        upstream = np.roll(h, (3,side), (0,1))
        shade = np.maximum(upstream, np.roll(h,(10,2*side),(0,1))-.025)
        exposed = np.clip(1.-(shade-h)/.052, .04, 1.)
        flux = (.33+.67*soft)*exposed*np.clip(.00125+.042*(h-upstream),0,.0032)
        long = flux*np.clip(.36+.39*soft+.13*shallow,.01,.86)
        # All lift is put down elsewhere. Smooth the landing footprint.
        near = np.roll(flux-long,(3,side),(0,1))
        distant = np.roll(long,(8,3*side),(0,1))
        landed = near+distant
        h += .72*landed+.14*(np.roll(landed,1,1)+np.roll(landed,-1,1))-flux
    assert abs(h.sum()-mass) < 1e-7
    h = blur(h,.112,.134)
    h -= h.mean()
    dx = (np.roll(h,-1,1)-np.roll(h,1,1))/(2*STEP)
    dz = (np.roll(h,-1,0)-np.roll(h,1,0))/(2*STEP)
    loose = np.clip(.86*soft+.12+1.4*(h-blur(h,.86,1.8)),0.,1.)
    print('Elevation (mm)', np.percentile(1000*h,[0,5,50,95,100]))
    print('Slopes',np.percentile(np.hypot(dx,dz),[50,95,100]))
    assert np.abs(h).max()<.158 and np.hypot(dx,dz).max()<.32
    fields = np.stack([128+h/.00125,128+dx*396,128+dz*396,255*loose],axis=-1)
    return np.clip(np.rint(fields),0.,255.).astype('u1')


if __name__=='__main__':
    DEST.write_bytes(build().tobytes())
