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

TILE_M, SHEET_M_PER_PX = 307.2, 0.6

city, sheet, px, py = sys.argv[1], Path(sys.argv[2]).name, float(sys.argv[3]), float(sys.argv[4])
index = json.loads((ROOT / "build" / city / "photo-review" / "index.json").read_text())
entry = next(e for e in index if e["sheet"] == sheet)
gi, gj = entry["tiles"][0][0] // 3, entry["tiles"][0][1] // 3
p = to_wgs84(Point(gi * 3 * TILE_M + px * SHEET_M_PER_PX, (gj * 3 + 3) * TILE_M - py * SHEET_M_PER_PX))
print(f"{p.x:.6f},{p.y:.6f}")
