"""Residents' courts: the one or two unnamed courts that stand inside a housing estate (in Madrid, hundreds are
mapped) are marked private, as the ones mapped so already are. They stay on the map: the people who live there
play on them."""
from __future__ import annotations

from shapely.strtree import STRtree

from .clubs import Club
from .courts import Court
from .geo import to_metric
from .osm import RawFeature

# a residents' estate has one court, sometimes two; a sports place squeezed among houses has more
ESTATE_MAX_COURTS = 2


def mark_private(courts: list[Court], clubs: list[Club], residential: list[RawFeature]) -> int:
    """Marks the estates' courts whose access is not mapped; returns how many."""
    if not residential:
        return 0
    by_id = {c.id: c for c in courts}
    estates = [to_metric(r.geom) for r in residential]
    tree = STRtree(estates)

    def in_estate(court: Court) -> bool:
        p = to_metric(court.centroid)
        return any(estates[int(i)].contains(p) for i in tree.query(p))

    marked = 0
    for club in clubs:
        members = [by_id[cid] for cid in club.court_ids if cid in by_id]
        if club.name or len(members) > ESTATE_MAX_COURTS or not all(in_estate(c) for c in members):
            continue
        for c in members:
            if not c.access:
                c.access = "private"
                marked += 1
    return marked
