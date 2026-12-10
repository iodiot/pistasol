"""Draws a city pack's courts over the PNOA aerial photo, to check them by eye and place courts the map lacks.

    cd pipeline && uv run --with pillow python ../tools/court_photo.py barcelona way/198347641 [club ...] \
        [--at lon,lat] [--margin m] [--add x,y,bearing ...] [--split id:AxB] [--out photo.png]

Courts of the named clubs are outlined in red with their number and index; other courts nearby in orange. A grid
marks every 10 m, labelled in metres east and north of the picture's south-west corner, so a court seen on the photo
can be placed with --add x,y,bearing (its centre in those metres and the compass bearing of its long side). Added
courts are drawn in cyan and printed as override entries. Photo: PNOA, © Instituto Geográfico Nacional (CC BY 4.0).
"""
from __future__ import annotations

import argparse
import io
import json
import math
import sqlite3
import sys
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from shapely.affinity import rotate
from shapely.geometry import Point, box, shape

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "pipeline"))
from padelpack.geo import to_metric, to_wgs84  # noqa: E402

WMS = ("https://www.ign.es/wms-inspire/pnoa-ma?SERVICE=WMS&REQUEST=GetMap&VERSION=1.3.0&LAYERS=OI.OrthoimageCoverage"
       "&STYLES=&CRS=EPSG:25831&BBOX={x0},{y0},{x1},{y1}&WIDTH={w}&HEIGHT={h}&FORMAT=image/jpeg")
M_PER_PX = 0.15
MARGIN_M = 30


def court_rect(x: float, y: float, bearing: float):
    """A 20 x 10 m court centred at metric x, y with its long side at compass `bearing`."""
    return rotate(box(x - 5, y - 10, x + 5, y + 10), -bearing, origin=(x, y))


def split_block(poly, n_along: int, n_across: int) -> list[tuple[float, float, float]]:
    """Centres and bearings of the courts in a mapped block holding a grid of courts."""
    rect = poly.minimum_rotated_rectangle
    c = list(rect.exterior.coords)[:4]
    e1 = (c[1][0] - c[0][0], c[1][1] - c[0][1])
    e2 = (c[3][0] - c[0][0], c[3][1] - c[0][1])
    if math.hypot(*e1) < math.hypot(*e2):
        e1, e2 = e2, e1          # e1 runs down the block's long side
    cell1, cell2 = math.hypot(*e1) / n_along, math.hypot(*e2) / n_across
    long_side = e1 if cell1 >= cell2 else e2
    bearing = math.degrees(math.atan2(long_side[0], long_side[1])) % 180
    o = (rect.centroid.x - e1[0] / 2 - e2[0] / 2, rect.centroid.y - e1[1] / 2 - e2[1] / 2)
    out = []
    for i in range(n_along):
        for j in range(n_across):
            fa, fb = (i + 0.5) / n_along, (j + 0.5) / n_across
            out.append((o[0] + e1[0] * fa + e2[0] * fb, o[1] + e1[1] * fa + e2[1] * fb, bearing))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("city")
    ap.add_argument("clubs", nargs="*")
    ap.add_argument("--at", help="lon,lat to centre the photo on, instead of clubs")
    ap.add_argument("--add", action="append", default=[], help="x,y,bearing in the picture's metres")
    ap.add_argument("--split", action="append", default=[],
                    help="court_id:ALONGxACROSS, a mapped block cut into courts, ALONG of them down its long side")
    ap.add_argument("--margin", type=float, default=MARGIN_M, help="metres of photo around the courts")
    ap.add_argument("--out", default="court-photo.png")
    args = ap.parse_args()

    db = sqlite3.connect(ROOT / "build" / args.city / "pack.sqlite")
    rows = db.execute("SELECT id, club_id, polygon_geojson, lon, lat, number, number_estimated FROM courts").fetchall()
    if args.at:
        lon, lat = (float(v) for v in args.at.split(","))
        pts = [to_metric(Point(lon, lat))]
    else:
        ours = [r for r in rows if r[1] in args.clubs]
        if not ours:
            sys.exit("no courts for those clubs")
        pts = [to_metric(Point(r[3], r[4])) for r in ours]
    x0 = math.floor(min(p.x for p in pts) - args.margin)
    y0 = math.floor(min(p.y for p in pts) - args.margin)
    x1 = math.ceil(max(p.x for p in pts) + args.margin)
    y1 = math.ceil(max(p.y for p in pts) + args.margin)
    w, h = round((x1 - x0) / M_PER_PX), round((y1 - y0) / M_PER_PX)
    req = urllib.request.Request(WMS.format(x0=x0, y0=y0, x1=x1, y1=y1, w=w, h=h),
                                 headers={"User-Agent": "padelpack-court-photo"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        img = Image.open(io.BytesIO(resp.read())).convert("RGB")
    draw = ImageDraw.Draw(img)
    font = ImageFont.load_default(size=max(14, w // 60))

    def px(x, y):
        return ((x - x0) / M_PER_PX, (y1 - y) / M_PER_PX)

    for gx in range(0, x1 - x0 + 1, 10):
        draw.line([px(x0 + gx, y0), px(x0 + gx, y1)], fill=(255, 255, 255), width=1)
        draw.text(px(x0 + gx + 0.5, y1 - 1), str(gx), fill=(255, 255, 0), font=font)
    for gy in range(0, y1 - y0 + 1, 10):
        draw.line([px(x0, y0 + gy), px(x1, y0 + gy)], fill=(255, 255, 255), width=1)
        draw.text(px(x0 + 0.5, y0 + gy + 2), str(gy), fill=(255, 255, 0), font=font)

    bbox = box(x0, y0, x1, y1)
    for i, r in enumerate(rows):
        if not r[2]:
            continue
        poly = to_metric(shape(json.loads(r[2])))
        if not poly.intersects(bbox):
            continue
        mine = r[1] in args.clubs
        colour = (255, 40, 40) if mine else (255, 160, 0)
        draw.line([px(*c) for c in poly.exterior.coords], fill=colour, width=3)
        c = poly.centroid
        label = f"{r[5] or '-'}{'~' if r[6] else ''}"
        if mine:
            draw.text(px(c.x - 2, c.y + 1), label, fill=colour, font=font)
        print(f"{r[0]}  club {r[1]}  centre {c.x - x0:.1f},{c.y - y0:.1f}  number {label}")
    by_id = {r[0]: r for r in rows}
    for spec in args.split:
        cid, grid = spec.rsplit(":", 1)
        n_along, n_across = (int(v) for v in grid.split("x"))
        for x, y, b in split_block(to_metric(shape(json.loads(by_id[cid][2]))), n_along, n_across):
            args.add.append(f"{x - x0:.1f},{y - y0:.1f},{b:.0f}")
    for a in args.add:
        ax, ay, ab = (float(v) for v in a.split(","))
        rect = court_rect(x0 + ax, y0 + ay, ab)
        draw.line([px(*c) for c in rect.exterior.coords], fill=(0, 230, 255), width=3)
        centre = to_wgs84(Point(x0 + ax, y0 + ay))
        print(json.dumps({"lon": round(centre.x, 7), "lat": round(centre.y, 7), "bearing_deg": ab}))
    img.save(args.out)
    print(f"picture {w}x{h} px, {M_PER_PX} m/px, south-west corner EPSG:25831 {x0},{y0} -> {args.out}")


if __name__ == "__main__":
    main()
