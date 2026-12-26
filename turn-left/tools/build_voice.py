"""Озвучка: data/dialogue_*.txt -> audio/voice/<lang>/<id>.ogg + data/dialogue.json (тексты, длительности, огибающая для губ).
usage: build_voice.py CACHE_DIR lang[,lang] [--pack]   (ключ ElevenLabs берётся из ELEVENLABS_API_KEY)
Без облака: build_voice_local.py кладёт .wav в тот же CACHE_DIR, затем --pack."""
import sys, os, json, re, glob, time, subprocess, urllib.request, urllib.error, threading, concurrent.futures as cf, numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); CACHE, LANGS = sys.argv[1], sys.argv[2].split(",")
VOICE = {"saman": "iP95p4xoKVk53GoZ742B", "jasur": "TX3LPaxmHKxFdv7VOQHJ", "sabina": "cgSgspJ2msm6clMCkdW9", "anora": "FGY2WhTYpPnrIDTdsKH5", "nav": "Xb7hH8MSUJpSbSDYk0k2"}
IDX = {"ru": 3, "uz": 4, "en": 5}
def lines():
    for f in sorted(glob.glob(f"{ROOT}/data/dialogue_*.txt")):
        for l in open(f, encoding="utf-8"):
            if re.match(r"^s\d+_\d+\|", l): yield l.rstrip("\n").split("|")
stop = threading.Event(); cost = [0]
def gen(job):
    lang, p = job; out = f"{CACHE}/{lang}/{p[0]}.mp3"
    if os.path.exists(out) or stop.is_set(): return
    tag = p[2]; txt = p[IDX[lang]].replace("«", '"').replace("»", '"'); loud = any(k in tag for k in ("scream", "shout", "laughs hard", "yell"))
    body = {"text": (tag + " " + txt).strip(), "model_id": "eleven_v3", "language_code": {"ru": "ru", "en": "en"}.get(lang), "voice_settings": {"stability": 1.0 if p[1] == "nav" else 0.0 if loud else 0.5, "similarity_boost": .8}}
    if body["language_code"] is None: del body["language_code"]
    for i in range(7):
        try:
            r = urllib.request.urlopen(urllib.request.Request(f"https://api.elevenlabs.io/v1/text-to-speech/{VOICE[p[1]]}?output_format=mp3_44100_128", json.dumps(body).encode(), {"Content-Type": "application/json", "xi-api-key": os.environ.get("ELEVENLABS_API_KEY", "proxy")}), timeout=90)
            d = r.read(); cost[0] += int(r.headers.get("character-cost") or 0); os.makedirs(os.path.dirname(out), exist_ok=True); open(out, "wb").write(d); return
        except urllib.error.HTTPError as e:
            m = e.read().decode(errors="ignore")
            if "quota" in m: print("QUOTA", m[:200], flush=True); stop.set(); return
            if e.code not in (429, 500, 502, 503): print("ERR", p[0], e.code, m[:200], flush=True); return
            time.sleep(3 + 4 * i)
        except Exception as e: time.sleep(3 + 3 * i)
    print("GAVE UP", lang, p[0], flush=True)
def tighten(x, keep, sr=44100):
    """Локальная модель иногда молчит посреди фразы по две секунды: тишину длиннее keep секунд укорачиваем до keep."""
    e = np.sqrt(np.convolve(x ** 2, np.ones(1323) / 1323, "same")); q = e < max(.003, e.max() * .035); k = int(keep * sr); out = []; i = 0
    ed = np.flatnonzero(np.diff(np.r_[0, q.astype(int), 0]))
    for a, b in zip(ed[::2], ed[1::2]):
        if b - a > k and a > 0 and b < len(x):
            h = k // 2; f = 440; l, r = x[i:a + h].copy(), b - h; w = np.linspace(0, 1, f); l[-f:] = l[-f:] * (1 - w) + x[r - f:r] * w; out.append(l); i = r
    return np.concatenate(out + [x[i:]])
def pack(job):
    lang, p = job; dst = f"{ROOT}/audio/voice/{lang}/{p[0]}.ogg"   # mp3 — ElevenLabs, wav — build_voice_local.py
    src = next((f for f in (f"{CACHE}/{lang}/{p[0]}.mp3", f"{CACHE}/{lang}/{p[0]}.wav") if os.path.exists(f)), None)
    if not src: return p[0], lang, None, None
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", src, "-ac", "1", "-ar", "44100", "-f", "f32le", "-"], capture_output=True).stdout; x = np.frombuffer(raw, np.float32).copy(); tag = p[2]
    n = 441; e = np.sqrt(np.convolve(x ** 2, np.ones(n) / n, "same")); th = max(.004, e.max() * .02); k = np.where(e > th)[0]
    if len(k): x = x[max(0, k[0] - 1300):min(len(x), k[-1] + 5000)]
    if src.endswith(".wav"): x = tighten(x, .95 if "..." in p[IDX[lang]] or "…" in p[IDX[lang]] else .5)
    e = np.sqrt(np.convolve(x ** 2, np.ones(2205) / 2205, "same")); act = e[e > e.max() * .25]; rms = np.sqrt((act ** 2).mean()) if len(act) else .1
    tgt = .060 if "whisper" in tag else .19 if any(q in tag for q in ("scream", "shout", "yell")) else .115
    x *= tgt / max(rms, 1e-4); x = np.tanh(x * 1.05) / 1.05
    f = min(400, len(x) // 4); x[:f] *= np.linspace(0, 1, f); x[-f * 4:] *= np.linspace(1, 0, f * 4)
    af = "highpass=f=70"
    if p[1] == "nav": af = "highpass=f=380,lowpass=f=3400,acompressor=threshold=0.1:ratio=6,volume=1.1"
    if p[0] == "s9_07": af = "highpass=f=500,lowpass=f=2600,asetrate=44100*0.86,aresample=44100,vibrato=f=6:d=0.35,acrusher=bits=6:mix=0.5,volume=0.9"
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if not os.path.exists(dst) or os.path.getmtime(dst) < os.path.getmtime(src): subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", "44100", "-ac", "1", "-i", "-", "-af", af, "-c:a", "libvorbis", "-q:a", "3", dst], input=x.astype(np.float32).tobytes())
    h = 44100 // 15; env = [int(min(9, 9 * (np.sqrt((x[i:i + h] ** 2).mean()) / (tgt * 1.5)) ** .8)) for i in range(0, len(x) - h, h)]
    return p[0], lang, round(len(x) / 44100 / (.86 if p[0] == "s9_07" else 1), 2), "".join(map(str, env))
if __name__ == "__main__":
    L = list(lines()); J = [(g, p) for g in LANGS for p in L]
    if "--pack" not in sys.argv:
        with cf.ThreadPoolExecutor(4) as ex: list(ex.map(gen, J))
        print("credits used", cost[0], "files", {g: len(glob.glob(f"{CACHE}/{g}/*.mp3")) for g in LANGS}); sys.exit()
    D = {p[0]: {"who": p[1], "ru": p[3], "uz": p[4], "en": p[5], "whisper": "whisper" in p[2], "tag": p[2].strip("[]"), "dur": {}, "env": {}} for p in L}
    with cf.ThreadPoolExecutor(4) as ex:
        for i, g, d, e in ex.map(pack, J):
            if d: D[i]["dur"][g] = d; D[i]["env"][g] = e
            else: D[i]["dur"][g] = round(.7 + len(D[i][g]) / 12.5, 2); D[i]["env"][g] = ""; print("NO VOICE", g, i)
    json.dump(D, open(f"{ROOT}/data/dialogue.json", "w", encoding="utf-8"), ensure_ascii=False, indent=0)
    for g in LANGS: print(g, "minutes", round(sum(v["dur"][g] for v in D.values()) / 60, 2), {s: round(sum(v["dur"][g] for k, v in D.items() if k.split("_")[0] == f"s{s}") / 60, 2) for s in range(1, 11)})
