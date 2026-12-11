"""Where a city's aerial photo comes from."""


def photo_url(cfg: dict, x0, y0, x1, y1, w, h) -> str:
    """The aerial photo over a box of EPSG:25831: the city's own (`photo` in city.json), which may be newer, or PNOA."""
    photo = cfg.get("photo", {"wms": "https://www.ign.es/wms-inspire/pnoa-ma", "layer": "OI.OrthoimageCoverage"})
    return (f"{photo['wms']}?SERVICE=WMS&REQUEST=GetMap&VERSION=1.3.0&LAYERS={photo['layer']}&STYLES=&CRS=EPSG:25831"
            f"&BBOX={x0},{y0},{x1},{y1}&WIDTH={w}&HEIGHT={h}&FORMAT=image/jpeg")
