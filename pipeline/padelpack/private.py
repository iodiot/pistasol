"""Courts people cannot book: a court tagged private at a club with no name, and the one or two unnamed courts that
stand inside a housing estate (in Madrid, hundreds of residents' courts are mapped). A club named in OSM or in the
overrides keeps every court, so naming a club brings it back."""
from __future__ import annotations

import shapely
from shapely.strtree import STRtree

from .clubs import Club
from .courts import Court
from .geo import to_metric
from .osm import RawFeature

PRIVATE_ACCESS = {"private", "residents", "no"}
# a residents' estate has one court, sometimes two; a sports place squeezed among houses has more
ESTATE_MAX_COURTS = 2


def drop_private(courts: list[Court], clubs: list[Club], residential: list[RawFeature]) -> tuple[list[Court], list[Club], int]:
    by_id = {c.id: c for c in courts}
    estates = [to_metric(r.geom) for r in residential]
    tree = STRtree(estates) if estates else None

    def in_estate(court: Court) -> bool:
        if tree is None:
            return False
        p = to_metric(court.centroid)
        return any(estates[int(i)].contains(p) for i in tree.query(p))

    dropped: set[str] = set()
    for club in clubs:
        if club.name:
            continue
        members = [by_id[cid] for cid in club.court_ids if cid in by_id]
        if len(members) <= ESTATE_MAX_COURTS and members and all(in_estate(c) for c in members):
            dropped.update(c.id for c in members)
        else:
            dropped.update(c.id for c in members if (c.access or "").lower() in PRIVATE_ACCESS)
    kept_clubs = []
    for club in clubs:
        club.court_ids = [cid for cid in club.court_ids if cid not in dropped]
        if club.court_ids:
            kept_clubs.append(club)
    return [c for c in courts if c.id not in dropped], kept_clubs, len(dropped)
