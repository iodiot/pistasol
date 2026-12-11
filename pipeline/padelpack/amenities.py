"""What is around each club (OSM, within 150 m) and on site (overrides)."""
from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass
from typing import Literal

from shapely.geometry import MultiPoint, Point
from shapely.strtree import STRtree

from .clubs import Club
from .courts import Court
from .geo import to_metric
from .osm import RawFeature, RawFeatures
from .transit import _stop_kind

RADIUS_M = 150.0


@dataclass(frozen=True)
class Amenity:
    club_id: str
    kind: str
    count: int
    nearest_m: float
    source: Literal["osm", "override"]


def amenity_kind(tags: dict[str, str]) -> str | None:
    amenity = tags.get("amenity")
    if amenity == "parking":
        return "car_parking"
    if amenity == "bicycle_parking":
        return "bike_parking"
    if amenity == "bicycle_rental":
        return "bicing" if "bicing" in tags.get("network", "").lower() else None
    if amenity in ("cafe", "restaurant", "bar", "drinking_water", "toilets"):
        return amenity
    if amenity == "charging_station":
        return "ev_charging"
    if tags.get("leisure") == "fitness_centre":
        return "fitness"
    if tags.get("shop") == "sports":
        return "sports_shop"
    stop = _stop_kind(tags)
    return stop if stop in ("metro", "bus", "tram", "rail") else None


def _point(f: RawFeature) -> Point:
    return f.geom if f.geom.geom_type == "Point" else f.geom.representative_point()


def build_amenities(clubs: list[Club], raw: RawFeatures, courts: Sequence[Court] = ()) -> list[Amenity]:
    """`courts`: near a club is near its courts, which can be far from the middle of its grounds."""
    where = {c.id: c.centroid for c in courts}
    pois: list[tuple[str, Point]] = []
    seen: set[str] = set()
    for f in [*raw.amenities, *raw.parking, *raw.stops]:
        kind = amenity_kind(f.tags)
        if kind and f.osm_id not in seen:
            seen.add(f.osm_id)
            pois.append((kind, to_metric(_point(f))))
    tree = STRtree([p for _, p in pois]) if pois else None

    rows: list[Amenity] = []
    for club in clubs:
        its = [where[cid] for cid in club.court_ids if cid in where]
        centre = to_metric(MultiPoint(its) if its else club.centroid)
        found: dict[str, list[float]] = {}
        if tree is not None:
            for i in tree.query(centre.buffer(RADIUS_M)):
                kind, p = pois[int(i)]
                d = centre.distance(p)
                if d <= RADIUS_M:
                    found.setdefault(kind, []).append(d)
        rows += [Amenity(club.id, k, len(ds), round(min(ds), 1), "osm") for k, ds in sorted(found.items())]
        rows += [Amenity(club.id, k, 1, 0.0, "override") for k, v in sorted(club.on_site.items()) if v]
    return rows
