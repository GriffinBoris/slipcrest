"""Build a continuous 6.144 km square of wind-carved sand, in metres."""
from pathlib import Path
import numpy as np

N = 3072
STEP = 2
SIZE = N * STEP
sin, cos = np.sin, np.cos
tau = np.pi * 2

def smooth(a, b, x):
    p = np.clip((x-a)/(b-a), 0, 1)
    return p*p*(3-2*p)

def dune(t):
    # Rounded upwind face and a sharper asymmetric brink.
    return (sin(t)+.30*sin(2*t-.65)+.091*sin(3*t-1.4)+.034*sin(4*t-2.2))

def heights(x,z):
    u,v = x*tau/SIZE,z*tau/SIZE
    w = u + .031*sin(7*v+2*u) + .009*sin(18*u-15*v) + .0019*cos(37*u+46*v)
    t = v + .046*sin(4*u-3*v) + .012*cos(13*u+15*v) + .0029*cos(47*u-7*v)
    big = 30*sin(3*w+4*t+1.7)+15*cos(6*w-5*t-2.3)
    band = smooth(-.7,.94,cos(2*v-4*u))
    # Long ergs, crosswind crescents and secondary wind rolls.
    h = big + (11+10*band)*dune(17*t-6*w + 1.65*sin(12*w+4*t)+1.6)
    h += (3.7+3.8*band)*dune(39*t+12*w+1.15*sin(29*w-7*t)+2.8)
    h += (1.6+.72*sin(18*w))*dune(83*t-41*w+1.08*sin(44*w+21*t))
    h += .66*sin(138*t-45*w+.8*cos(81*w-33*t))+.28*sin(244*t+101*w+.55*sin(190*w))
    # First ride: a sequence of broad kickers merging into the natural ergs.
    channel = x + 4*sin(z*.029)
    f = (1-smooth(28,125,abs(channel)))*(1-smooth(225,443,abs(z-100)))
    line = 18+.62*sin(x*.09)+.5*cos(z*.036) + .3*sin(z*.08+x*.026)
    for c,rise,span in [(-68,5,14),(42,3.7,10),(108,6.7,15),(208,12,24),(316,8,20)]:
        s = (z-c-.0017*x*x-1.25*sin(x*.099+c))/(span)
        line += rise*np.exp(-np.where(s>0,1.38*s*s,1.13*s*s))*(.91+.09*cos(.076*x))
    h = h*(1-f)+line*f
    return h

if __name__ == '__main__':
    axis = ((np.arange(N,dtype='f')+N/2)%N-N/2)*STEP
    field = np.empty((N,N),dtype='f')
    for i in range(0,N,96):
        field[i:i+96] = heights(axis[None,:],axis[i:i+96,None])
    # Sand cannot sustain cliffs: redistribute excess slope to neighbouring cells.
    for step in range(18):
        for dim in (0,1):
            delta = np.roll(field,1,axis=dim)-field
            transfer = (delta-np.clip(delta,-1.29,1.29))*.42
            field += transfer - np.roll(transfer,-1,axis=dim)
    print('Range',field.min(),field.max(),'slope',np.percentile(np.hypot(*np.gradient(field,2)),[50,98,100]))
    # Store unsigned normalized heights, with millimetre-scale resolution.
    np.rint((field+96)*320).astype('<u2').tofile(Path(__file__).resolve().parents[1]/'assets/sand/erg.bin')
