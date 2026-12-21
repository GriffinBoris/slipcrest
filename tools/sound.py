"""Build mono 44.1 kHz game loops from kyles' recording and deterministic synthesis."""
import numpy as np
import wave
from pathlib import Path
rate=44100
def save(key,w,loop=True,level=.16):
    w=w-np.mean(w)
    if loop:
        n=int(rate*.14)
        f=np.arange(n)*np.pi/2/n
        w[:n]=np.sin(f)*w[:n]+np.cos(f)*w[-n:]
        w=w[:-n]
    w=np.tanh(w*level/np.std(w))
    with wave.open("assets/audio/"+key+".wav","wb") as out:
        out.setparams((1,2,rate,0,'NONE','NONE'))
        out.writeframes((w*32000).astype("<i2").tobytes())
x=np.fromfile('build/onboard.dat','<f4')
for name,start,end in [('idle',2.45,6.12),('clutch',19.4,20.72),('roar',22.6,24.16)]:
    s=x[int(rate*start):int(rate*end)]
    f=np.fft.rfftfreq(len(s),1/rate)
    eq=1/(1+(f/7800)**3)*np.minimum(f/61,1)
    save(name,np.fft.irfft(np.fft.rfft(s)*eq),level=.184)
rng=np.random.default_rng(211)
def band(t,mid,wide):
    source=rng.normal(0,1,len(t))
    f=np.fft.rfftfreq(len(t),1/rate)
    w=np.fft.irfft(np.fft.rfft(source)*np.exp(-((f-mid)/wide)**2),n=len(t))
    return w/np.std(w)
t=np.arange(4*rate)/rate
save('wind',(band(t,330,270)+.73*band(t,132,110)+.25*band(t,1200,630))*(.82+.12*np.sin(5*t)+.05*np.sin(18*t)),level=.121)
save('scrub',(band(t,1100,870)*.59+.4*band(t,5900,2800)+band(t,480,310))*(.2+.78*rng.random(len(t))**3+.5*np.sin(122*t)**4),level=.135)
t=np.arange(int(.63*rate))/rate
save('land',np.minimum(t*450,1)*(np.exp(-15*t)*(2*band(t,99,81)+np.sin(2*np.pi*(124*t-66*t*t)))+np.exp(-8*t)*(band(t,710,380)*.51+.25*band(t,3600,1500))),False,.125)

# Layer a loop of exhaust impulses over the onboard sample. Nominal 5400 rpm.
# The different firing intervals, pipe damping and resonant bands survive pitch shifts.
for name, fires, center, decay, pattern in [
    ("single", 45, 155, 435, [1, .96]),
    ("flatfour", 180, 122, 295, [1, .55, .83, .53]),
    ("twin", 180, 427, 705, [1, .66])
]:
    t = np.arange(int(rate*2.14))/rate
    pulse = np.zeros(len(t))
    for i in range(int(fires*t[-1])):
        at = int((i+rng.uniform(.08,.129))*rate/fires)
        pulse[at] = rng.uniform(.8,1.18)*pattern[i % len(pattern)]
    # A pair of decaying pressure waves with a delayed exhaust reflection.
    k = np.arange(int(.095*rate))/rate
    shape = np.exp(-k*decay*.145)*np.sin(np.pi*2*center*k)
    shape += .25*np.exp(-k*decay*.30)*np.sin(np.pi*2*center*3.29*k)
    tone = np.fft.irfft(np.fft.rfft(pulse)*np.fft.rfft(shape,n=len(pulse)),n=len(pulse))
    tone -= np.roll(tone, int(.0028*rate))*.31
    tone += band(t, center, center*.8) * np.std(tone)*.22
    save(name,tone,level=.156)
