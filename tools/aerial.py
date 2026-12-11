"""A city's aerial photo."""
from __future__ import annotations

import io
import urllib.request

PNOA = {"wms": "https://www.ign.es/wms-inspire/pnoa-ma", "layer": "OI.OrthoimageCoverage"}
GRID = "EPSG:25831"


def photo_url(cfg: dict, x0, y0, x1, y1, w, h) -> str:
    """The aerial photo over a box of the photo's own system (EPSG:25831 unless city.json's `photo` says): the city's
    own photo, which may be newer, or PNOA."""
    photo = cfg.get("photo", PNOA)
    return (f"{photo['wms']}?SERVICE=WMS&REQUEST=GetMap&VERSION=1.3.0&LAYERS={photo['layer']}&STYLES="
            f"&CRS={photo.get('crs', GRID)}&BBOX={x0},{y0},{x1},{y1}&WIDTH={w}&HEIGHT={h}&FORMAT=image/jpeg")


def photo(cfg: dict, x0, y0, x1, y1, w, h, agent="pistasol-data-tool"):
    """The photo over a box of EPSG:25831, as a picture of w by h. A service that does not know that system (Portugal's)
    is asked in its own, for more around the box, and the picture is turned."""
    from PIL import Image

    def get(url):
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": agent}), timeout=60) as r:
            return Image.open(io.BytesIO(r.read())).convert("RGB")

    crs = cfg.get("photo", PNOA).get("crs", GRID)
    if crs == GRID:
        return get(photo_url(cfg, x0, y0, x1, y1, w, h))
    from pyproj import Transformer
    to = Transformer.from_crs(GRID, crs, always_xy=True)
    corners = [to.transform(x, y) for x, y in ((x0, y1), (x0, y0), (x1, y0), (x1, y1))]   # as Image.QUAD wants them
    xs, ys = [c[0] for c in corners], [c[1] for c in corners]
    bx0, by0, bx1, by1 = min(xs), min(ys), max(xs), max(ys)
    m = (x1 - x0) / w
    bw, bh = round((bx1 - bx0) / m), round((by1 - by0) / m)
    im = get(photo_url(cfg, bx0, by0, bx1, by1, bw, bh))
    quad = [v for x, y in corners for v in ((x - bx0) / (bx1 - bx0) * im.width, (by1 - y) / (by1 - by0) * im.height)]
    return im.transform((w, h), Image.QUAD, quad, Image.BICUBIC)
