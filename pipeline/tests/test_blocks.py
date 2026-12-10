"""A mapped outline holding several courts side by side is cut into those courts."""
import pytest
from shapely.affinity import rotate
from shapely.geometry import Point, Polygon, box

from padelpack.courts import Court, split_blocks
from padelpack.geo import fit_court, is_plausible_court, to_metric, to_wgs84

ORIGIN = to_metric(Point(2.15, 41.38))


def _mapped(id_, length, width, bearing=0.0, shape=None, number=None):
    """An outline `length` x `width` m with its long side at compass `bearing` (or the given metric shape)."""
    x, y = ORIGIN.x, ORIGIN.y
    poly_m = shape or rotate(box(x - width / 2, y - length / 2, x + width / 2, y + length / 2), -bearing, origin=(x, y))
    fit = fit_court(poly_m)
    poly = to_wgs84(poly_m)
    return Court(id=id_, polygon=poly, centroid=poly.centroid, bearing_deg=fit.bearing_deg, length_m=fit.length_m,
                 width_m=fit.width_m, plausible=is_plausible_court(fit), surface="artificial_turf", lit=True,
                 indoor=None, covered=None, access=None, fee=None, name=None, number=number)


def _axis(a, b):
    d = abs(a - b) % 180
    return min(d, 180 - d)


def test_a_row_of_three_courts_side_by_side():
    # 34 m long, 20 m deep: three courts running across the block
    parts = split_blocks([_mapped("way/1", 34, 20, bearing=0)])
    assert [c.id for c in parts] == ["way/1#1", "way/1#2", "way/1#3"]
    assert all(_axis(c.bearing_deg, 90) < 1 and c.plausible for c in parts)
    assert all(c.surface == "artificial_turf" and c.lit for c in parts)       # the block's tags carry over
    ys = sorted(to_metric(c.centroid).y - ORIGIN.y for c in parts)
    assert ys == pytest.approx([-34 / 3, 0, 34 / 3], abs=0.1)


def test_two_by_two():
    # 41 m long, 20 m deep: two courts end to end, two rows side by side
    parts = split_blocks([_mapped("way/1", 41, 20, bearing=0)])
    assert len(parts) == 4
    assert all(_axis(c.bearing_deg, 0) < 1 for c in parts)


def test_a_long_row_of_six():
    parts = split_blocks([_mapped("way/1", 63.6, 19.9, bearing=90)])
    assert len(parts) == 6 and all(_axis(c.bearing_deg, 0) < 1 for c in parts)


@pytest.mark.parametrize("length, width", [(20, 10), (18.3, 17.1), (37, 17), (64, 17.4)])
def test_what_is_not_a_grid_of_courts_stays_as_mapped(length, width):
    court = _mapped("way/1", length, width)
    assert split_blocks([court]) == [court]


def test_an_outline_that_is_not_a_rectangle_stays_as_mapped():
    x, y = ORIGIN.x, ORIGIN.y
    ell = Polygon([(x, y), (x + 34, y), (x + 34, y + 20), (x + 17, y + 20), (x + 17, y + 10), (x, y + 10)])
    court = _mapped("way/1", 0, 0, shape=ell)
    assert split_blocks([court]) == [court]


def test_a_numbered_court_is_never_cut():
    court = _mapped("way/1", 34, 20, number="3")
    assert split_blocks([court]) == [court]
