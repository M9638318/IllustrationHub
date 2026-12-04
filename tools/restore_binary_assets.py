#!/usr/bin/env python3
"""将 _binary_assets_b64/ 下的 .b64(或 .b64.partNNN) 还原为原始二进制文件。"""
import os, base64
BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
D = os.path.join(BASE, "_binary_assets_b64")
n = 0
for dp, dn, fn in os.walk(D):
    groups = {}
    for f in fn:
        if f.endswith(".b64"):
            groups.setdefault(f[:-4], []).append((0, os.path.join(dp, f)))
        elif ".b64.part" in f:
            stem, idx = f.split(".b64.part")
            groups.setdefault(stem, []).append((int(idx), os.path.join(dp, f)))
    for stem, items in groups.items():
        items.sort()
        enc = "".join(open(p).read() for _, p in items)
        dst = os.path.join(BASE, stem)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "wb") as fh: fh.write(base64.b64decode(enc))
        n += 1
print(f"已还原 {n} 个二进制文件")
