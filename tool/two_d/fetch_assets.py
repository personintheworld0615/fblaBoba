"""Downloads the CC0 Poly Haven assets used by render_counter.py.

Usage: python3 fetch_assets.py <download dir>
"""

import json
import os
import sys
import urllib.request

ROOT = sys.argv[1]
HEADERS = {"User-Agent": "fbla-boba-counter"}

MODELS = [
    "ceramic_vase_02",
    "ceramic_vase_04",
    "potted_plant_02",
    "potted_plant_04",
    "wooden_bowl_02",
    "wooden_cutting_board",
]
TEXTURES = {
    "oak_veneer_01": ["Diffuse", "Rough", "nor_gl"],
    "beige_wall_001": ["Diffuse", "Rough", "nor_gl"],
}
HDRI = "lythwood_room"


def get(url):
    request = urllib.request.Request(url, headers=HEADERS)
    return urllib.request.urlopen(request, timeout=120).read()


def save(url, path):
    if os.path.exists(path):
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = get(url)
    with open(path, "wb") as f:
        f.write(data)
    print(f"{len(data) // 1024:>7} KB  {path}")


for name in MODELS:
    files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
    entry = files["gltf"]["2k"]["gltf"]
    folder = os.path.join(ROOT, name)
    save(entry["url"], os.path.join(folder, f"{name}.gltf"))
    for rel, item in entry.get("include", {}).items():
        save(item["url"], os.path.join(folder, rel))

for name, maps in TEXTURES.items():
    files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
    for kind in maps:
        entry = files[kind]["4k"]["jpg"]
        save(entry["url"], os.path.join(ROOT, name, f"{kind}.jpg"))

files = json.loads(get(f"https://api.polyhaven.com/files/{HDRI}"))
save(files["hdri"]["2k"]["hdr"]["url"], os.path.join(ROOT, "room.hdr"))
print("done")
