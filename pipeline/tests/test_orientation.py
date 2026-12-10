"""Courts whose mapped shape is not a single court still get an orientation, from that shape or their neighbours."""
import math

import pytest
from shapely.affinity import rotate
from shapely.geometry import Point, box

from padelpack.courts import Court, infer_orientations
from padelpack.geo import fit_court, is_plausible_court, to_metric, to_wgs84

ORIGIN = to_metric(Point(2.15, 41.38))


def _court(id_, length, width, bearing, dx=0.0, dy=0.0):
    """A mapped rectangle `length` x `width` m whose long side points at compass `bearing`, dx/dy m from the origin."""
    x, y = ORIGIN.x + dx, ORIGIN.y + dy
    rect = box(x - width / 2, y - length / 2, x + width / 2, y + length / 2)   # long side north-south
    poly_m = rotate(rect, -bearing, origin=(x, y))
    fit = fit_court(poly_m)
    poly = to_wgs84(poly_m)
    return Court(id=id_, polygon=poly, centroid=poly.centroid, bearing_deg=fit.bearing_deg, length_m=fit.length_m,
                 width_m=fit.width_m, plausible=is_plausible_court(fit), surface=None, lit=None, indoor=None,
                 covered=None, access=None, fee=None, name=None)


def _point_court(id_, dx=0.0, dy=0.0):
    return Court(id=id_, polygon=None, centroid=to_wgs84(Point(ORIGIN.x + dx, ORIGIN.y + dy)), bearing_deg=None,
                 length_m=None, width_m=None, plausible=False, surface=None, lit=None, indoor=None, covered=None,
                 access=None, fee=None, name=None)


def _by_id(courts):
    return {c.id: c for c in courts}


def _same_axis(a, b):
    d = abs(a - b) % 180
    return min(d, 180 - d) < 2


def test_a_real_court_is_left_alone():
    out = _by_id(infer_orientations([_court("c", 20, 10, 30)]))
    assert out["c"].plausible and _same_axis(out["c"].bearing_deg, 30)
    assert out["c"].length_m == pytest.approx(20, abs=0.5)


def test_a_block_of_courts_side_by_side_runs_across_the_block():
    # four courts side by side: 40 m along the block, 20 m deep; each court's long side is the block's short one
    out = _by_id(infer_orientations([_court("block", 41, 20, 60)]))
    c = out["block"]
    assert c.plausible and _same_axis(c.bearing_deg, 150)
    assert (c.length_m, c.width_m) == (20.0, 10.0)


def test_a_narrow_or_half_mapped_court_follows_its_long_side():
    out = _by_id(infer_orientations([_court("narrow", 13.5, 6, 30)]))
    c = out["narrow"]
    assert c.plausible and _same_axis(c.bearing_deg, 30)
    assert (c.length_m, c.width_m) == (20.0, 10.0)


def test_a_square_takes_its_neighbours_orientation():
    courts = [_court("square", 18, 17.5, 135), _court("next", 20, 10, 45, dx=25)]
    c = _by_id(infer_orientations(courts))["square"]
    assert c.plausible and _same_axis(c.bearing_deg, 45)


def test_a_point_court_takes_its_neighbours_orientation():
    courts = [_point_court("pt"), _court("next", 20, 10, 110, dy=40)]
    c = _by_id(infer_orientations(courts))["pt"]
    assert c.plausible and _same_axis(c.bearing_deg, 110)


def test_a_lone_square_or_point_stays_unknown():
    far = 5000
    out = _by_id(infer_orientations([_court("square", 18, 17.5, 135), _point_court("pt", dx=far),
                                     _court("next", 20, 10, 45, dy=-far)]))
    assert not out["square"].plausible and not out["pt"].plausible
    assert out["pt"].bearing_deg is None


def test_neighbours_count_only_within_reach():
    courts = [_court("square", 18, 17.5, 135), _court("next", 20, 10, 45, dx=250)]
    assert not _by_id(infer_orientations(courts))["square"].plausible
    assert math.isfinite(_by_id(infer_orientations(courts))["next"].bearing_deg)
