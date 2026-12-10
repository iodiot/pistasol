"""Courts people cannot book are left out: private ones at no named club, and the odd court in a housing estate."""
from shapely.geometry import Point, box

from padelpack.clubs import Club
from padelpack.courts import Court
from padelpack.osm import RawFeature
from padelpack.private import drop_private


def _court(cid, lon, access=None):
    return Court(id=cid, polygon=box(lon - 0.00005, 41.4, lon + 0.00005, 41.4002), centroid=Point(lon, 41.4001),
                 bearing_deg=0, length_m=20, width_m=10, plausible=True, surface=None, lit=None, indoor=None,
                 covered=None, access=access, fee=None, name=None)


def _club(cid, courts, name=None):
    return Club(id=cid, name=name, court_ids=[c.id for c in courts], centroid=courts[0].centroid)


ESTATE = RawFeature("way/9", box(2.0, 41.39, 2.1, 41.41), {"landuse": "residential"})


def test_a_private_court_at_an_unnamed_club_is_left_out():
    c = _court("way/1", 2.5, access="private")
    courts, clubs, n = drop_private([c], [_club("cluster/way/1", [c])], [])
    assert courts == [] and clubs == [] and n == 1


def test_a_named_club_keeps_its_private_courts():
    # members' clubs are often tagged private: they are still clubs people join
    c = _court("way/1", 2.5, access="private")
    courts, clubs, _ = drop_private([c], [_club("way/50", [c], name="Real Club")], [])
    assert courts == [c] and len(clubs) == 1


def test_a_lone_unnamed_court_in_a_housing_estate_is_left_out():
    c1, c2 = _court("way/1", 2.05), _court("way/2", 2.0502)
    courts, clubs, n = drop_private([c1, c2], [_club("cluster/way/1", [c1, c2])], [ESTATE])
    assert courts == [] and n == 2


def test_a_bigger_unnamed_group_in_a_housing_estate_stays():
    group = [_court(f"way/{i}", 2.05 + i * 0.00013) for i in range(3)]
    courts, _, _ = drop_private(group, [_club("cluster/way/0", group)], [ESTATE])
    assert len(courts) == 3


def test_an_unnamed_court_outside_housing_stays():
    c = _court("way/1", 2.5)
    courts, _, _ = drop_private([c], [_club("cluster/way/1", [c])], [ESTATE])
    assert courts == [c]
