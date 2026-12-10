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


# --- the names people know a club by ---

from shapely.geometry import box as _box

from padelpack.osm import RawFeature, is_named_place


def _area(osm_id, lon, lat, size_deg=0.001, **tags):
    return RawFeature(osm_id, _box(lon - size_deg, lat - size_deg, lon + size_deg, lat + size_deg), tags)


def test_club_aliases_come_from_its_other_names():
    area = _area("way/500", 2.15, 41.4, name="Club Natació Montjuïc", alt_name="Let's Pàdel;LP Montjuïc",
                 short_name="CN Montjuïc", brand="Let's Pàdel", **{"name:es": "Club Natación Montjuïc"})
    club = build_clubs([court("way/1", 2.15, 41.4)], [area])[0]
    assert club.name == "Club Natació Montjuïc"
    assert club.aliases == ["Let's Pàdel", "LP Montjuïc", "CN Montjuïc", "Club Natación Montjuïc"]


def test_unnamed_courts_take_the_name_of_the_sports_place_around_them():
    tennis = _area("way/600", 2.15, 41.4, name="Club Tenis El Molí", leisure="sports_centre", sport="tennis")
    club = build_clubs([court("way/1", 2.15, 41.4)], [], named_places=[tennis])[0]
    assert club.name == "Club Tenis El Molí" and club.aliases == []


def test_unnamed_courts_at_a_school_take_its_name():
    school = _area("way/601", 2.15, 41.4, name="Col·legi Xaloc", amenity="school")
    assert build_clubs([court("way/1", 2.15, 41.4)], [], named_places=[school])[0].name == "Col·legi Xaloc"


def test_courts_in_a_park_stay_unnamed_but_are_found_by_the_park():
    park = _area("way/602", 2.15, 41.4, size_deg=0.003, name="Parc de Diagonal Mar", leisure="park")
    club = build_clubs([court("way/1", 2.15, 41.4)], [], named_places=[park])[0]
    assert club.name is None and club.aliases == ["Parc de Diagonal Mar"]


def test_a_named_place_too_far_away_lends_nothing():
    tennis = _area("way/603", 2.152, 41.4, size_deg=0.0002, name="Tennis Far", leisure="sports_centre")   # ~150 m
    club = build_clubs([court("way/1", 2.15, 41.4)], [], named_places=[tennis])[0]
    assert club.name is None and club.aliases == []


def test_named_places():
    assert is_named_place({"name": "Escola X", "amenity": "school"})
    assert is_named_place({"name": "Parc Y", "leisure": "park"})
    assert is_named_place({"name": "Tenis Z", "leisure": "pitch", "sport": "tennis"})
    assert not is_named_place({"leisure": "park"})
    assert not is_named_place({"name": "Bar Pepe", "amenity": "bar"})


def test_a_court_number_is_not_a_club_name():
    # "Pista 1" names the court, not the club
    clubs = build_clubs([court("way/1", 2.15, 41.4, name="Pista 1"), court("way/2", 2.15048, 41.4)], [])
    assert clubs[0].name is None


def test_a_cluster_keeps_its_id_when_its_first_court_is_cut_from_a_block():
    # overrides name clusters by their first court's OSM id; a block cut into courts must keep that id
    clubs = build_clubs([court("way/7#1", 2.15, 41.4), court("way/7#2", 2.15013, 41.4)], [])
    assert clubs[0].id == "cluster/way/7"


def test_a_cluster_is_named_after_its_mapped_court_not_an_added_one():
    # courts added from the photo must not change the id overrides know a cluster by
    clubs = build_clubs([court("photo/2.15000,41.40000", 2.15, 41.4), court("way/9", 2.15013, 41.4)], [])
    assert clubs[0].id == "cluster/way/9"
