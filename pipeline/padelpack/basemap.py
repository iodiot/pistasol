"""Exports basemap layers from an OSM file as GeoJSON sequences for tippecanoe."""
from __future__ import annotations

import json
from pathlib import Path

import osmium
import shapely
from shapely.geometry import LineString, Polygon, box, mapping
from shapely.geometry.base import BaseGeometry
from shapely.ops import linemerge, split, unary_union

from .city import CityConfig

LANDUSE = {"residential", "commercial", "industrial", "retail", "railway", "construction", "cemetery"}
GREEN_LANDUSE = {"forest", "grass", "meadow", "recreation_ground", "village_green", "allotments", "orchard", "vineyard"}
GREEN_LEISURE = {"park", "garden", "golf_course", "nature_reserve"}
GREEN_NATURAL = {"wood", "scrub", "heath", "grassland"}
MAJOR_ROADS = {"motorway", "trunk", "primary", "secondary", "tertiary"}
ROADS = MAJOR_ROADS | {"motorway_link", "trunk_link", "primary_link", "secondary_link", "residential", "unclassified",
                       "living_street", "pedestrian", "service", "footway", "cycleway", "path", "steps"}
PLACES = {"city", "town", "suburb", "quarter", "neighbourhood", "village"}
LAYERS = ("water", "landuse", "park", "building", "road", "place", "pitch")


def sea_polygons(coastlines: list[LineString], bbox: Polygon) -> BaseGeometry:
    """OSM coastlines have land on the left and water on the right."""
    if not coastlines:
        return Polygon()
    merged = linemerge(coastlines)
    lines = list(merged.geoms) if hasattr(merged, "geoms") else [merged]
    segments = [(a, b) for line in lines for a, b in zip(line.coords[:-1], line.coords[1:])]
    sea = []
    for piece in split(bbox, merged).geoms:
        p = piece.representative_point()
        (ax, ay), (bx, by) = min(segments, key=lambda s: LineString(s).distance(p))
        cross = (bx - ax) * (p.y - ay) - (by - ay) * (p.x - ax)
        if cross < 0:
            sea.append(piece)
    return unary_union(sea) if sea else Polygon()


class _Basemap(osmium.SimpleHandler):
    def __init__(self, bbox: Polygon, sinks: dict):
        super().__init__()
        self.bbox = bbox
        self.sinks = sinks
        self.wkb = osmium.geom.WKBFactory()
        self.coastlines: list[LineString] = []

    def _emit(self, layer: str, geom: BaseGeometry, props: dict, minzoom: int | None = None) -> None:
        if geom.is_empty or not geom.intersects(self.bbox):
            return
        feature = {"type": "Feature", "geometry": mapping(geom), "properties": props}
        if minzoom is not None:
            feature["tippecanoe"] = {"minzoom": minzoom}
        self.sinks[layer].write(json.dumps(feature, ensure_ascii=False) + "\n")

    def node(self, n):
        place = n.tags.get("place")
        if place in PLACES and n.tags.get("name"):
            self._emit("place", shapely.from_wkb(self.wkb.create_point(n)), {"class": place, "name": n.tags["name"]})

    def way(self, w):
        tags = w.tags
        hw = tags.get("highway")
        is_coast = tags.get("natural") == "coastline"
        if hw not in ROADS and not is_coast:
            return
        try:
            line = shapely.from_wkb(self.wkb.create_linestring(w))
        except RuntimeError:
            return
        if is_coast:
            self.coastlines.append(line)
            return
        self._emit("road", line, {"class": hw, "name": tags.get("name", "")}, None if hw in MAJOR_ROADS else 13)

    def area(self, a):
        t = {tag.k: tag.v for tag in a.tags}
        layer = props = None
        minzoom = None
        if t.get("building", "no") != "no":
            layer, props, minzoom = "building", {"class": t["building"]}, 13
        elif t.get("leisure") == "pitch":
            layer, props, minzoom = "pitch", {"sport": t.get("sport", "")}, 14
        elif t.get("natural") == "water" or t.get("waterway") == "riverbank" or t.get("landuse") == "reservoir":
            layer, props = "water", {"class": "water"}
        elif t.get("leisure") in GREEN_LEISURE or t.get("landuse") in GREEN_LANDUSE or t.get("natural") in GREEN_NATURAL:
            layer, props = "park", {"class": t.get("leisure") or t.get("landuse") or t.get("natural")}
        elif t.get("landuse") in LANDUSE:
            layer, props = "landuse", {"class": t["landuse"]}
        if layer is None:
            return
        try:
            geom = shapely.from_wkb(self.wkb.create_multipolygon(a))
        except RuntimeError:
            return
        self._emit(layer, geom, props, minzoom)


def export_layers(osm_path: Path, city: CityConfig, out_dir: Path) -> dict[str, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    paths = {layer: out_dir / f"{layer}.geojsonseq" for layer in LAYERS}
    sinks = {layer: open(path, "w", encoding="utf-8") for layer, path in paths.items()}
    try:
        bbox = box(*city.basemap_bbox)
        handler = _Basemap(bbox, sinks)
        handler.apply_file(str(osm_path), locations=True)
        sea = sea_polygons(handler.coastlines, bbox)
        if not sea.is_empty:
            handler._emit("water", sea, {"class": "sea"})
    finally:
        for sink in sinks.values():
            sink.close()
    return paths
