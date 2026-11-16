"""Transit, bike and parking points near courts."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

from shapely.geometry import Point

from .osm import RawFeature, RawFeatures

TransitKind = Literal["metro", "rail", "tram", "bus", "bicing", "parking", "bike_parking"]


@dataclass(frozen=True)
class TransitPoint:
    id: str
    kind: TransitKind
    name: str | None
    point: Point  # WGS84
    lines: str | None


def _stop_kind(tags: dict[str, str]) -> TransitKind | None:
    railway = tags.get("railway")
    if railway == "subway_entrance" or (railway == "station" and (tags.get("station") == "subway" or tags.get("subway") == "yes")):
        return "metro"
    if railway in ("station", "halt"):
        return "rail"
    if railway == "tram_stop":
        return "tram"
    if tags.get("amenity") == "bicycle_rental":
        return "bicing"
    if tags.get("highway") == "bus_stop" or tags.get("bus") == "yes":
        return "bus"
    return None


def _point(f: RawFeature, kind: TransitKind) -> TransitPoint:
    geom = f.geom if f.geom.geom_type == "Point" else f.geom.representative_point()
    return TransitPoint(f.osm_id, kind, f.tags.get("name"), geom, f.tags.get("route_ref"))


def transit_points(raw: RawFeatures) -> list[TransitPoint]:
    points = []
    for f in raw.stops:
        kind = _stop_kind(f.tags)
        if kind:
            points.append(_point(f, kind))
    for f in raw.parking:
        points.append(_point(f, "bike_parking" if f.tags.get("amenity") == "bicycle_parking" else "parking"))
    return points
