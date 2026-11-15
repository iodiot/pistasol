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
