"""Original, non-looping one shots for the drivetrain, tires and burrowers."""
from pathlib import Path
import wave

import numpy as np

RATE = 44100
BANK = Path(__file__).resolve().parents[1] / "assets/audio"
rng = np.random.default_rng(7831)


def clock(length):
    return np.arange(int(RATE * length)) / RATE


def band(t, center, spread):
    f = np.fft.rfftfreq(len(t), 1 / RATE)
    w = np.exp(-((f - center) / spread) ** 2) * np.minimum(1., (f / 34.) ** 2)
    x = np.fft.irfft(np.fft.rfft(rng.standard_normal(len(t))) * w, len(t))
    return x / x.std()


def sweep(t, hz):
    return np.sin(np.cumsum(np.broadcast_to(hz, t.shape)) * (np.pi * 2 / RATE))


def env(t, rise, decay):
    return -np.expm1(-t / rise) * np.exp(-t / decay)


def write(name, x):
    t = np.arange(len(x)) / RATE
    x = np.tanh(x * .33) * np.clip(t * 1600., 0, 1) * np.clip((t[-1] - t) * 35., 0, 1)
    with wave.open(str(BANK / (name + ".wav")), "wb") as audio:
        audio.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        audio.writeframes((30800 * x).astype("<i2").tobytes())


def flecks(t, count, decay):
    y = np.zeros(len(t))
    for _ in range(count):
        j = rng.integers(0, len(t))
        x = t[:min(1300, len(t) - j)]
        freq = rng.uniform(480., 5800.)
        y[j:j+len(x)] += rng.uniform(.2, 1.) * np.exp(-x * decay) * sweep(x, freq)
    return y


# Two opposed metal strikes transmitted through a rubber-mounted gearbox.
t = clock(.27)
hit = (sweep(t, 242 - 120*t) + .45 * band(t, 1480, 520)) * env(t, .0008, .026)
write("dogbox", hit + .82 * np.roll(hit, 1270) + 1.8 * sweep(t, 81) * env(t, .009, .052))
t = clock(.6)
pop = (2.1 * sweep(t, 64 + 248 * np.exp(-96*t)) + .75 * band(t, 420, 570)) * env(t, .0015, .063)
write("overrun", pop - .36 * np.roll(pop, 4200) + .2 * np.roll(pop, 8300))
t = clock(.69)
write("bypass", (.89 * band(t, 1680, 1060) + .23 * sweep(t, 1620 - t*860)) *
      (.77 + .22*sweep(t, 22 - 25*t)) * env(t, .023, .153))
t = clock(.54)
write("scatter", (flecks(t, 510, 390.) + .32 * band(t, 980, 770)) * env(t, .017, .133))
t = clock(.43)
write("bark", (sweep(t, 108 + 76*t) + .51 * band(t, 430, 320) + .32 * band(t, 1600, 1070)) *
      env(t, .006, .093) * (.82 + .24 * sweep(t, 43 + t * 96)))

# Pressure building underground, rasp of the vibrating plates, falling sand.
t = clock(5.36)
drive = t / t[-1]
roll = band(t, 53, 16) + .61 * band(t, 109, 36) + .21 * band(t, 244, 137)
write("tremor", roll * (.5 + .5*drive) * (.71 + .28*sweep(t, 3.+drive*3.8)) *
      np.clip(t * 1.2, 0, 1) * np.clip((5.32-t)*2, 0, 1))
t = clock(2.73)
pitch = np.interp(t, [0,.18,.41,.91,1.39,1.92,2.7], [25,42,59,48,39,28,24])
pitch += .98 * sweep(t, 5.4) + 4. * band(t, 43, 15)
throat = sweep(t, pitch) + .64 * sweep(t, pitch*2.01) + .29 * sweep(t, pitch*3.98)
rasp = band(t, 356, 164) + .3 * band(t, 1040, 610)
call = (throat + .47 * rasp * (.9 + .7*sweep(t, pitch))) * env(t, .17, 1.11)
write("breach", call + .33*np.roll(call, 6100) + band(t, 76, 32)*env(t,.013,.26))
t = clock(2.35)
write("collapse", (1.9 * band(t, 61, 29) + .55 * band(t, 163, 85)) * env(t,.016,.34) +
      (.51 * band(t, 520, 450) + .16 * flecks(t, 3500, 260)) * env(t,.11,.58))

# Staggered wing beats. A few upward-slurred contact calls carry above
# the engine as the flock clears the ground.
t = clock(1.86)
flurry = np.zeros(len(t))
for bird in range(7):
    start = rng.uniform(.015, .37)
    for beat in range(6):
        j = int(start * RATE)
        x = t[:min(6200, len(t)-j)]
        wing = band(x, 395., 260.) + .65 * band(x, 2050., 1280.)
        flurry[j:j+len(x)] += wing * (.54-.058*beat) * env(x, .011, .039)
        start += rng.uniform(.148, .22)
for start, base in [(.23, 2110), (.44, 2570), (.91, 2140), (1.18, 2640)]:
    j = int(start * RATE)
    x = t[:9900]
    call = sweep(x, base + 540 * np.sin(21*x) + 35*sweep(x, 31))
    flurry[j:j+len(x)] += .27 * call * env(x, .037, .056)
write("wings", flurry)
