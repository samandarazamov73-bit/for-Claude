"""Скачивает CC0-модели и PBR-текстуры Poly Haven (1k). usage: fetch_polyhaven.py OUT models|textures name..."""
import sys, os, json, urllib.request, concurrent.futures as cf
UA = {"User-Agent": "asset-fetch"}
def get(url, path=None):
    for i in range(4):
        try:
            d = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60).read(); break
        except Exception as e:
            if i == 3: raise
    if path:
        os.makedirs(os.path.dirname(path), exist_ok=True); open(path, "wb").write(d)
    return d
def jobs(out, kind, name):
    f = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
    if kind == "models":
        g = f["gltf"]["1k"]["gltf"]
        yield g["url"], f"{out}/{name}/{name}.gltf"
        for p, i in g["include"].items(): yield i["url"], f"{out}/{name}/{p}"
    else:
        for src, dst in (("Diffuse", "diff"), ("nor_gl", "nor"), ("arm", "arm")):
            if src in f: yield f[src]["1k"]["jpg"]["url"], f"{out}/{name}/{name}_{dst}.jpg"
            else: print("no", src, name)
def main():
    out, kind, names = sys.argv[1], sys.argv[2], sys.argv[3:]
    with cf.ThreadPoolExecutor(8) as ex:
        js = [j for l in ex.map(lambda n: list(jobs(out, kind, n)), names) for j in l]
        list(ex.map(lambda j: os.path.exists(j[1]) or get(*j), js))
    print(kind, len(names), "assets,", len(js), "files")
if __name__ == "__main__": main()
