"""Where shade matters: the ground around courts that a building or tree shadow can reach."""
from __future__ import annotations

from shapely.geometry.base import BaseGeometry
from shapely.ops import unary_union

from .geo import to_metric, to_wgs84

# The app cuts shadows at this length, so nothing farther from a court can shade it.
COURT_SHADE_RADIUS_M = 300.0


def court_shade_area(courts, radius_m: float = COURT_SHADE_RADIUS_M) -> BaseGeometry:
    """Union of circles of radius_m around each court's centre, in WGS84."""
    return to_wgs84(unary_union([to_metric(c.centroid).buffer(radius_m) for c in courts]))
