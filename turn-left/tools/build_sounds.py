"""Звуки: нарезка CC0-записей Freesound (через набор FSD50K) + синтез недостающего -> audio/sfx, audio/loop, audio/music
usage: build_sounds.py FSD_WAV_DIR"""
import sys, os, subprocess, numpy as np, soundfile as sf
from scipy import signal as sg
SRC = sys.argv[1]; ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); SR = 44100; R = np.random.default_rng(7); USED = set()
def src(i, a=0, b=None, pitch=1.0, lp=0, hp=0):
    USED.add(str(i)); x, r = sf.read(f"{SRC}/{i}.wav"); x = x if x.ndim == 1 else x.mean(1); x = x[int(a * r):int(b * r) if b else None]
    if pitch != 1: n = int(len(x) / pitch); x = np.interp(np.linspace(0, len(x) - 1, n), np.arange(len(x)), x)
    return filt(x, lp, hp)
def filt(x, lp=0, hp=0, o=2):
    if lp: x = sg.sosfilt(sg.butter(o, lp, "low", fs=SR, output="sos"), x)
    if hp: x = sg.sosfilt(sg.butter(o, hp, "high", fs=SR, output="sos"), x)
    return x
def bp(x, a, b, o=2): return sg.sosfilt(sg.butter(o, [a, b], "band", fs=SR, output="sos"), x)
def noise(t): return R.standard_normal(int(t * SR))
def brown(t): x = sg.lfilter([1], [1, -.996], noise(t)); return x / np.abs(x).max()
def T(t): return np.arange(int(t * SR)) / SR
def slow(t, hz, lo=0, hi=1):
    n = max(4, int(t * hz) + 3); p = R.random(n); p[-2:] = p[:2]; k = np.linspace(0, n - 2, int(t * SR)); i = k.astype(int); f = k - i; f = f * f * (3 - 2 * f); return lo + (hi - lo) * (p[i] * (1 - f) + p[i + 1] * f)
def fade(x, a=.004, b=.03):
    x = x.copy(); n, m = max(1, min(len(x) // 2, int(a * SR))), max(1, min(len(x) // 2, int(b * SR))); w = np.linspace(0, 1, n); v = np.linspace(1, 0, m)
    x[:n] *= w if x.ndim == 1 else w[:, None]; x[-m:] *= v if x.ndim == 1 else v[:, None]; return x
def loop(x, cf=.4):
    n = int(cf * SR); n = min(n, len(x) // 3); w = np.sqrt(np.linspace(0, 1, n)); w2 = np.sqrt(np.linspace(1, 0, n))
    if x.ndim > 1: w, w2 = w[:, None], w2[:, None]
    y = x[n:].copy(); y[-n:] = y[-n:] * w2 + x[:n] * w; return y
def tile(x, t, cf=.3): 
    y = x
    n = int(min(cf, len(x) / SR / 3) * SR)
    while len(y) < t * SR: y = np.concatenate([y[:-n], y[-n:] * np.sqrt(np.linspace(1, 0, n)) + x[:n] * np.sqrt(np.linspace(0, 1, n)), x[n:]])
    return y[:int(t * SR)]
def put(buf, x, t, g=1.0):
    i = int(t * SR); n = min(len(x), len(buf) - i)
    if n > 0: buf[i:i + n] += x[:n] * g
def nz(x, pk): return x * pk / max(1e-9, np.abs(x).max())
def rn(x, r):  x = x * r / max(1e-9, np.sqrt((x ** 2).mean())); return np.tanh(x * 1.1) / 1.1
def rev(x, t=2.0, wet=.3, lp=3500, pre=.02):
    ir = noise(t) * np.exp(-T(t) * 6.9 / t); ir = filt(ir, lp); ir /= np.sqrt((ir ** 2).sum()); y = sg.fftconvolve(x, ir); o = np.zeros(len(y) + int(pre * SR)); o[int(pre * SR):] = y * wet; o[:len(x)] += x; return o
def save(name, x, d="sfx", q=4):
    p = f"{ROOT}/audio/{d}/{name}.ogg"; os.makedirs(os.path.dirname(p), exist_ok=True); x = np.clip(x, -1, 1).astype(np.float32); ch = 1 if x.ndim == 1 else x.shape[1]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(ch), "-i", "-", "-c:a", "libvorbis", "-q:a", str(q), p], input=x.tobytes(), check=True)
def hits(x, n, gap=.25, pre=.02, ln=.4, th=.25):
    e = np.convolve(np.abs(x), np.ones(300) / 300, "same"); o = []; last = -1e9
    for i in np.where(e > e.max() * th)[0]:
        if i - last > gap * SR: o.append(i)
        last = i if i - last > gap * SR else last
    o = sorted(o, key=lambda i: -e[i:i + 2000].max())[:n]; return [fade(x[max(0, i - int(pre * SR)):i + int(ln * SR)], .003, .12) for i in sorted(o)]
def multi(name, parts, pk=.6):
    for i, x in enumerate(parts): save(f"{name}_{i+1}", nz(x, pk))
    print(name, len(parts))
st = lambda a, b: np.stack([a[:min(len(a), len(b))], b[:min(len(a), len(b))]], 1)

# --- шаги, лес ---
multi("step_dirt", (hits(src(421791, hp=60), 5, .5, .06, .42) + hits(src(422745), 1, .4, .05, .4) + hits(src(422739), 1, .5, .05, .45) + hits(src(335176), 1, .4, .05, .4))[:8], .5)
multi("step_gravel", hits(src(401346, hp=50), 6, .3, .02, .3), .5)
multi("step_wood", hits(src(168258), 6, .4, .02, .4) + hits(src(119914), 2, .4, .02, .4), .55)
multi("step_heavy", [nz(x, .6) + filt(np.pad(nz(filt(noise(.12) * np.exp(-T(.12) * 40), 120), .7), (int(.02 * SR), 0))[:len(x)], 0) if False else nz(x, .7) for x in [src(275252, hp=30)[int(a * SR):int((a + .5) * SR)] for a in ()] or hits(src(275252), 5, .35, .03, .45)], .7)
multi("twig", hits(src(164472), 1, .3, .03, .4) + hits(src(82802), 1, .5, .08, .5) + hits(src(319231), 1, .5, .1, .4) + hits(src(319230), 1, .5, .1, .4) + hits(src(354102), 1, .5, .1, .4) + hits(src(322415), 1, 1, .02, .9), .7)
multi("branch_big", [fade(src(354099, .2, 1.4)), fade(src(354095, .1, 1.0)), fade(src(354099, .2, 1.9, .72))], .85)
multi("rustle", [fade(src(421791, a, a + 1.1, hp=200), .08, .3) for a in (3.6, 4.6, 5.8)] + [fade(src(390849, 4.2, 5.9, hp=250), .1, .3)], .4)
save("owl", nz(rev(fade(src(398734), .1, .3), 2.5, .5, 2500), .4)); save("owl_far", nz(rev(fade(src(429185, 5.5, 8.5, lp=3000), .3, .5), 3, .9, 1800), .25)); save("wolf", nz(rev(fade(src(398430), .05, .3), 3.5, .8, 2200), .4)); save("crow", nz(rev(fade(src(391841, 3, 6.4), .05, .5), 2.5, .6, 3000), .35))
# --- машина ---
save("car_door_open", nz(fade(src(387983, .75, 1.75)), .6)); save("car_door_close", nz(fade(src(387983, 2.55, 3.3)), .85)); save("car_door_close_2", nz(fade(src(173009, .3)), .85)); save("car_door_muffled", nz(fade(src(50698, .2)), .7))
save("engine_start", rn(fade(src(401554), .02, .4), .16)); crank = src(410140, 2.0, 3.0); f = np.zeros(int(2.4 * SR)); [put(f, fade(src(401554, .1, .62), .01, .1), t, 1.) for t in (0, .55, 1.1, 1.6)]; save("engine_fail", rn(fade(f, .01, .2), .14)); save("truck_start", rn(fade(src(405062, 3.5, 9.5), .1, .6), .2))
save("car_drive", rn(loop(tile(src(401547), 8)), .16), "loop"); save("car_idle", rn(loop(tile(src(401550), 6)), .13), "loop"); save("car_idle_out", rn(loop(tile(src(401552), 6)), .15), "loop"); save("truck_drive", rn(loop(tile(src(389712, .3, 4.3), 8)), .18), "loop"); save("truck_idle", rn(loop(tile(src(433866, .3, 2.3), 6)), .15), "loop")
save("tires_gravel", rn(loop(tile(src(97605, 2, 22, lp=5200, hp=60), 18)), .13), "loop"); t = 12; save("tires_asphalt", rn(loop(filt(brown(t), 900, 50) * .7 + bp(noise(t), 300, 1600) * .05 * slow(t, 1, .7, 1)), .12), "loop")
def click(f0, d, g): t = T(.05); return g * (np.sin(2 * np.pi * f0 * t) * np.exp(-t * d) + .5 * bp(noise(.05), 1800, 5200) * np.exp(-t * 260))
save("blinker_on", nz(np.pad(click(1250, 190, 1), (0, 900)), .35)); save("blinker_off", nz(np.pad(click(860, 170, 1), (0, 900)), .28))
save("skid", rn(fade(src(426021, .15, 1.35), .05, .1), .22)); t = 3.0; sk = bp(noise(t), 700, 3800) * .2 + sum(np.sin(2 * np.pi * np.cumsum(f * (1 + .04 * slow(t, 9, -1, 1))) / SR) * a for f, a in ((890, .3), (1370, .22), (2240, .1))) * slow(t, 7, .4, 1); save("skid_long", rn(fade(sk * 1. + tile(src(426021, .3, 1.25), t) * 1.4, .15, .4), .2))
# --- авария: удары, кузов, стекло, скрежет, тишина ---
c = np.zeros(int(6.5 * SR)); sub = np.sin(2 * np.pi * np.cumsum(np.linspace(95, 28, int(1.2 * SR))) / SR) * np.exp(-T(1.2) * 3.2)
for at, g in ((0, 1.), (.75, .75), (1.5, .55)): put(c, sub, at, g); put(c, nz(src(420356), 1), at, g * .9); put(c, nz(src(430977, 0, 4), 1), at, g * .6)
put(c, nz(src(426021, 1.4), 1), .02, .9); put(c, nz(src(48980), 1), .1, .8); put(c, nz(src(414848), 1), .8, .8)
for i, at in ((203368, .06), (203372, .22), (203374, .7), (273647, 1.55), (203372, 1.7)): put(c, nz(src(i), 1), at, .6)
put(c, nz(src(392055, 4.5, 7.2, .7), 1), 1.0, .5); put(c, nz(src(245581, 2.2, 5.5), 1), .35, .35); save("crash", np.tanh(fade(c, .001, .6) * 1.3) * .97, q=6)
multi("glass", [fade(src(i)) for i in (203368, 203372, 203374, 273647)], .7); multi("metal_hit", hits(src(340496), 5, .4, .01, .55) + [fade(src(414848))], .75); multi("metal_scrape", [fade(src(392055, 4.5, 6.5), .1, .3), fade(src(391752, 2.9, 4.6), .1, .3)], .4)
# --- ткань, молния, инструменты ---
multi("cloth", [fade(src(381656, a, a + .9, hp=120), .05, .2) for a in (2.3, 9.8, 17.0, 20.3)], .4); save("zipper", nz(fade(src(388478, .2, 1.6), .03, .1), .5)); save("zipper_2", nz(fade(src(393454, .1, 1.9), .03, .2), .45)); save("tent_tear", nz(fade(src(378297, .3, 1.2), .02, .1), .7)); save("tent_tear_2", nz(fade(src(221678, .4, 2.6), .02, .2), .7))
multi("hammer", hits(src(420054), 4, .25, .01, .3), .6); save("flashlight", nz(fade(src(414763)), .5)); save("whoosh", nz(fade(src(389690, .35)), .5)); multi("thud", [fade(src(332668))] + hits(src(400188), 3, .5, .02, .5), .8); multi("wood_pickup", hits(src(354099), 2, .4, .02, .3), .4)
save("door_creak", nz(rev(fade(src(390124), .05, .2), .9, .25), .45)); save("door_creak_2", nz(rev(fade(src(398746, .2, 4.2), .05, .6), 1., .25), .4)); save("door_open", nz(rev(fade(src(402464, 1.2, 3.8), .05, .4), .9, .3), .5)); save("door_slam", nz(rev(fade(src(402465, 3.0)), 1.6, .4), .95)); multi("floor_creak", [fade(src(264154)), fade(src(264154, pitch=.78)), fade(src(390124, .4, 1.3, .8), .1, .3)], .35)
multi("gore", [fade(src(361030)), fade(src(402402)), fade(src(403646)), fade(src(160828, 1.6, 3.4)), fade(src(249811, 1, 2.6))], .8); save("bone", nz(fade(src(395423)), .9)); g = np.zeros(int(1.9 * SR)); put(g, nz(src(395423), 1), 0); put(g, nz(src(361030, pitch=.8), 1), .08); put(g, nz(src(403646, pitch=.85), 1), .16, .9); put(g, nz(src(378297, .3, 1.2, .8), 1), .02, .5); put(g, nz(src(402402, pitch=.7), 1), .5, .8); put(g, sub[:int(.7 * SR)], 0, .6); save("head_rip", np.tanh(g * 1.1) * .95)
# --- люди и чужие ---
multi("scream_f", [fade(src(395736, .5, 2.9)), fade(src(169811, .3, 1.75)), fade(src(208893, 1.1, 2.3)), fade(src(208893, 4.3, 6.2))], .8); multi("scream_m", [fade(src(391362, 0, 1.0)), fade(src(391362, 2.5, 3.8)), fade(src(169628, .2, 2.2), .02, .4), fade(src(222589))], .75); save("scream_far", nz(rev(filt(fade(src(395736, .5, 2.9)), 1700, 250), 4, 1.6, 1500, .08), .35)); save("scream_far_m", nz(rev(filt(fade(src(391362, 2.5, 3.8)), 1500, 200), 4, 1.6, 1400, .08), .33))
save("breath_player", rn(loop(src(386573, 0, 6.9), .1), .07), "loop"); save("breath_panic", rn(loop(src(434548, .2, 9.2), .2), .075), "loop"); save("sob", rn(loop(fade(src(196156, .3, 14.4), .2, .5), .2), .07), "loop"); save("sob_2", nz(fade(src(242911), .1, .4), .4)); save("gasp_f", nz(fade(src(318078, .25)), .5)); save("giggle", nz(fade(src(343991)), .5))
def mon(x, d=.25): return np.tanh((x * .8 + sg.lfilter([1], [1, -.35], x) * .3 + x * np.sin(2 * np.pi * 33 * T(len(x) / SR + 1)[:len(x)]) * d) * 1.4)
save("breath_monster", rn(loop(mon(nz(src(426229, .3, 9.4, .74, lp=3800), .8), .15), .3), .1), "loop"); save("breath_back", rn(loop(nz(src(256519, 0, 15.2, .8, lp=2600), .8), .3), .09), "loop")
multi("growl", [fade(mon(nz(src(157890, .2, 1.5, .8), .8)), .02, .2), fade(mon(nz(src(157890, 2.25, 3.4, .72), .8)), .02, .2), fade(mon(nz(src(377337, 1., 5., .8), .8)), .1, .5), fade(mon(nz(src(377337, 6.5, 10., .72), .8)), .1, .5), fade(mon(nz(src(337167, 3., 5.2, .62), .8)), .05, .3), fade(mon(nz(src(337167, 5.8, 8.6, .6), .8)), .05, .3)], .7)
multi("grunt", [fade(mon(nz(x, .8), .1), .01, .2) for x in (src(256603, .25, .9, .72), src(256603, 3.5, 4.1, .68), src(218894, 0, .5, .7), src(218894, 3.9, 4.6, .7), src(233171, .3, 1.05, .75))], .65); save("mutant_laugh", nz(rev(mon(nz(src(148915, .2, 3.4, .68), .6), .1), 2, .3, 2500), .5)); save("roar", np.tanh(1.5 * nz(rev(mon(nz(src(157890, .2, 1.5, .6), .9), .3), 1.5, .35, 3000), .9)) * .9)
# --- капли, мухи, огонь, помехи ---
save("drip", rn(loop(rev(src(433887, 1, 19, .9), 1.4, .5)[:int(19 * SR)]), .03), "loop"); save("flies", rn(loop(tile(src(276549), 10)), .05), "loop"); f = filt(brown(20), 500, 40) * .16 * slow(20, 2.5, .5, 1) + bp(noise(20), 600, 4000) * .006 * slow(20, 4, .2, 1)
cr = [nz(h, 1) for i in (422741, 422850, 422851) for h in hits(src(i), 6, .05, .005, .12, .08)]
for _ in range(95): put(f, cr[R.integers(len(cr))], R.random() * 19.5, .06 + .5 * R.random() ** 4)
save("fire", nz(loop(f), .55), "loop"); s = bp(noise(1.6), 500, 4200) * slow(1.6, 25, .1, 1); save("nav_glitch", nz(fade(s * .5 + np.sign(np.sin(2 * np.pi * np.cumsum(300 + 900 * slow(1.6, 14)) / SR)) * .12 * (slow(1.6, 18) > .55), .01, .1), .3)); t = T(.16); save("nav_beep", nz(np.concatenate([fade(np.sin(2 * np.pi * 1046 * t), .005, .04), np.zeros(1500), fade(np.sin(2 * np.pi * 1318 * t), .005, .06)]), .25))
# --- ветер, лес ночью ---
def wind(t, a, b, g=.2): n = noise(t); lo = bp(n, 90, 420); hi = bp(noise(t), 500, 1500); m = slow(t, g); return lo * (.35 + .9 * m) + hi * .35 * m ** 2 * 1.4
w = 40; L, Q = wind(w, 0, 0), wind(w, 0, 0); cr_ = tile(src(395207, 1, 21, hp=2500), w, 1); na = tile(src(248103), w, 1); save("amb_night", rn(loop(st(L * .35 + nz(cr_, 1) * .16 + nz(na, 1) * .4, Q * .35 + np.roll(nz(cr_, 1), 9000) * .13 + np.roll(nz(na, 1), 200000) * .4), 2), .05), "loop"); save("amb_wind", rn(loop(st(wind(w, 0, 0, .25), wind(w, 0, 0, .25)), 2), .07), "loop")
def drone(t, fs, det=.004, lp=600):
    y = [np.zeros(int(t * SR)), np.zeros(int(t * SR))]
    for f0 in fs:
        for c in (0, 1):
            for k in range(3): fr = round(f0 * (1 + det * (k - 1 + .5 * c)) * (t - 2)) / (t - 2); y[c] += sg.sawtooth(2 * np.pi * fr * T(t) + R.random() * 6) * slow(t, .3, .3, 1) / len(fs)
    return st(filt(y[0], lp, 25, 2), filt(y[1], lp, 25, 2))
w = 34; d = drone(w, (36.7, 55, 58.3), lp=260); n_ = st(bp(noise(w), 150, 700) * slow(w, .3) ** 2, bp(noise(w), 150, 700) * slow(w, .3) ** 2); save("amb_deep", rn(loop(d * .5 + n_ * .25, 2), .06), "loop"); save("amb_house", rn(loop(drone(w, (32.7, 34.6, 49), lp=170) * .7 + n_ * .06, 2), .07), "loop")
# --- сердце, удары, нарастания, музыка ---
def hb(f0, d): t = T(.28); return np.sin(2 * np.pi * np.cumsum(f0 * np.exp(-t * 7) + 34) / SR) * np.exp(-t * d) * np.minimum(1, t * 250)
h = np.zeros(int(.6 * SR)); put(h, hb(48, 15), 0, 1); put(h, hb(40, 17), .22, .7); save("heartbeat", nz(h, .9))
def sting(fs, t=4.5, br=.5):
    y = np.zeros(int(t * SR))
    for f0 in fs: y += sg.sawtooth(2 * np.pi * np.cumsum(f0 * (1 + .012 * slow(t, 11, -1, 1))) / SR) * np.exp(-T(t) * (1.1 + R.random()))
    y = filt(y, 4200, 90) * br; put(y, sub, 0, 3.); put(y, bp(noise(.3), 200, 6000) * np.exp(-T(.3) * 18), 0, 1.2); return rev(fade(y, .002, .5), 2.8, .5, 3500)
multi("sting", [sting((932, 988, 1046, 1108, 233, 247)), sting((622, 659, 698, 1318, 1396, 110), 4), sting((155, 164, 174, 185), 5, .8)], .85); t = 7; r = sum(sg.sawtooth(2 * np.pi * np.cumsum(f0 * np.linspace(1, 1.9, int(t * SR))) / SR) for f0 in (110, 116.5, 123.5, 220, 233)) ; r = filt(r, 1800, 80) * np.linspace(0, 1, int(t * SR)) ** 2.4 + bp(noise(t), 400, 5000) * np.linspace(0, 1, int(t * SR)) ** 4 * 1.2; save("riser", nz(fade(r, .1, .02), .6)); save("sub_drop", nz(fade(np.sin(2 * np.pi * np.cumsum(np.linspace(75, 24, int(3 * SR))) / SR) * np.exp(-T(3) * 1.1), .01, .4), .9)); save("reverse_breath", nz(rev(src(422342), 3, 1.5, 2500)[::-1][int(.6 * SR):], .4))
def pluck(f0, t, b=.995, g=1.):
    n = int(SR / f0); y = np.zeros(int(t * SR)); y[:n] = filt(R.standard_normal(n), 3200); a = np.zeros(n + 2); a[0] = 1; a[n] = -b * .5; a[n + 1] = -b * .5; return sg.lfilter([1], a, y) * g
def note(m): return 440 * 2 ** ((m - 69) / 12)
bpm = 92; q_ = 60 / bpm; prog = [(45, 57, 60, 64, 69), (41, 53, 57, 60, 65), (48, 55, 60, 64, 67), (43, 55, 59, 62, 67)] * 4; ln = len(prog) * 4 * q_; y = np.zeros(int((ln + 2) * SR)); mel = [76, 74, 72, 74, 76, 79, 76, 72, 74, 71, 67, 71, 72, 69, 67, 69]
for i, ch in enumerate(prog):
    b0 = i * 4 * q_
    for k, s_ in enumerate((0, 2, 3, 1, 4, 3, 2, 3)): put(y, pluck(note(ch[s_]), 1.6), b0 + k * q_ / 2, .5 if k % 2 else .75)
    if i >= 4:
        for k in range(2): put(y, pluck(note(mel[(i * 2 + k) % 16]), 2.2, .998), b0 + k * 2 * q_ + (.02), .9)
    for k in range(4): put(y, filt(noise(.05) * np.exp(-T(.05) * 90), 0, 5000), b0 + (k + .5) * q_, .10); (k % 2 == 0) and put(y, hb(60, 22), b0 + k * q_, .55)
y = filt(rev(y[:int((ln + 2) * SR)], 1.1, .12)[:int((ln + .4) * SR)], 4200, 220); save("radio", rn(loop(np.tanh(y * 1.2), .3), .09), "music")
def pad(ms, t, lp=900): return sum(filt(sg.sawtooth(2 * np.pi * note(m) * (1 + dt) * T(t) + R.random() * 6), lp) for m in ms for dt in (-.003, .002, .004)) * np.sin(np.pi * np.linspace(0, 1, int(t * SR))) ** .7
y = np.zeros(int(64 * SR)); seq = [(57, 60, 64), (53, 57, 60), (50, 57, 65), (52, 56, 59)] * 2
for i, ch in enumerate(seq): put(y, pad([c - 12 for c in ch], 9.2, 620), i * 8, .05); [put(y, pluck(note(ch[k % 3] + (12 if k % 4 else 0)), 4, .9985), i * 8 + k * 2 + .1, .55) for k in range(4)]; i % 2 and put(y, pluck(note(ch[2] + 24), 5, .999), i * 8 + 5, .4)
y2 = rev(y, 4, .7, 2600)[:len(y)]; save("credits", rn(st(y2, np.roll(rev(y, 4, .7, 2600)[:len(y)], 500)), .09), "music", 5); w = 34; menu = drone(w, (55, 82.4, 65.4), lp=420) * .35; mp = np.zeros(int(w * SR)); [put(mp, pluck(note(m), 5, .9987), tt, .8) for tt, m in ((2, 69), (5, 72), (8.5, 68), (14, 69), (17, 76), (21, 75), (26, 64), (28, 65))]; mp = rev(mp, 5, .9, 2200)[:len(mp)]; save("menu", rn(loop(menu + st(mp, np.roll(mp, 700)) * .5, 2), .07), "music", 5)
w = 16; ch = drone(w + 2, (55, 58.3, 82.4, 87.3), lp=900) * .35; pl = np.zeros(int((w + 2) * SR)); [put(pl, hb(70, 14), k * .25, 1. if k % 4 == 0 else .45) for k in range(int((w + 2) * 4))]; save("chase", rn(loop(ch + pl[:, None] * .9, 2), .13), "music", 5); w = 24; save("tension", rn(loop(drone(w + 2, (43.7, 46.2, 65.4), lp=380) * .6 + st(bp(noise(w + 2), 2200, 4200) * slow(w + 2, .5) ** 3, bp(noise(w + 2), 2200, 4200) * slow(w + 2, .5) ** 3) * .12, 2), .075), "music", 5)
t = T(.03); save("ui_click", nz(np.sin(2 * np.pi * 420 * t) * np.exp(-t * 170), .3)); save("ui_ok", nz(fade(np.sin(2 * np.pi * 280 * T(.14)) * np.exp(-T(.14) * 25)), .35)); save("pickup", nz(fade(src(381656, 2.3, 2.75, hp=200), .02, .1), .4))
open(f"{ROOT}/audio/freesound_ids.txt", "w").write("\n".join(sorted(USED, key=int)) + "\n"); print("used", len(USED))
