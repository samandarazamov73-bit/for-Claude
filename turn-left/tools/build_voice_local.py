"""Локальная озвучка без облака и квот: ru/en — VoxCPM2 (Apache-2.0) через llama.cpp, uz — Chatterbox Uzbek (MIT).
Голоса придуманы моделью по текстовому описанию (ref/*.wav), реальные люди не копируются.
usage: build_voice_local.py REF_DIR CACHE_DIR lang [--redo id,id]   (для ru/en нужен запущенный llama-server --port 9931)"""
import sys, os, json, re, glob, time, io, base64, urllib.request, zlib
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); REF, CACHE, LANG = sys.argv[1:4]
redo = set(sys.argv[sys.argv.index("--redo") + 1].split(",")) if "--redo" in sys.argv else set(); IDX = {"ru": 3, "uz": 4, "en": 5}
L = [l.rstrip("\n").split("|") for f in sorted(glob.glob(f"{ROOT}/data/dialogue_*.txt")) for l in open(f, encoding="utf-8") if re.match(r"^s\d+_\d+\|", l)]
os.makedirs(f"{CACHE}/{LANG}", exist_ok=True); salt = int(os.environ.get("SALT", "0"))
def clean(t): return re.sub(r"\s+", " ", t.replace("«", '"').replace("»", '"').replace("—", ",").replace("…", "...")).replace(" ,", ",").strip()
def have(i): return any(os.path.exists(f"{CACHE}/{LANG}/{i}.{x}") for x in ("wav", "mp3"))   # mp3 — уже записано в ElevenLabs
def seed(i): return (zlib.crc32(i.encode()) + salt * 7919) % 100000
if LANG != "uz":
    refs = {w: base64.b64encode(open(f"{REF}/{w}.wav", "rb").read()).decode() for w in ("saman", "jasur", "sabina", "anora", "nav")}
    for p in L:
        out = f"{CACHE}/{LANG}/{p[0]}.wav"
        if have(p[0]) and p[0] not in redo: continue
        st = p[2].strip("[]").replace("][", ", "); st = st.replace("whispers", "whispering very quietly").replace("laughs", "laughing").replace("sighs", "sighing")
        d = {"input": (f"({st})" if st else "") + clean(p[IDX[LANG]]), "speaker_ref_b64": refs[p[1]], "seed": seed(p[0]), "flow_steps": 7}
        for k in range(3):
            try:
                b = urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9931/tts", json.dumps(d).encode(), {"Content-Type": "application/json"}), timeout=400).read(); open(out + ".tmp", "wb").write(b); os.replace(out + ".tmp", out); print(p[0], len(b) // 1000, "kB", flush=True); break
            except Exception as e: print("retry", p[0], str(e)[:120], flush=True); time.sleep(3)
    print("DONE", LANG, len(glob.glob(f"{CACHE}/{LANG}/*.wav")))
else:
    TK, M = os.environ["CHATTERBOX_TOOLKIT"], os.environ["CHATTERBOX_MODELS"]; sys.path.insert(0, TK)
    import torch, numpy as np, soundfile as sf; from pathlib import Path; from safetensors.torch import load_file
    from src.chatterbox_.tts import ChatterboxTTS, Conditionals; from src.chatterbox_.models.t3 import T3; from src.chatterbox_.models.s3gen import S3Gen; from src.chatterbox_.models.voice_encoder import VoiceEncoder; from src.chatterbox_.models.tokenizers import EnTokenizer
    torch.set_num_threads(int(os.environ.get("THREADS", "4"))); ve = VoiceEncoder(); ve.load_state_dict(load_file(f"{M}/ve.safetensors")); ve.eval()
    sd = load_file(f"{M}/t3_uz.safetensors"); t3 = T3(); t3.hp.text_tokens_dict_size = 2454
    n = sd["text_emb.weight"].shape[0]; t3.text_emb = torch.nn.Embedding(n, t3.dim); t3.text_head = torch.nn.Linear(t3.cfg.hidden_size, n, bias=False); print(t3.load_state_dict(sd, strict=False)); t3.eval()
    s3 = S3Gen(); s3.load_state_dict(load_file(f"{M}/s3gen.safetensors"), strict=False); s3.eval(); tts = ChatterboxTTS(t3, s3, ve, EnTokenizer(f"{M}/tokenizer_uz.json"), "cpu"); cond = {}
    cap = [1000]; inf = t3.inference; t3.inference = lambda **k: inf(**{**k, "max_new_tokens": cap[0]})   # 25 шагов = 1 секунда речи
    ex = lambda s: .9 if any(k in s for k in ("scream", "shout", "terrif", "desperate", "panick")) else .7 if any(k in s for k in ("laugh", "urgent", "crying", "scared", "excited", "tearful", "angr")) else .5
    for p in sorted(L, key=lambda p: p[1]):
        out = f"{CACHE}/uz/{p[0]}.wav"
        if have(p[0]) and p[0] not in redo: continue
        if cond.get("w") != p[1]: tts.prepare_conditionals(f"{REF}/{p[1]}.wav"); cond["w"] = p[1]
        txt = clean(p[4]).replace("ʻ", "'").replace("‘", "'").replace("ʼ", "'"); n = len(re.sub(r"\W", "", txt)); best = None; t = time.time(); cap[0] = min(1000, int(25 * (n / 4.5 + 1.5)))
        for k in range(5):   # модель иногда не может остановиться или молчит: норма — 5–15 букв в секунду, иначе другой дубль
            torch.manual_seed(seed(p[0]) + k * 101); x = tts.generate(txt, exaggeration=ex(p[2]), cfg_weight=.45, temperature=.75).squeeze(0).numpy(); d = len(x) / tts.sr; bad = abs(np.log(max(n, 1) / max(d - .3, .05) / 9))
            if best is None or bad < best[0]: best = (bad, x)
            if bad < .6: break
        x = best[1]; sf.write(out, x, tts.sr); print(p[0], round(len(x) / tts.sr, 1), "s, дубль", k + 1, "in", round(time.time() - t, 1), flush=True)
        if os.environ.get("LIMIT") and int(os.environ["LIMIT"]) <= len(glob.glob(f"{CACHE}/uz/*.wav")): break
    print("DONE uz")
