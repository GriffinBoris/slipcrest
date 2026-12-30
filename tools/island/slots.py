"""Optional Painted Slots flood mask. Call write_slots(OUT, stone, far, wide, inland, u, v)
from the bake or run this file directly. slots.bin follows the 4 m survey grid:
u8 floor share /255, i8 downstream X and Z /127. Zero share is always dry.
"""
import numpy as np


def write_slots(out, stone, far, wide, inland, u, v):
    def smooth(t):
        t = np.clip(t, 0, 1)
        return t*t*(3-2*t)

    # Project downhill onto the joint along the slot. The gradient of the
    # distance field vanishes on the centreline, so use its neighbours too.
    def mean(a):
        return sum(np.roll(a, (j, i), (0, 1)) for j in (-1, 0, 1) for i in (-1, 0, 1)) / 9

    share = smooth((stone-.82)/.18) * smooth((wide+1-far)/5)
    z, x = np.gradient(far)
    uz, ux = np.gradient(u)
    vz, vx = np.gradient(v)
    first = mean((x*ux + z*uz)**2) > mean((x*vx + z*vz)**2)
    dx, dz = np.where(first, -uz, -vz), np.where(first, ux, vx)
    iz, ix = np.gradient(inland)
    scale = np.sign(-dx*ix - dz*iz) * (share > 0) / np.maximum(.01, np.hypot(dx, dz))
    data = np.dstack((255*share, 127*dx*scale, 127*dz*scale))
    out.mkdir(parents=True, exist_ok=True)
    np.rint(data).astype('u1').tofile(out / 'slots.bin')


if __name__ == '__main__':
    import shape
    write_slots(shape.HERE.parent.parent / 'assets' / 'island', shape.stone, shape.far,
                shape.wide, shape.inland, shape.u, shape.v)
