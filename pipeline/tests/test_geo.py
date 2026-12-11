import math

import pytest
from shapely.geometry import Point, Polygon

from padelpack.geo import fit_court, is_plausible_court, to_metric, to_wgs84


def rect(cx, cy, length, width, bearing):
    """Metric rectangle centred at (cx, cy), long axis along compass bearing (deg)."""
    b = math.radians(bearing)
    ax, ay = math.sin(b) * length / 2, math.cos(b) * length / 2      # along long axis
    px, py = math.cos(b) * width / 2, -math.sin(b) * width / 2       # perpendicular
    return Polygon([(cx - ax - px, cy - ay - py), (cx + ax - px, cy + ay - py),
                    (cx + ax + px, cy + ay + py), (cx - ax + px, cy - ay + py)])


def test_fit_north_south_court():
    f = fit_court(rect(0, 0, 20, 10, 0))
    assert f.length_m == pytest.approx(20, abs=0.01)
    assert f.width_m == pytest.approx(10, abs=0.01)
    assert f.bearing_deg == pytest.approx(0, abs=0.5)
    assert f.end_a.y < f.end_b.y


def test_fit_rotated_court():
    f = fit_court(rect(100, 200, 20, 10, 52))
    assert f.bearing_deg == pytest.approx(52, abs=0.5)
    assert f.end_b.x > f.end_a.x and f.end_b.y > f.end_a.y


def test_bearing_wraps_to_0_180():
    assert fit_court(rect(0, 0, 20, 10, 232)).bearing_deg == pytest.approx(52, abs=0.5)


def test_east_west_court_bearing_90():
    f = fit_court(rect(0, 0, 20, 10, 90))
    assert f.bearing_deg == pytest.approx(90, abs=0.5)
    assert f.end_a.x < f.end_b.x


def test_plausibility():
    assert is_plausible_court(fit_court(rect(0, 0, 20, 10, 0)))
    assert not is_plausible_court(fit_court(rect(0, 0, 40, 20, 0)))


def test_roundtrip_wgs84():
    p = Point(2.17, 41.39)
    assert to_wgs84(to_metric(p)).distance(p) < 1e-7


def test_bearings_are_turned_from_the_grids_north_to_true_north():
    from pyproj import Geod
    from padelpack.geo import grid_bearing, true_bearing
    geod = Geod(ellps="WGS84")
    # Barcelona, València, Madrid: ever further west of the grid's zone
    for lon, lat, apart in ((2.15, 41.39, 0.56), (-0.37, 39.47, 2.14), (-3.70, 40.42, 4.35)):
        at = Point(lon, lat)
        assert true_bearing(90, at) == pytest.approx(90 - apart, abs=0.05)
        # a wall built due north-east on the ground
        lon2, lat2, _ = geod.fwd(lon, lat, 45, 20)
        a, b = to_metric(at), to_metric(Point(lon2, lat2))
        grid = math.degrees(math.atan2(b.x - a.x, b.y - a.y))
        assert true_bearing(grid, at) == pytest.approx(45, abs=0.05)
        assert grid_bearing(45, at) == pytest.approx(grid, abs=0.05)
    assert true_bearing(1, Point(-3.70, 40.42)) == pytest.approx(176.65, abs=0.05)
