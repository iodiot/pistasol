import pytest
from shapely.geometry import Point

from padelpack.clubs import build_clubs
from padelpack.courts import Court, build_courts


def court(cid, lon, lat, name=None):
    return Court(id=cid, polygon=None, centroid=Point(lon, lat), bearing_deg=None, length_m=None,
                 width_m=None, plausible=False, surface=None, lit=None, indoor=None, covered=None,
                 access=None, fee=None, name=name)


def test_area_club_from_fixture(raw):
    courts = build_courts(raw)
    clubs = {c.id: c for c in build_clubs(courts, raw.club_areas)}
    club = clubs["way/200"]
    assert sorted(club.court_ids) == ["way/101", "way/102"]
    assert club.name == "Club Test"
    assert club.website == "https://club.test" and club.phone == "+34 900 000 000"
    assert club.address == "Carrer Test 1" and club.opening_hours == "Mo-Su 08:00-23:00"
    assert clubs["cluster/node/103"].court_ids == ["node/103"]


def test_nearby_courts_cluster():
    # ~40 m apart in longitude at lat 41.4 (1e-5 deg lon ≈ 0.835 m)
    clubs = build_clubs([court("way/1", 2.15, 41.4), court("way/2", 2.15048, 41.4, name="Pista X")], [])
    assert len(clubs) == 1
    assert clubs[0].id == "cluster/way/1" and clubs[0].name == "Pista X"


def test_far_courts_separate():
    clubs = build_clubs([court("way/1", 2.15, 41.4), court("way/2", 2.1524, 41.4)], [])  # ~200 m
    assert len(clubs) == 2


def test_every_court_in_exactly_one_club(raw):
    courts = build_courts(raw)
    clubs = build_clubs(courts, raw.club_areas)
    ids = [cid for c in clubs for cid in c.court_ids]
    assert sorted(ids) == sorted(c.id for c in courts)
