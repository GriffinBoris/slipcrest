"""Generate an elevation field in physical units for the tire and terrain solvers.

Run python3 tools/relief.py with NumPy. The packed bytes are elevation,
two horizontal derivatives and trough shelter. No lighting or colour is baked in.
"""
from pathlib import Path
import numpy as np

N = 1024
STEP = 1 / 32
OUT = Path(__file__).resolve().parents[1] / "assets/sand/relief.bin"


def field():
    rng = np.random.default_rng(155913)
    kx = np.fft.rfftfreq(N, STEP)[None, :]
    ky = np.fft.fftfreq(N, STEP)[:, None]

    def band(length, breadth, angle=0., spread=.42):
        """Narrower along the wind, varying crest directions and separations."""
        x = kx*np.cos(angle) + ky*np.sin(angle)
        y = ky*np.cos(angle) - kx*np.sin(angle)
        envelope = np.exp(-.5*((x*length)**2 + ((abs(y)*breadth-1)/spread)**2))
        fft = np.fft.rfft2(rng.normal(size=(N, N))) * envelope
        fft[0, 0] = 0
        surface = np.fft.irfft2(fft)
        return surface / surface.std()

    def remap(y, x):
        iy, ix = np.floor(y), np.floor(x)
        fy, fx = y-iy, x-ix
        iy, ix = iy.astype(int) % N, ix.astype(int) % N
        jy, jx = (iy+1) % N, (ix+1) % N
        def sample(s):
            left = s[iy, ix]*(1-fy) + s[jy, ix]*fy
            right = s[iy, jx]*(1-fy) + s[jy, jx]*fy
            return left*(1-fx) + right*fx
        return sample

    # Mounds interrupt the wind. Bend each short crest around the previous bed.
    mounds = .82*band(6.8, 5.2, .32) + .52*band(4.2, 3.1, -.63)
    channels = band(5.7, 2.2, -.28)
    y, x = np.mgrid[:N, :N]
    sweep = remap(y + (.144*mounds + .053*channels)/STEP,
                  x + .118*band(4.5, 3.8, .58)/STEP)
    wide = sweep(.8*band(4.1, 1.49, -.21) + .6*band(3.3, 1.86, .33))
    ridge = sweep(band(3.1, .68, .13, .21))
    cross = sweep(band(2.1, .48, -.49, .26))
    load = np.clip(.59+.28*channels+.22*mounds, 0, 1)
    comb = load*ridge + (1-load)*cross
    # Non-symmetric crests, with a broad stoss and a short lee slope.
    shifted = np.roll(comb, 3, 0)
    lip = np.tanh(comb*.85) + .43*np.tanh(shifted*1.57)*np.tanh(comb)
    pile = np.tanh(.77*wide) + .28*np.tanh(wide)**2
    exposure = np.clip(.83-.26*wide+.19*channels, .16, 1.16)
    bed = .050*np.tanh(.82*mounds) + .051*pile + .034*lip*exposure
    bed += .006*exposure*np.tanh(sweep(band(.79, .302, .25)))
    # A migrating wind shadow interrupts longer ridges. Erode the
    # stoss side and let grains accumulate in lee pockets. Short and
    # long hops share each upwind debit and conserve mean elevation.
    available = np.clip(.64+.36*channels-.18*mounds,.05,1.)
    for i in range(14):
        rear = np.roll(bed, 5, 0)
        shadow = np.clip((np.roll(bed,11,0)-bed-.014)/.073,0,1)
        flux = available*(1-shadow)*np.clip(.0018+.059*(bed-rear),0,.0046)
        long_hop = flux * np.clip(.34+1.9*(bed-rear)+.18*mounds,0,1)
        shear = 2 if i<9 else -3
        bed += np.roll(flux-long_hop,(3,shear),(0,1)) + np.roll(long_hop,(9,-1),(0,1))-flux
    bed -= bed.mean()
    # Relax steep faces to remove needle-like spikes along crest intersections.
    for _ in range(12):
        for axis in (0, 1):
            diff = bed - np.roll(bed, 1, axis)
            flux = .31*(diff - np.clip(diff, -.48*STEP, .48*STEP))
            bed += np.roll(flux, -1, axis) - flux
    return bed


def pack(bed):
    h = np.rint(bed/.00125)+128
    assert h.min() >= 0 and h.max() <= 255
    dx = (np.roll(bed, -1, 1)-np.roll(bed, 1, 1))/(2*STEP)
    dz = (np.roll(bed, -1, 0)-np.roll(bed, 1, 0))/(2*STEP)
    # Sky occlusion across the actual ridges, integrated in eight directions.
    hollow = np.zeros_like(bed)
    for i, j in [(0,1),(1,1),(1,0),(1,-1),(0,-1),(-1,-1),(-1,0),(-1,1)]:
        high = np.zeros_like(bed)
        for r in (3, 6, 10, 17, 27):
            rise = np.roll(bed, (i*r,j*r), (0,1))-bed
            high = np.maximum(high, rise/(r*STEP*np.hypot(i,j)))
        hollow += high/8
    print("Height in metres", np.percentile(bed, [0, 5, 50, 95, 100]))
    print("Gradient", np.percentile(np.hypot(dx, dz), [50, 95, 100]))
    print("Shelter", np.percentile(hollow, [5, 50, 95]))
    channels = np.stack([h, 128+224*dx, 128+224*dz, hollow*720], axis=-1)
    return np.rint(np.clip(channels, 0, 255)).astype('u1')


if __name__ == "__main__":
    pack(field()).tofile(OUT)
