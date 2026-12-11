"""Court numbers: read from the map where a court carries one, and filled in for the rest of its club.

Clubs number their courts in rows: side by side, one row after another. The numbers mapped in a club decide which
way the count runs and where it starts; a club with none is counted west to east (or north to south), row after row.
Numbers worked out this way are marked estimated.
"""
from __future__ import annotations

import math

from .clubs import Club
from .courts import Court, court_number  # noqa: F401  (read in build_courts)
from .geo import to_metric

# two courts whose centres are this close along their length stand in the same row
ROW_TOLERANCE_M = 10.0


def _orders(courts: list[Court]) -> list[list[Court]]:
    """The ways a club may count its courts, the default (west to east, or north to south) first."""
    bearings = [c.bearing_deg for c in courts if c.bearing_deg is not None]
    # the courts' long axis, as an angle from north, folded to [0, 180)
    # (the mean of the doubled angles: 2 and 178 degrees are the same way, and their middle is 0, not 90)
    a = math.atan2(sum(math.sin(math.radians(2 * b)) for b in bearings), sum(math.cos(math.radians(2 * b)) for b in bearings)) / 2
    along = (math.sin(a), math.cos(a))      # east, north components of the long axis
    across = (along[1], -along[0])
    # point both axes the reading way: east first, otherwise south when the axis runs north-south
    def reading(v):
        x, y = v
        return v if (abs(x) > abs(y) + 1e-9 and x > 0) or (abs(x) <= abs(y) + 1e-9 and y < 0) else (-x, -y)
    along, across = reading(along), reading(across)
    pts = {c.id: to_metric(c.centroid) for c in courts}

    def coords(c, u, v):
        p = pts[c.id]
        return p.x * u[0] + p.y * u[1], p.x * v[0] + p.y * v[1]

    orders = []
    # rows of courts side by side: grouped along the courts' length, counted across them
    for row_axis, count_axis in ((along, across), (across, along)):
        for row_sign in (1, -1):
            for count_sign in (1, -1):
                ru = (row_axis[0] * row_sign, row_axis[1] * row_sign)
                cu = (count_axis[0] * count_sign, count_axis[1] * count_sign)
                placed = sorted(courts, key=lambda c: coords(c, ru, cu)[0])
                rows: list[list[Court]] = []
                for c in placed:
                    if rows and coords(c, ru, cu)[0] - coords(rows[-1][0], ru, cu)[0] <= ROW_TOLERANCE_M:
                        rows[-1].append(c)
                    else:
                        rows.append([c])
                orders.append([c for row in rows for c in sorted(row, key=lambda c: coords(c, ru, cu)[1])])
    # the default: rows across the courts' length, counted the reading way
    return [orders[0]] + orders[1:]


def _number_club(courts: list[Court]) -> None:
    known = {c.id: int(c.number) for c in courts if c.number and c.number.isdigit()}
    if len(courts) < 2 or len(known) == len(courts):
        return
    best, best_start, best_hits = None, 1, (-1, False)
    for order in _orders(courts):
        # the start that makes the most mapped numbers fall where the count puts them
        starts = {n - i for i, c in enumerate(order) if (n := known.get(c.id)) is not None} or {1}
        for start in sorted(starts):
            if start < 1:
                continue
            # the most mapped numbers in place; then a count from 1, as clubs number theirs
            hits = (sum(known.get(c.id) == start + i for i, c in enumerate(order)), start == 1)
            if best is None or hits > best_hits:
                best, best_start, best_hits = order, start, hits
    if best is None:
        best, best_start = _orders(courts)[0], 1
    taken = set(known.values())
    left = []
    for i, c in enumerate(best):
        if c.number:
            continue
        n = best_start + i
        if n in taken:
            left.append(c)
        else:
            c.number, c.number_estimated = str(n), True
            taken.add(n)
    n = 1
    for c in left:
        while n in taken:
            n += 1
        c.number, c.number_estimated = str(n), True
        taken.add(n)


def number_courts(courts: list[Court], clubs: list[Club]) -> list[Court]:
    by_id = {c.id: c for c in courts}
    for club in clubs:
        members = [by_id[cid] for cid in club.court_ids if cid in by_id and by_id[cid].polygon is not None]
        _number_club(members)
    return courts
