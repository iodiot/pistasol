"""Reads an OSM file (pbf or xml) and returns the raw features the pack needs."""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import re

import osmium
import shapely
from shapely.geometry import box
from shapely.geometry.base import BaseGeometry

from .city import CityConfig
from .geo import to_metric, to_wgs84
from .numbers import parse_levels, parse_metres

CLUB_LEISURE = {"sports_centre", "club", "sports_hall"}
# Named places courts often sit in, whose name tells people where the courts are.
NAMED_PLACE_LEISURE = {"sports_centre", "club", "sports_hall", "pitch", "stadium", "park", "golf_course",
                       "fitness_centre", "recreation_ground"}
NAMED_PLACE_AMENITY = {"school", "college", "university", "community_centre"}
STOP_RAILWAY = {"station", "subway_entrance", "tram_stop", "halt"}
PARKING = {"parking", "bicycle_parking"}
PADEL_NAME = re.compile(r"p[aà]d+el(?!l)", re.IGNORECASE)
NOT_A_CLUB_AMENITY = {"cafe", "restaurant", "bar", "pub", "fast_food", "parking", "bicycle_parking"}
AMENITY_TAGS = {"cafe", "restaurant", "bar", "drinking_water", "toilets", "charging_station"}
NOT_A_PITCH = ("shop", "club", "amenity", "building", "craft", "office")
# Buildings this far outside the city boundary still cast shade on courts near the border.
SHADE_MARGIN_M = 300.0


@dataclass(frozen=True)
class RawFeature:
    osm_id: str  # "way/123", "relation/9", "node/5"
    geom: BaseGeometry  # WGS84
    tags: dict[str, str]


@dataclass
class RawFeatures:
    boundary: BaseGeometry
    area: BaseGeometry | None = None  # boundary buffered by city.area_buffer_m: what the pack covers
    shade_area: BaseGeometry | None = None  # boundary buffered by SHADE_MARGIN_M, for buildings and trees
    courts: list[RawFeature] = field(default_factory=list)
    club_areas: list[RawFeature] = field(default_factory=list)
    buildings: list[RawFeature] = field(default_factory=list)
    stops: list[RawFeature] = field(default_factory=list)
    parking: list[RawFeature] = field(default_factory=list)
    amenities: list[RawFeature] = field(default_factory=list)
    padel_places: list[RawFeature] = field(default_factory=list)  # named padel clubs (often without mapped courts)
    named_places: list[RawFeature] = field(default_factory=list)  # named sports places, schools and parks
    residential: list[RawFeature] = field(default_factory=list)  # housing estates (landuse=residential)


def _sports(tags: dict[str, str]) -> set[str]:
    return {s.strip() for s in tags.get("sport", "").split(";") if s.strip()}


def is_court(tags: dict[str, str]) -> bool:
    if "padel" not in _sports(tags):
        return False
    if "leisure" in tags:
        return tags["leisure"] == "pitch"
    return not any(key in tags for key in NOT_A_PITCH)


def is_club_area(tags: dict[str, str]) -> bool:
    return tags.get("leisure") in CLUB_LEISURE or tags.get("club") == "sport"


def is_building(tags: dict[str, str]) -> bool:
    if tags.get("building", "no") != "no":
        return True
    if "building:part" not in tags:
        return False
    return parse_metres(tags.get("height")) is not None or parse_levels(tags.get("building:levels")) is not None


def is_stop(tags: dict[str, str]) -> bool:
    return (tags.get("railway") in STOP_RAILWAY
            or tags.get("highway") == "bus_stop"
            or (tags.get("public_transport") in ("platform", "stop_position") and tags.get("bus") == "yes")
            or tags.get("amenity") == "bicycle_rental")


def is_parking(tags: dict[str, str]) -> bool:
    return tags.get("amenity") in PARKING


def is_padel_place(tags: dict[str, str]) -> bool:
    """A named padel club or centre: name mentions padel (or sport=padel), and it is not a court, café, shop or office."""
    name = tags.get("name", "")
    if not name or is_court(tags):
        return False
    if tags.get("amenity") in NOT_A_CLUB_AMENITY or "shop" in tags or "office" in tags or "highway" in tags:
        return False
    return bool(PADEL_NAME.search(name)) or "padel" in _sports(tags)


def is_named_place(tags: dict[str, str]) -> bool:
    """A named sports place, school or park that courts can stand in."""
    if not tags.get("name"):
        return False
    return (tags.get("leisure") in NAMED_PLACE_LEISURE or tags.get("amenity") in NAMED_PLACE_AMENITY
            or tags.get("club") == "sport")


def is_amenity(tags: dict[str, str]) -> bool:
    return (tags.get("amenity") in AMENITY_TAGS or tags.get("leisure") == "fitness_centre"
            or tags.get("shop") == "sports")


class _Handler(osmium.SimpleHandler):
    def __init__(self, city: CityConfig):
        super().__init__()
        self.city = city
        self.bbox = box(*city.bbox)
        self.wkb = osmium.geom.WKBFactory()
        self.boundary: BaseGeometry | None = None
        self.out: dict[str, list[RawFeature]] = {k: [] for k in ("courts", "club_areas", "buildings", "stops", "parking", "amenities", "padel_places",
                                                        "named_places", "residential")}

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
        if is_amenity(tags):
            kinds.append("amenities")
        if is_padel_place(tags):
            kinds.append("padel_places")
        if is_named_place(tags) and not is_court(tags):
            kinds.append("named_places")
        if tags.get("landuse") == "residential":
            kinds.append("residential")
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
        kinds = [k for k in self._classify(tags) if k not in ("buildings", "club_areas", "residential")]   # a point cannot contain courts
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
    boundary_m = to_metric(boundary)
    area = to_wgs84(boundary_m.buffer(city.area_buffer_m)) if city.area_buffer_m > 0 else boundary
    shade_area = to_wgs84(boundary_m.buffer(city.area_buffer_m + SHADE_MARGIN_M))
    shapely.prepare(area)
    shapely.prepare(shade_area)
    out = {k: [f for f in v if area.intersects(f.geom)] for k, v in handler.out.items() if k != "buildings"}
    buildings = [f for f in handler.out["buildings"] if shade_area.intersects(f.geom)]
    return RawFeatures(boundary=boundary, area=area, shade_area=shade_area, buildings=buildings, **out)
