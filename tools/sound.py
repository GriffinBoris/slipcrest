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
