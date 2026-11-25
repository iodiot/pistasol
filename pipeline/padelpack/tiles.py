"""Builds basemap.pmtiles with tippecanoe from exported layers."""
from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

MIN_ZOOM, MAX_ZOOM = 10, 16


def build_tiles(layers: dict[str, Path], out_path: Path) -> Path:
    if shutil.which("tippecanoe") is None:
        raise RuntimeError("tippecanoe not found: brew install tippecanoe")
    cmd = ["tippecanoe", "-o", str(out_path), "--force", "-Z", str(MIN_ZOOM), "-z", str(MAX_ZOOM),
           "--no-tile-size-limit", "--simplification=4", "--no-feature-limit", "--drop-rate=1", "--quiet"]
    for layer, path in layers.items():
        cmd += ["-L", json.dumps({"file": str(path), "layer": layer})]
    subprocess.run(cmd, check=True)
    return out_path
