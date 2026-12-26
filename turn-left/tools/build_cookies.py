"""Рисунок света ручного фонаря и фар -> assets/decals/{flash,beam}_cookie.png"""
import os, numpy as np
from PIL import Image
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "decals")
n = 256; y, x = np.mgrid[0:n, 0:n] / (n - 1) * 2 - 1; r = np.hypot(x, y); a = np.arctan2(y, x)
def save(c, name): Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/{name}.png")
# фонарь: горячее пятно, ореол, кольца от рефлектора
v = np.exp(-(r / .34) ** 2) * .95 + .34 * np.clip(1 - r / .93, 0, 1) ** .55 + .1 * np.exp(-((r - .62) / .035) ** 2) + .06 * np.exp(-((r - .45) / .03) ** 2)
v *= 1 + .045 * np.sin(a * 5 + r * 9) + .03 * np.sin(a * 11 - r * 14); v *= np.clip((.97 - r) / .07, 0, 1)
c = np.dstack([v, v * .96, v * .88]); c[..., 2] += .05 * np.exp(-((r - .8) / .08) ** 2); save(c, "flash_cookie")
# фары: два пятна с горизонтальной отсечкой
def beam(cx, cy): return np.exp(-(((x - cx) / .36) ** 2 + ((y - cy) / .17) ** 2))
v = 1.05 * (beam(-.13, .05) + beam(.13, .05)) + .33 * np.exp(-((x / .8) ** 2 + ((y - .16) / .34) ** 2))
v *= 1 / (1 + np.exp(-(y + .10 - x * .07) * 42)) * .94 + .06; v *= np.clip((.98 - r) / .12, 0, 1); save(np.dstack([v, v * .93, v * .8]), "beam_cookie")
