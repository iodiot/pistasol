"""The lon,lat of a pixel on a photo review sheet (tools/photo_scan.py).

    cd pipeline && uv run python ../tools/sheet_point.py <city> sheet-NNNN.jpg PX PY
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "pipeline"))
from shapely.geometry import Point  # noqa: E402

from padelpack.geo import to_wgs84  # noqa: E402

TILE_M, SHEET_M_PER_PX, TILE_PX = 307.2, 0.6, 512

city, sheet, px, py = sys.argv[1], Path(sys.argv[2]).name, float(sys.argv[3]), float(sys.argv[4])
index = json.loads((ROOT / "build" / city / "photo-review" / "index.json").read_text())
entry = next(e for e in index if e["sheet"] == sheet)
column, row = int(px // TILE_PX), int(py // TILE_PX)
i, j = entry["tiles"][row * 3 + column]
p = to_wgs84(Point(i * TILE_M + (px - column * TILE_PX) * SHEET_M_PER_PX, (j + 1) * TILE_M - (py - row * TILE_PX) * SHEET_M_PER_PX))
print(f"{p.x:.6f},{p.y:.6f}")
