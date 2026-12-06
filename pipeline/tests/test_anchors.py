from padelpack.clubs import build_clubs
from padelpack.courts import build_courts


def test_named_padel_places_found(raw):
    names = {a.tags.get("name") for a in raw.padel_places}
    assert names == {"Bela Padel Center", "GO! Padel Indoor"}      # the café is not a club


def test_unnamed_cluster_takes_the_nearby_name(raw):
    courts = build_courts(raw)
    clubs = {c.id: c for c in build_clubs(courts, raw.club_areas, raw.padel_places)}
    club = clubs["cluster/node/103"]
    assert club.name == "Bela Padel Center" and club.website == "https://bela.test"


def test_place_without_courts_becomes_a_club_with_an_unmapped_court(raw):
    courts = build_courts(raw)
    clubs = {c.id: c for c in build_clubs(courts, raw.club_areas, raw.padel_places)}
    club = clubs["node/407"]
    assert club.name == "GO! Padel Indoor" and club.court_ids == ["node/407#court"]
    court = next(c for c in courts if c.id == "node/407#court")
    assert court.indoor is True and court.polygon is None
