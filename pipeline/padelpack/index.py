"""The list of city packs the app can download: build/cities.json, published with the packs on a GitHub release."""
from __future__ import annotations

import hashlib
import json
import re
from collections.abc import Sequence
from pathlib import Path

# Every pack file is an asset of this release (assets are one flat list).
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


# an asset that is a city's file; before December 2026's names they had no hash
_ASSET = re.compile(r"^[a-z0-9-]+-(?:pack|manifest|basemap)(?:-[0-9a-f]{12})?\.(?:sqlite|json|pmtiles)$")


def asset_name(city: str, file: str, sha256: str) -> str:
    """A file's name on the release: another one whenever the file changes. GitHub goes on serving what was under a name
    for minutes after it was replaced, and a list and files that do not belong together fail their check on the phone."""
    stem, ext = file.rsplit(".", 1)
    return f"{city}-{stem}-{sha256[:12]}.{ext}"


def _assets(index: dict) -> dict[str, tuple[str, str]]:
    """The assets a list links to: name -> (city, file)."""
    return {f["url"].rsplit("/", 1)[-1]: (c["id"], f["name"]) for c in index.get("cities", []) for f in c["files"]}


def to_upload(index: dict, root: Path, have: Sequence[str]) -> dict[str, Path]:
    """What the release lacks of a list's files: asset name -> the file."""
    return {name: root / "build" / city / file for name, (city, file) in _assets(index).items() if name not in have}


def to_drop(index: dict, previous: dict, have: Sequence[str]) -> list[str]:
    """Assets of cities' files that neither the list nor the one before it links to. Those of the one before stay, for
    the apps that still read it."""
    keep = {*_assets(index), *_assets(previous)}
    return sorted(name for name in have if _ASSET.match(name) and name not in keep)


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
        sha = {f: _sha256(folder / f) for f in PACK_FILES}
        cities.append({
            "id": m["city"], "name": m["name"], **({"country": country} if country else {}), "version": m["version"], "pack_format": PACK_FORMAT,
            "center": m["center"], "bbox": m["bbox"],
            "files": [{"name": f, "url": f"{base_url}/{asset_name(m['city'], f, sha[f])}", "bytes": (folder / f).stat().st_size,
                       "sha256": sha[f]} for f in PACK_FILES],
        })
    out = build / "cities.json"
    out.write_text(json.dumps({"format": 1, "cities": cities}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return out
