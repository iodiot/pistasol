"""Geometry helpers. All measuring happens in EPSG:25831 (ETRS89 / UTM 31N), whose north is not true north: in Madrid,
well west of its zone, the two are more than four degrees apart. Bearings are the grid's until a pack is written."""
from __future__ import annotations

import math
from dataclasses import dataclass

from pyproj import Transformer
from shapely.geometry import Point, Polygon
from shapely.geometry.base import BaseGeometry
import shapely

METRIC_CRS = "EPSG:25831"
_TO_METRIC = Transformer.from_crs("EPSG:4326", METRIC_CRS, always_xy=True)
_TO_WGS84 = Transformer.from_crs(METRIC_CRS, "EPSG:4326", always_xy=True)

COURT_LENGTH_RANGE = (16.0, 25.0)
COURT_WIDTH_RANGE = (8.0, 13.0)


def _xy(transformer: Transformer, coords):
    import numpy as np
    x, y = transformer.transform(coords[:, 0], coords[:, 1])
    return np.column_stack([x, y])


def to_metric(geom: BaseGeometry) -> BaseGeometry:
    return shapely.transform(geom, lambda xy: _xy(_TO_METRIC, xy))


def to_wgs84(geom: BaseGeometry) -> BaseGeometry:
    return shapely.transform(geom, lambda xy: _xy(_TO_WGS84, xy))


def _north_on_grid(at: Point) -> float:
    """The grid bearing of true north at a place (lon, lat)."""
    a, b = to_metric(at), to_metric(Point(at.x, at.y + 1e-4))
    return math.degrees(math.atan2(b.x - a.x, b.y - a.y))


def true_bearing(grid_deg: float, at: Point) -> float:
    """A long side's bearing from true north, [0, 180), of one measured on the grid at a place (lon, lat)."""
    return (grid_deg - _north_on_grid(at)) % 180.0


def grid_bearing(true_deg: float, at: Point) -> float:
    """The other way round: a bearing from true north, such as the app's, as one on the grid."""
    return (true_deg + _north_on_grid(at)) % 180.0


@dataclass(frozen=True)
class CourtFit:
    length_m: float
    width_m: float
    bearing_deg: float  # [0, 180): grid azimuth of the long axis, from end A towards end B
    end_a: Point
    end_b: Point


def fit_court(polygon_m: Polygon) -> CourtFit:
    rectangle = polygon_m.minimum_rotated_rectangle
    corners = list(rectangle.exterior.coords)[:4]
    sides = [(corners[i], corners[(i + 1) % 4]) for i in range(4)]
    lengths = [math.dist(a, b) for a, b in sides]
    long_index = max(range(4), key=lambda i: lengths[i])
    (x1, y1), (x2, y2) = sides[long_index]
    length, width = lengths[long_index], lengths[(long_index + 1) % 4]

    bearing = math.degrees(math.atan2(x2 - x1, y2 - y1)) % 180.0
    if bearing >= 179.999:
        bearing = 0.0

    centre = rectangle.centroid
    b = math.radians(bearing)
    half = length / 2
    end_b = Point(centre.x + math.sin(b) * half, centre.y + math.cos(b) * half)
    end_a = Point(centre.x - math.sin(b) * half, centre.y - math.cos(b) * half)
    return CourtFit(length, width, bearing, end_a, end_b)


def is_plausible_court(fit: CourtFit) -> bool:
    return (COURT_LENGTH_RANGE[0] <= fit.length_m <= COURT_LENGTH_RANGE[1]
            and COURT_WIDTH_RANGE[0] <= fit.width_m <= COURT_WIDTH_RANGE[1])
