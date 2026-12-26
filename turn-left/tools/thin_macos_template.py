"""Добавляет в шаблон экспорта macOS отдельный бинарник для Apple Silicon (официальный macos.zip содержит только universal).
С ним пресет «macOS» собирает приложение вдвое легче. usage: thin_macos_template.py macos.zip"""
import os, struct, sys, zipfile
ARM64 = 0x0100000C
src = sys.argv[1]; tmp = src + ".new"
with zipfile.ZipFile(src) as z, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as out:
    names = z.namelist()
    if any(n.endswith("release.arm64") for n in names):
        os.remove(tmp); sys.exit("уже готово")
    for i in z.infolist():
        d = z.read(i)
        if i.filename.endswith("release.universal"):
            magic, n = struct.unpack(">II", d[:8]); assert magic == 0xCAFEBABE, "не universal-бинарник"
            for k in range(n):
                cpu, _, off, size, _ = struct.unpack(">IIIII", d[8 + 20 * k:28 + 20 * k])
                if cpu == ARM64:
                    t = zipfile.ZipInfo(i.filename.replace("universal", "arm64"), i.date_time); t.external_attr = i.external_attr; t.create_system = i.create_system; t.compress_type = zipfile.ZIP_DEFLATED
                    out.writestr(t, d[off:off + size]); print("arm64:", size, "из", len(d))
        out.writestr(i, d, zipfile.ZIP_DEFLATED)
os.replace(tmp, src)
