"""Original synthesized city sounds. Loops are built on circular noise so they are seamless."""
import sys, os, subprocess, numpy as np, wave
OUT = sys.argv[1]; SR = 32000; rng = np.random.default_rng(11)
def noise(sec, lo, hi, tilt=0.0):
    n = int(sec*SR); f = np.fft.rfftfreq(n, 1/SR); m = 1/(1+(lo/np.maximum(f, 1))**4)/(1+(f/hi)**4)*np.maximum(f, 20)**(-tilt); x = np.fft.irfft((rng.normal(size=len(f))+1j*rng.normal(size=len(f)))*m, n); return x/np.abs(x).max()
def slow(sec, rate, depth):      # periodic random gain
    n = int(sec*SR); k = max(2, int(sec*rate)); p = rng.uniform(1-depth, 1, k); t = np.arange(n)/n*k; i = t.astype(int); u = t-i; u = u*u*(3-2*u); return p[i % k]*(1-u)+p[(i+1) % k]*u
def add(x, s, at, g=1.0): i = (np.arange(len(s))+int(at*SR)) % len(x); np.add.at(x, i, s*g)
def env(n, a, d): t = np.arange(n)/SR; return np.minimum(1, t/a)*np.exp(-np.maximum(0, t-a)/d)
def passby(sec, f0, hi=1500):
    n = int(sec*SR); t = np.linspace(-1, 1, n); g = np.exp(-(t*2.6)**2); dop = 1+.06*np.tanh(-t*5); ph = np.cumsum(f0*dop)/SR*2*np.pi; return g*(noise(sec, 90, hi, .35)*.8+.20*np.sin(ph)+.12*np.sin(2*ph+.6)+.06*np.sin(3*ph))
def horn(fs, sec):
    n = int(sec*SR); t = np.arange(n)/SR; x = sum(np.tanh(2.2*np.sin(2*np.pi*f*t)) for f in fs)/len(fs); e = np.minimum(1, t/.015)*np.minimum(1, (sec-t)/.05); y = x*e; k = np.exp(-np.arange(9000)/1800)*rng.normal(size=9000)*.02; k[0] = 1; return np.convolve(y, k)[:n+6000]
def save(k, x, g=.8, loop=True):
    x = x/np.abs(x).max()*g; w = f"{OUT}/{k}.wav"; f = wave.open(w, "wb"); f.setnchannels(1); f.setsampwidth(2); f.setframerate(SR); f.writeframes((x*32767).astype("<i2").tobytes()); f.close()
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", w, "-c:a", "libvorbis", "-q:a", "4", f"{OUT}/{k}.ogg"], check=True); os.remove(w)
    open(f"{OUT}/{k}.ogg.import", "w").write(f'[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n\n[deps]\n\nsource_file="res://assets/audio/{k}.ogg"\n\n[params]\n\nloop={"true" if loop else "false"}\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n')
x = noise(20, 40, 420, .55)*slow(20, .5, .35)+noise(20, 300, 1800, .6)*.18*slow(20, .8, .6); [add(x, passby(6, rng.uniform(55, 90), 700), rng.uniform(0, 20), .10) for _ in range(14)]; save("city_far", x)
x = noise(16, 70, 900, .5)*.35*slow(16, .7, .4); [add(x, passby(rng.uniform(3, 5), rng.uniform(60, 120), rng.uniform(900, 2600)), rng.uniform(0, 16), rng.uniform(.25, .7)) for _ in range(13)]; save("street", x)
x = noise(14, 200, 1500, .5)*.10
for _ in range(420):             # overlapping voiced syllables = crowd murmur
    d = rng.uniform(.09, .26); n = int(d*SR); t = np.arange(n)/SR; f0 = rng.choice([rng.uniform(95, 145), rng.uniform(170, 240)]); ph = 2*np.pi*f0*(t+rng.uniform(-.25, .25)*t*t); F = rng.uniform(350, 800), rng.uniform(1000, 2200); s = sum(np.sin(h*ph)*(np.exp(-((h*f0-F[0])/160)**2)+.5*np.exp(-((h*f0-F[1])/240)**2)+.03) for h in range(1, 14)); add(x, s*np.sin(np.pi*t/d)**1.5, rng.uniform(0, 14), rng.uniform(.03, .13))
save("crowd", x, .7)
save("wind", noise(14, 90, 520, .5)*slow(14, .6, .6)+noise(14, 500, 1600, .4)*.25*slow(14, .9, .8), .7)
x = noise(14, 200, 1400, .7)*.12; [add(x, noise(1.6, 250, 2200, .5)*env(int(1.6*SR), .35, .4), rng.uniform(0, 14), rng.uniform(.2, .6)) for _ in range(15)]; save("water", x, .7)
x = noise(16, 900, 4200, .2)*.07*slow(16, .6, .7)
for _ in range(34):
    b, r = rng.uniform(2300, 4700), rng.uniform(0, 16)
    for j in range(rng.integers(2, 7)): d = rng.uniform(.05, .13); t = np.arange(int(d*SR))/SR; add(x, np.sin(2*np.pi*(b*t+rng.uniform(-9000, 9000)*t*t))*np.sin(np.pi*t/d)**2, r+j*rng.uniform(.1, .17), rng.uniform(.06, .3))
save("park", x, .7)
x = noise(14, 60, 300, .4)*.3
for s0 in (1.0, 5.6, 9.8):
    for j in range(rng.integers(5, 9)): n = int(.35*SR); t = np.arange(n)/SR; add(x, (np.sin(2*np.pi*640*t)+.7*np.sin(2*np.pi*1710*t)+.5*np.sin(2*np.pi*2900*t)+rng.normal(size=n)*.5)*np.exp(-t/.05), s0+j*.36, .28)
n = int(2.6*SR); t = np.arange(n)/SR; add(x, np.sign(np.sin(2*np.pi*27*t))*noise(2.6, 300, 2600)*np.minimum(1, t/.1)*np.minimum(1, (2.6-t)/.1), 3.4, .4); t = np.arange(int(1.8*SR))/SR; [add(x, np.sin(2*np.pi*1250*t)*(np.sin(2*np.pi*t/.9*1) > 0), 12+.0, .08)]; save("construction", x)
x = np.zeros(8*SR)
for p, s in ((.53, 0), (.61, .2), (.5, .33)):
    k = round(8/p)
    for j in range(k): n = int(.12*SR); t = np.arange(n)/SR; add(x, (noise(.12, 150, 2600, .3)*np.exp(-t/.018)+.5*np.sin(2*np.pi*95*t)*np.exp(-t/.02)), s+j*8/k+rng.uniform(-.015, .015), rng.uniform(.3, .7))
save("steps", x, .6)
t = np.arange(6*SR)/SR; save("engine", sum(np.sin(2*np.pi*round(42*h*6)/6*t+h)*a for h, a in ((1, .5), (2, 1), (3, .5), (4, .6), (6, .3), (8, .15)))*.25+noise(6, 80, 1300, .4)*.8)
save("horn1", horn((415, 523), .42), .8, False); save("horn2", np.r_[horn((349, 440), .18), np.zeros(1500), horn((349, 440), .5)], .8, False)
n = int(10*SR); t = np.arange(n)/SR; f = 950+380*np.sin(2*np.pi*t/3.4-1.5); x = np.tanh(1.5*np.sin(2*np.pi*np.cumsum(f)/SR)); k = rng.normal(size=int(1.6*SR))*np.exp(-np.arange(int(1.6*SR))/(.5*SR)); N = n+len(k); wet = np.fft.irfft(np.fft.rfft(x, N)*np.fft.rfft(k, N), N)[:n]; fq = np.fft.rfftfreq(n, 1/SR); y = np.fft.irfft(np.fft.rfft(wet/np.abs(wet).max()+.25*x)/(1+(fq/1500)**4), n); save("siren", y*np.sin(np.pi*t/10)**.7, .6, False)
t = np.arange(int(4.2*SR))/SR; save("shiphorn", sum(np.sin(2*np.pi*98*h*t+.02*np.sin(2*np.pi*5*t))/h**.8 for h in range(1, 12))*np.minimum(1, t/.25)*np.exp(-np.maximum(0, t-2.6)/.5), .8, False)
t = np.arange(int(1.6*SR))/SR; save("busair", noise(1.6, 1200, 9000)*np.where(t < .9, np.exp(-t/.28), 0)+.15*np.sin(2*np.pi*880*t)*((t > 1.0) & (t < 1.3)), .6, False)
t = np.arange(8*SR)/SR; save("heli", noise(8, 50, 900, .3)*(.25+np.maximum(0, np.sin(2*np.pi*13*t))**6)+.2*np.sin(2*np.pi*26*t))
print({f: os.path.getsize(f"{OUT}/{f}")//1024 for f in sorted(os.listdir(OUT)) if f.endswith("ogg")})
