"""Residents' courts stay on the map, marked private: the odd unnamed court in a housing estate."""
from shapely.geometry import Point, box

from padelpack.clubs import Club
from padelpack.courts import Court
from padelpack.osm import RawFeature
from padelpack.private import mark_private


def _court(cid, lon, access=None):
    return Court(id=cid, polygon=box(lon - 0.00005, 41.4, lon + 0.00005, 41.4002), centroid=Point(lon, 41.4001),
                 bearing_deg=0, length_m=20, width_m=10, plausible=True, surface=None, lit=None, indoor=None,
                 covered=None, access=access, fee=None, name=None)


def _club(cid, courts, name=None):
    return Club(id=cid, name=name, court_ids=[c.id for c in courts], centroid=courts[0].centroid)


ESTATE = RawFeature("way/9", box(2.0, 41.39, 2.1, 41.41), {"landuse": "residential"})


def test_a_lone_unnamed_court_in_a_housing_estate_is_marked_private():
    c1, c2 = _court("way/1", 2.05), _court("way/2", 2.0502)
    assert mark_private([c1, c2], [_club("cluster/way/1", [c1, c2])], [ESTATE]) == 2
    assert c1.access == c2.access == "private"


def test_a_court_whose_access_is_mapped_keeps_it():
    public, residents = _court("way/1", 2.05, access="yes"), _court("way/2", 2.0502, access="residents")
    assert mark_private([public, residents], [_club("cluster/way/1", [public, residents])], [ESTATE]) == 0
    assert (public.access, residents.access) == ("yes", "residents")


def test_a_named_club_in_a_housing_estate_is_left_as_it_is():
    c = _court("way/1", 2.05)
    mark_private([c], [_club("way/50", [c], name="Real Club")], [ESTATE])
    assert c.access is None


def test_a_bigger_unnamed_group_in_a_housing_estate_is_left_as_it_is():
    group = [_court(f"way/{i}", 2.05 + i * 0.00013) for i in range(3)]
    mark_private(group, [_club("cluster/way/0", group)], [ESTATE])
    assert all(c.access is None for c in group)


def test_an_unnamed_court_outside_housing_is_left_as_it_is():
    c = _court("way/1", 2.5)
    mark_private([c], [_club("cluster/way/1", [c])], [ESTATE])
    assert c.access is None
