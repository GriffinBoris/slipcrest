"""Fetch just the material data listed in the project manifest, with byte checks."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import hashlib
import json
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "docs/ground-sources.json"
CACHE = ROOT / "build/ground/refs"
SETS = ("gravel_ground_01", "red_dirt_mud_01", "mud_cracked_dry_03", "terrain_red_01", "rock_face_03")
CHANNELS = ("Diffuse", "Displacement", "nor_gl", "AO", "Rough")


def fetch(url, path):
    subprocess.run(["curl", "-sfSL", "--retry", "2", "--max-time", "75", "-A",
                    "SlipcrestTerrainStudy/1.0 (Godot game terrain)", url, "-o", path], check=True)


def discover():
    result = {}
    for surface in SETS:
        spec = CACHE / (surface + ".json")
        if not spec.exists():
            fetch("https://api.polyhaven.com/files/" + surface, spec)
        doc = json.loads(spec.read_text())
        result[surface] = {key: doc[key]["2k"]["jpg"] for key in CHANNELS}
    SOURCES.write_text(json.dumps(result,indent=2)+"\n")


def download(spec):
    name, channel, data = spec
    path = CACHE / (name + "-" + channel + ".jpg")
    if not path.exists() or hashlib.md5(path.read_bytes()).hexdigest() != data["md5"]:
        fetch(data["url"], path)
    if path.stat().st_size != data["size"] or hashlib.md5(path.read_bytes()).hexdigest() != data["md5"]:
        raise RuntimeError("Asset mismatch for " + path.name)
    print("Checked",path.name, flush=True)


if __name__ == "__main__":
    opts=argparse.ArgumentParser(description=__doc__)
    opts.add_argument('--refresh',action='store_true', help='refresh the pinned source manifest')
    CACHE.mkdir(parents=True,exist_ok=True)
    if opts.parse_args().refresh:
        discover()
    sources=json.loads(SOURCES.read_text())
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(download, [(k,ch,d) for k,table in sources.items() for ch,d in table.items()]))
