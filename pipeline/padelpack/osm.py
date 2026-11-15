"""Reads an OSM file (pbf or xml) and returns the raw features the pack needs."""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import osmium
import shapely
from shapely.geometry import box
from shapely.geometry.base import BaseGeometry

from .city import CityConfig

CLUB_LEISURE = {"sports_centre", "club", "sports_hall"}
STOP_RAILWAY = {"station", "subway_entrance", "tram_stop", "halt"}
PARKING = {"parking", "bicycle_parking"}


@dataclass(frozen=True)
class RawFeature:
    osm_id: str  # "way/123", "relation/9", "node/5"
    geom: BaseGeometry  # WGS84
    tags: dict[str, str]


@dataclass
class RawFeatures:
    boundary: BaseGeometry
    courts: list[RawFeature] = field(default_factory=list)
    club_areas: list[RawFeature] = field(default_factory=list)
    buildings: list[RawFeature] = field(default_factory=list)
    stops: list[RawFeature] = field(default_factory=list)
    parking: list[RawFeature] = field(default_factory=list)


def _sports(tags: dict[str, str]) -> set[str]:
    return {s.strip() for s in tags.get("sport", "").split(";") if s.strip()}


def is_court(tags: dict[str, str]) -> bool:
    return "padel" in _sports(tags) and tags.get("leisure", "pitch") == "pitch"


def is_club_area(tags: dict[str, str]) -> bool:
    return tags.get("leisure") in CLUB_LEISURE or tags.get("club") == "sport"


def is_building(tags: dict[str, str]) -> bool:
    if tags.get("building", "no") != "no":
        return True
    return "building:part" in tags and ("height" in tags or "building:levels" in tags)


def is_stop(tags: dict[str, str]) -> bool:
    return (tags.get("railway") in STOP_RAILWAY
            or tags.get("highway") == "bus_stop"
            or (tags.get("public_transport") in ("platform", "stop_position") and tags.get("bus") == "yes")
            or tags.get("amenity") == "bicycle_rental")


def is_parking(tags: dict[str, str]) -> bool:
    return tags.get("amenity") in PARKING


class _Handler(osmium.SimpleHandler):
    def __init__(self, city: CityConfig):
        super().__init__()
        self.city = city
        self.bbox = box(*city.bbox)
        self.wkb = osmium.geom.WKBFactory()
        self.boundary: BaseGeometry | None = None
        self.out: dict[str, list[RawFeature]] = {k: [] for k in ("courts", "club_areas", "buildings", "stops", "parking")}

    def _classify(self, tags: dict[str, str]) -> list[str]:
        kinds = []
        if is_court(tags):
            kinds.append("courts")
        elif is_club_area(tags):
            kinds.append("club_areas")
        if is_building(tags):
            kinds.append("buildings")
        if is_stop(tags):
            kinds.append("stops")
        if is_parking(tags):
            kinds.append("parking")
        return kinds

    def _add(self, kinds: list[str], osm_id: str, geom: BaseGeometry, tags: dict[str, str]) -> None:
        if not geom.intersects(self.bbox):
            return
        for kind in kinds:
            self.out[kind].append(RawFeature(osm_id, geom, tags))

    def node(self, n):
        if not n.tags:
            return
        tags = {t.k: t.v for t in n.tags}
        kinds = [k for k in self._classify(tags) if k != "buildings"]
        if kinds:
            self._add(kinds, f"node/{n.id}", shapely.from_wkb(self.wkb.create_point(n)), tags)

    def area(self, a):
        tags = {t.k: t.v for t in a.tags}
        osm_id = f"{'way' if a.from_way() else 'relation'}/{a.orig_id()}"
        if not a.from_way() and a.orig_id() == self.city.boundary_relation_id:
            self.boundary = shapely.from_wkb(self.wkb.create_multipolygon(a))
            return
        kinds = self._classify(tags)
        if not kinds:
            return
        try:
            geom = shapely.from_wkb(self.wkb.create_multipolygon(a))
        except RuntimeError:
            return
        if len(geom.geoms) == 1:
            geom = geom.geoms[0]
        self._add(kinds, osm_id, geom, tags)


def extract(path: Path, city: CityConfig) -> RawFeatures:
    handler = _Handler(city)
    handler.apply_file(str(path), locations=True)
    if handler.boundary is None:
        raise ValueError(f"boundary relation {city.boundary_relation_id} not found in {path}")
    boundary = handler.boundary
    shapely.prepare(boundary)
    inside = lambda fs: [f for f in fs if boundary.intersects(f.geom)]  # noqa: E731
    return RawFeatures(boundary=boundary, **{k: inside(v) for k, v in handler.out.items()})
