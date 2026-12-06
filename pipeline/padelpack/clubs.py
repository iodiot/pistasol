"""Groups courts into clubs: by enclosing club area, otherwise by proximity."""
from __future__ import annotations

from dataclasses import dataclass, field

from shapely.geometry import MultiPoint, Point
from shapely.strtree import STRtree

from .courts import Court
from .geo import to_metric
from .osm import RawFeature

CLUSTER_DISTANCE_M = 60.0


@dataclass
class Club:
    id: str
    name: str | None
    court_ids: list[str]
    centroid: Point  # WGS84
    address: str | None = None
    phone: str | None = None
    website: str | None = None
    opening_hours: str | None = None
    playtomic_url: str | None = None
    note: dict[str, str] | None = None
    verified: bool = False
    on_site: dict[str, bool] = field(default_factory=dict)  # showers, lockers… from overrides


def _address(tags: dict[str, str]) -> str | None:
    street, number = tags.get("addr:street"), tags.get("addr:housenumber")
    if not street:
        return None
    return f"{street} {number}" if number else street


def _club_from_area(area: RawFeature, courts: list[Court]) -> Club:
    t = area.tags
    return Club(
        id=area.osm_id,
        name=t.get("name") or next((c.name for c in courts if c.name), None),
        court_ids=[c.id for c in courts],
        centroid=area.geom.centroid,
        address=_address(t),
        phone=t.get("phone") or t.get("contact:phone"),
        website=t.get("website") or t.get("contact:website"),
        opening_hours=t.get("opening_hours"),
    )


def _clusters(courts: list[Court]) -> list[list[Court]]:
    points = [to_metric(c.centroid) for c in courts]
    parent = list(range(len(courts)))

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    tree = STRtree(points)
    for i, p in enumerate(points):
        for j in tree.query(p.buffer(CLUSTER_DISTANCE_M)):
            if j != i and p.distance(points[j]) <= CLUSTER_DISTANCE_M:
                parent[find(i)] = find(int(j))
    groups: dict[int, list[Court]] = {}
    for i, c in enumerate(courts):
        groups.setdefault(find(i), []).append(c)
    return list(groups.values())


NAME_RADIUS_M = 150.0


def _name_from_places(clubs: list[Club], places: list[RawFeature]) -> None:
    """Unnamed clubs take the name (and contacts) of the nearest named padel place within 150 m."""
    if not places:
        return
    pts = [to_metric(p.geom if p.geom.geom_type == "Point" else p.geom.representative_point()) for p in places]
    for club in clubs:
        if club.name:
            continue
        c = to_metric(club.centroid)
        best = min(range(len(places)), key=lambda i: pts[i].distance(c))
        if pts[best].distance(c) > NAME_RADIUS_M:
            continue
        t = places[best].tags
        club.name = t.get("name")
        club.website = club.website or t.get("website") or t.get("contact:website")
        club.phone = club.phone or t.get("phone") or t.get("contact:phone")
        club.opening_hours = club.opening_hours or t.get("opening_hours")
        club.address = club.address or _address(t)


def build_clubs(courts: list[Court], club_areas: list[RawFeature], padel_places: list[RawFeature] = ()) -> list[Club]:
    areas = sorted(club_areas, key=lambda a: a.geom.area)  # smallest enclosing area wins
    by_area: dict[str, list[Court]] = {}
    loose: list[Court] = []
    for court in courts:
        area = next((a for a in areas if a.geom.contains(court.centroid)), None)
        if area is None:
            loose.append(court)
        else:
            by_area.setdefault(area.osm_id, []).append(court)

    area_index = {a.osm_id: a for a in club_areas}
    clubs = [_club_from_area(area_index[aid], cs) for aid, cs in by_area.items()]
    unmapped = [c for c in loose if c.id.endswith("#court")]
    loose = [c for c in loose if not c.id.endswith("#court")]
    place_by_id = {p.osm_id: p for p in padel_places}
    for court in unmapped:
        place = place_by_id.get(court.id.removesuffix("#court"))
        t = place.tags if place else {}
        clubs.append(Club(id=court.id.removesuffix("#court"), name=court.name, court_ids=[court.id], centroid=court.centroid,
                          address=_address(t), phone=t.get("phone") or t.get("contact:phone"),
                          website=t.get("website") or t.get("contact:website"), opening_hours=t.get("opening_hours")))
    for group in _clusters(loose):
        group.sort(key=lambda c: c.id)
        centroid = MultiPoint([c.centroid for c in group]).centroid
        clubs.append(Club(id=f"cluster/{group[0].id}", name=next((c.name for c in group if c.name), None),
                          court_ids=[c.id for c in group], centroid=centroid))
    _name_from_places(clubs, list(padel_places))
    return sorted(clubs, key=lambda c: c.id)
