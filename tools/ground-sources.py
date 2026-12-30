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
SETS = ("gravel_ground_01", "mud_cracked_dry_03", "terrain_red_01", "rock_face_03")
COAST = ('brown_mud_02', 'mud_forest', 'forrest_ground_01', 'tree_bark_03', 'pine_bark', 'seaside_rock')
LANDMARKS = ("rust_coarse_01", "rusty_metal_05", "rusty_metal_04", "rough_wood", "dirty_concrete", "worn_mossy_plasterwall", "dark_rock",
             "rock_boulder_dry", "sandstone_cracks")
CHANNELS = ("Diffuse", "Displacement", "nor_gl", "AO", "Rough")


def fetch(url, path):
    subprocess.run(["curl", "-sfSL", "--retry", "2", "--max-time", "75", "-A",
                    "SlipcrestTerrainStudy/1.0 (Godot game terrain)", url, "-o", path], check=True)


def discover(surfaces, resolution):
    result = {}
    for surface in surfaces:
        spec = CACHE / (surface + ".json")
        if not spec.exists():
            fetch("https://api.polyhaven.com/files/" + surface, spec)
        doc = json.loads(spec.read_text())
        result[surface] = {key: doc[key][resolution]["jpg"] for key in CHANNELS}
    SOURCES.write_text(json.dumps(result,indent=2)+"\n")


def download(spec):
    name, data = spec
    path = (CACHE / name).resolve()
    if not path.is_relative_to(CACHE.resolve()):
        raise ValueError(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or hashlib.md5(path.read_bytes()).hexdigest() != data["md5"]:
        fetch(data["url"], path)
    if path.stat().st_size != data["size"] or hashlib.md5(path.read_bytes()).hexdigest() != data["md5"]:
        raise RuntimeError("Asset mismatch for " + path.name)
    print("Checked",path.name, flush=True)


if __name__ == "__main__":
    opts=argparse.ArgumentParser(description=__doc__)
    opts.add_argument('--refresh',action='store_true', help='refresh the pinned source manifest')
    group = opts.add_mutually_exclusive_group()
    group.add_argument('--coast', action='store_true', help='fetch the shore, forest and bark materials')
    group.add_argument('--landmarks', action='store_true', help='fetch the rust, timber, concrete and rock of the landmarks')
    args = opts.parse_args()
    if args.coast:
        SOURCES = ROOT / "docs/coast-sources.json"
        CACHE = ROOT / "build/coast/refs"
    if args.landmarks:
        SOURCES = ROOT / "docs/landmark-sources.json"
        CACHE = ROOT / "build/landmarks/refs"
    CACHE.mkdir(parents=True,exist_ok=True)
    if args.refresh:
        discover(COAST if args.coast else LANDMARKS if args.landmarks else SETS, "1k" if args.coast or args.landmarks else "2k")
    sources=json.loads(SOURCES.read_text())
    jobs = [
        (f"{key}-{channel}.jpg", spec) for key, table in sources.items() for channel, spec in table.items()]
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(download, jobs))
