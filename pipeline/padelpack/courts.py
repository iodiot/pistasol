"""Court records: orientation, tags and indoor/roof detection."""
from __future__ import annotations

import math
import re
from collections.abc import Sequence
from dataclasses import dataclass, replace

from shapely.geometry import Point, Polygon
from shapely.strtree import STRtree

from .geo import fit_court, is_plausible_court, to_metric, to_wgs84
from .osm import RawFeatures

OVERLAP_SHARE = 0.5
# Building types that enclose a court. Others (residential, school, ...) usually carry a
# rooftop court, and a club outline tagged building=* is not an enclosure either.
ENCLOSING_BUILDINGS = {"yes", "sports_hall", "sports_centre", "hangar", "warehouse", "industrial",
                       "commercial", "retail", "hall", "stadium"}


def _encloses(tags: dict[str, str]) -> bool:
    if tags.get("club") or tags.get("leisure") in ("sports_centre", "club"):
        return False
    return tags.get("building") in ENCLOSING_BUILDINGS


@dataclass
class Court:
    id: str
    polygon: Polygon | None  # WGS84
    centroid: Point  # WGS84
    bearing_deg: float | None
    length_m: float | None
    width_m: float | None
    plausible: bool
    surface: str | None
    lit: bool | None
    indoor: bool | None
    covered: bool | None
    access: str | None
    fee: bool | None
    name: str | None
    verified: bool = False
    # the court's number at its club; estimated when worked out from its place rather than mapped
    number: str | None = None
    number_estimated: bool = False


NUMBER_TAGS = ("ref", "local_ref", "court:number")
# "3", "P3", "Pista 3", "Pàdel 4", "Court 1", "Cancha 2": a court's own number, not a year or a street number
_NUMBER = re.compile(r"^(?:(?:pista|pist|p|court|cancha|pàdel|padel|pádel)\s*)?(\d{1,2})$", re.IGNORECASE)


def court_number(tags: dict[str, str]) -> str | None:
    for key in NUMBER_TAGS + ("name",):
        value = tags.get(key)
        if value:
            m = _NUMBER.match(value.strip())
            if m:
                return str(int(m.group(1)))
    return None


def _yes_no(value: str | None) -> bool | None:
    if value is None:
        return None
    v = value.strip().lower()
    if v in ("yes", "true", "1"):
        return True
    if v in ("no", "false", "0"):
        return False
    return None


def _largest_polygon(geom) -> Polygon | None:
    if geom.geom_type == "Polygon":
        return geom
    if geom.geom_type == "MultiPolygon":
        return max(geom.geoms, key=lambda g: g.area)
    return None


PLACE_RADIUS_M = 150.0


def place_courts(raw: RawFeatures, courts: list[Court], photo: Sequence[Point] = ()) -> list[Court]:
    """One unmapped court for each named padel place with no mapped court within 150 m, so the club can be found.
    `photo`: where courts were seen on the aerial photo, as good as mapped. A club drawn as several places is one."""
    mapped = [to_metric(c.centroid) for c in courts] + [to_metric(p) for p in photo]
    placed: list[tuple[str, Point]] = []
    tree = STRtree(mapped) if mapped else None
    out = []
    for p in raw.padel_places:
        point = p.geom if p.geom.geom_type == "Point" else p.geom.representative_point()
        pm = to_metric(point)
        if tree is not None and any(mapped[int(i)].distance(pm) <= PLACE_RADIUS_M for i in tree.query(pm.buffer(PLACE_RADIUS_M))):
            continue
        name = p.tags.get("name", "")
        if any(name and n == name and q.distance(pm) <= PLACE_RADIUS_M for n, q in placed):
            continue
        placed.append((name, pm))
        out.append(Court(id=f"{p.osm_id}#court", polygon=None, centroid=point, bearing_deg=None, length_m=None,
                         width_m=None, plausible=False, surface=None, lit=None,
                         indoor=True if "indoor" in name.lower() else _yes_no(p.tags.get("indoor")),
                         covered=_yes_no(p.tags.get("covered")), access=p.tags.get("access"), fee=None, name=name))
    return out


def build_courts(raw: RawFeatures, photo: Sequence[Point] = ()) -> list[Court]:
    relevant = [b for b in raw.buildings if b.tags.get("building") == "roof" or _encloses(b.tags)]
    buildings_m = [to_metric(b.geom) for b in relevant]
    roofs = [b.tags.get("building") == "roof" for b in relevant]
    tree = STRtree(buildings_m)

    courts = []
    for f in raw.courts:
        polygon = _largest_polygon(f.geom)
        tags = f.tags
        indoor, covered = _yes_no(tags.get("indoor")), _yes_no(tags.get("covered"))
        bearing = length = width = None
        plausible = False
        if polygon is not None:
            poly_m = to_metric(polygon)
            fit = fit_court(poly_m)
            bearing, length, width = fit.bearing_deg, fit.length_m, fit.width_m
            plausible = is_plausible_court(fit)
            if indoor is None and covered is None:
                for i in tree.query(poly_m):
                    if buildings_m[i].intersection(poly_m).area >= OVERLAP_SHARE * poly_m.area:
                        if roofs[i]:
                            covered = True
                        else:
                            indoor = True
        elif indoor is None and covered is None:
            point_m = to_metric(f.geom.centroid)
            for i in tree.query(point_m):
                if buildings_m[i].contains(point_m):
                    if roofs[i]:
                        covered = True
                    else:
                        indoor = True
        courts.append(Court(
            id=f.osm_id, polygon=polygon,
            centroid=polygon.centroid if polygon is not None else f.geom.centroid,
            bearing_deg=bearing, length_m=length, width_m=width, plausible=plausible,
            surface=tags.get("surface"), lit=_yes_no(tags.get("lit")),
            indoor=indoor, covered=covered, access=tags.get("access"),
            fee=_yes_no(tags.get("fee")), name=tags.get("name"), number=court_number(tags)))
    return courts + place_courts(raw, courts, photo)


# A mapped shape this close to square says nothing about which way the court runs.
SQUARE_ASPECT = 1.25
# A shape at least this long holds several courts; this deep, they stand side by side across it.
BLOCK_MIN_LENGTH_M = 25.0
BLOCK_MIN_DEPTH_M = 15.0
# Courts of one club are almost always laid out parallel; a neighbour this close lends its orientation.
NEIGHBOUR_RADIUS_M = 200.0
NOMINAL_LENGTH_M, NOMINAL_WIDTH_M = 20.0, 10.0


def _shape_bearing(c: Court) -> float | None:
    """Orientation read from a mapped shape that is not a single court, or None when the shape cannot tell."""
    if c.polygon is None or c.bearing_deg is None or not c.length_m or not c.width_m:
        return None
    if c.length_m / c.width_m < SQUARE_ASPECT:
        return None
    if c.length_m >= BLOCK_MIN_LENGTH_M and c.width_m >= BLOCK_MIN_DEPTH_M:
        return (c.bearing_deg + 90.0) % 180.0
    return c.bearing_deg


def infer_orientations(courts: list[Court]) -> list[Court]:
    """Give every court the map draws an orientation where its shape or its neighbours tell it.

    A court's own shape may be a block of several courts, half a court or a narrow outline: the orientation
    comes from that shape. A square outline, or a court mapped as a point, takes the orientation of the
    nearest court within reach whose orientation is known. Such a court is then treated as a standard
    20 x 10 m court at its mapped centre (`plausible` set); a court nothing tells about stays unknown.
    """
    out = list(courts)
    for i, c in enumerate(out):
        if not c.plausible and (b := _shape_bearing(c)) is not None:
            out[i] = replace(c, bearing_deg=b, length_m=NOMINAL_LENGTH_M, width_m=NOMINAL_WIDTH_M, plausible=True)
    known = [c for c in out if c.plausible]
    if not known:
        return out
    points = [to_metric(c.centroid) for c in known]
    tree = STRtree(points)
    for i, c in enumerate(out):
        if c.plausible:
            continue
        here = to_metric(c.centroid)
        near = [int(j) for j in tree.query(here.buffer(NEIGHBOUR_RADIUS_M))]
        near = [j for j in near if points[j].distance(here) <= NEIGHBOUR_RADIUS_M]
        if not near:
            continue
        j = min(near, key=lambda k: points[k].distance(here))
        out[i] = replace(c, bearing_deg=known[j].bearing_deg, length_m=NOMINAL_LENGTH_M, width_m=NOMINAL_WIDTH_M,
                         plausible=True)
    return out


# A mapped outline can hold a grid of courts (a row side by side, or rows of them): cut into cells this size (a court
# and its share of the space around it), it becomes those courts. The outline must be close to a rectangle.
CELL_LONG_M = (18.0, 24.0)
CELL_SHORT_M = (9.0, 13.5)
CELL_IDEAL_M = (20.5, 11.0)
BLOCK_FILL = 0.85


def _block_grid(length: float, width: float) -> tuple[int, int] | None:
    """How many courts down the block's long side and across it, if its size is a grid of court cells."""
    best, best_err = None, None
    for n_along in range(1, 11):
        for n_across in range(1, 6):
            if n_along * n_across < 2:
                continue
            a, b = length / n_along, width / n_across
            long_, short = max(a, b), min(a, b)
            if not (CELL_LONG_M[0] <= long_ <= CELL_LONG_M[1] and CELL_SHORT_M[0] <= short <= CELL_SHORT_M[1]):
                continue
            err = abs(long_ - CELL_IDEAL_M[0]) + abs(short - CELL_IDEAL_M[1])
            if best_err is None or err < best_err:
                best, best_err = (n_along, n_across), err
    return best


def split_blocks(courts: list[Court]) -> list[Court]:
    """Mapped outlines that hold several courts, cut into those courts (ids get #1, #2, ...)."""
    out = []
    for c in courts:
        if c.polygon is None or c.number is not None:
            out.append(c)
            continue
        poly_m = to_metric(c.polygon)
        rect = poly_m.minimum_rotated_rectangle
        corners = list(rect.exterior.coords)[:4]
        e1 = (corners[1][0] - corners[0][0], corners[1][1] - corners[0][1])
        e2 = (corners[3][0] - corners[0][0], corners[3][1] - corners[0][1])
        if math.hypot(*e1) < math.hypot(*e2):
            e1, e2 = e2, e1
        length, width = math.hypot(*e1), math.hypot(*e2)
        grid = _block_grid(length, width) if rect.area > 0 and poly_m.area / rect.area >= BLOCK_FILL else None
        if grid is None:
            out.append(c)
            continue
        n_along, n_across = grid
        o = (corners[0][0], corners[0][1])
        k = 0
        for i in range(n_along):
            for j in range(n_across):
                def at(fa, fb):
                    return (o[0] + e1[0] * fa + e2[0] * fb, o[1] + e1[1] * fa + e2[1] * fb)
                cell = Polygon([at(i / n_along, j / n_across), at((i + 1) / n_along, j / n_across),
                                at((i + 1) / n_along, (j + 1) / n_across), at(i / n_along, (j + 1) / n_across)])
                fit = fit_court(cell)
                k += 1
                part = to_wgs84(cell)
                out.append(replace(c, id=f"{c.id}#{k}", polygon=part, centroid=part.centroid,
                                   bearing_deg=fit.bearing_deg, length_m=fit.length_m, width_m=fit.width_m,
                                   plausible=is_plausible_court(fit)))
    return out
