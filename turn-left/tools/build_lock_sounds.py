"""Синтез замка: запертая ручка и поворот ключа -> audio/sfx/{door_locked,lock_open}.ogg"""
import os, subprocess, numpy as np
from scipy import signal as sg
SR = 44100; R = np.random.default_rng(11); ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def T(t): return np.arange(int(t * SR)) / SR
def ring(fs, d, t=.35):                      # удар по металлу: негармоничные затухающие моды
    x = T(t); return sum(g * np.sin(2 * np.pi * f * x + R.random() * 6) * np.exp(-x * d * (1 + i * .5)) for i, (f, g) in enumerate(fs))
def band(x, a, b): return sg.sosfilt(sg.butter(2, [a, b], "band", fs=SR, output="sos"), x)
def tick(g=1.0): x = T(.03); return g * band(R.standard_normal(len(x)), 1500, 7000) * np.exp(-x * 240)
def thump(g=1.0): x = T(.22); return g * (np.sin(2 * np.pi * 96 * x) * np.exp(-x * 26) + .5 * band(R.standard_normal(len(x)), 120, 700) * np.exp(-x * 34))
def put(b, x, t):
    i = int(t * SR); n = min(len(x), len(b) - i); b[i:i + n] += x[:n]
def save(name, x):
    x = (x * .7 / np.abs(x).max()).astype(np.float32)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "4", f"{ROOT}/audio/sfx/{name}.ogg"], input=x.tobytes(), check=True)
M = [(1130, .5), (1874, .35), (2790, .22), (4310, .12)]
b = np.zeros(int(1.5 * SR))
for t, g in [(.02, .5), (.16, 1.), (.31, .8), (.44, 1.), (.62, .55), (.71, .7)]:
    put(b, thump(g), t); put(b, ring([(f * R.uniform(.96, 1.04), a * g * .45) for f, a in M], 22), t + .012); put(b, tick(g), t + .004)
save("door_locked", b)
b = np.zeros(int(1.6 * SR))
for i in range(5): put(b, tick(.35), .02 + i * .045)
for t, g in [(.42, .5), (.60, 1.)]: put(b, tick(g), t); put(b, ring([(f, a * g * .5) for f, a in M], 18), t)
for t in (.95, 1.03, 1.16): put(b, ring([(f * R.uniform(1.2, 1.35), a * .3) for f, a in M], 14), t)
save("lock_open", b)
