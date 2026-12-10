from shapely.geometry import Point

from padelpack.geo import to_metric, to_wgs84
from padelpack.shade import court_shade_area


class C:
    def __init__(self, lon, lat):
        self.centroid = Point(lon, lat)


def at(origin, dx, dy):
    m = to_metric(origin)
    return to_wgs84(Point(m.x + dx, m.y + dy))


def test_shade_area_reaches_300_m_around_each_court():
    a, b = Point(2.14, 41.37), Point(2.18, 41.40)
    area = court_shade_area([C(a.x, a.y), C(b.x, b.y)], 300)
    assert area.contains(at(a, 250, 0)) and area.contains(at(b, 0, -290))
    assert not area.contains(at(a, 350, 0))
    assert not area.contains(Point((a.x + b.x) / 2, (a.y + b.y) / 2))
