"""The list of city packs the app can download: build/cities.json, published with the packs on a GitHub release."""
from __future__ import annotations

import hashlib
import json
from collections.abc import Sequence
from pathlib import Path

# Every pack file is an asset of this release, named <city>-<file> (assets are one flat list).
RELEASE_TAG = "city-packs"
RELEASE_URL = f"https://github.com/iodiot/pistasol/releases/download/{RELEASE_TAG}"
# 2: clubs carry aliases_json. The app skips packs of a format newer than it reads.
PACK_FORMAT = 2
PACK_FILES = ("pack.sqlite", "manifest.json", "basemap.pmtiles")


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def write_index(root: Path, base_url: str = RELEASE_URL, skip: Sequence[str] = (), published: dict | None = None) -> Path:
    """Writes build/cities.json for every city built under build/ and returns its path. `base_url` is where the
    files are served: the release, or a local server for trying a pack out. A city in `skip`, whose files are not
    uploaded now, is on the list as `published` (the list people's apps read today) has it."""
    build = root / "build"
    cities = []
    for manifest_path in sorted(build.glob("*/manifest.json")):
        folder = manifest_path.parent
        if not all((folder / f).exists() for f in PACK_FILES):
            continue
        m = json.loads(manifest_path.read_text(encoding="utf-8"))
        if m["city"] in skip:
            cities += [c for c in (published or {}).get("cities", []) if c["id"] == m["city"]]
            continue
        config = root / "cities" / m["city"] / "city.json"
        country = json.loads(config.read_text(encoding="utf-8")).get("country") if config.exists() else None
        cities.append({
            "id": m["city"], "name": m["name"], **({"country": country} if country else {}), "version": m["version"], "pack_format": PACK_FORMAT,
            "center": m["center"], "bbox": m["bbox"],
            "files": [{"name": f, "url": f"{base_url}/{m['city']}-{f}", "bytes": (folder / f).stat().st_size,
                       "sha256": _sha256(folder / f)} for f in PACK_FILES],
        })
    out = build / "cities.json"
    out.write_text(json.dumps({"format": 1, "cities": cities}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return out
