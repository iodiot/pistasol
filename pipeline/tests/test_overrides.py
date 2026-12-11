import copy

import pytest

from padelpack.clubs import build_clubs
from padelpack.courts import build_courts
from padelpack.geo import to_metric
from padelpack.overrides import apply_overrides
from padelpack.report import write_report


@pytest.fixture
def data(raw):
    courts = build_courts(raw)
    return courts, build_clubs(courts, raw.club_areas)


def apply(data, ov):
    courts, clubs = data
    return apply_overrides(copy.deepcopy(courts), copy.deepcopy(clubs), ov)


def test_court_override(data):
    courts, _, warnings = apply(data, {"courts": {"way/102": {"indoor": False, "covered": False, "verified": True, "bearing_deg": 45}}})
    c = next(c for c in courts if c.id == "way/102")
    assert (c.indoor, c.covered, c.verified, c.bearing_deg) == (False, False, True, 45)
    assert warnings == []


def test_hide_drops_court_and_empty_club(data):
    courts, clubs, _ = apply(data, {"hide": ["node/103"]})
    assert "node/103" not in {c.id for c in courts}
    assert "cluster/node/103" not in {c.id for c in clubs}


def test_merge_clubs(data):
    courts, clubs, _ = apply(data, {"merge_clubs": [["cluster/node/103", "way/200"]]})
    ids = {c.id: c for c in clubs}
    assert "cluster/node/103" not in ids
    assert sorted(ids["way/200"].court_ids) == ["node/103", "way/101", "way/102"]


def test_club_override_fields(data):
    _, clubs, _ = apply(data, {"clubs": {"way/200": {
        "name": "Club Renamed", "playtomic_url": "https://playtomic.io/x", "verified": True,
        "note": {"en": "Rooftop courts", "uk": "Корти на даху"}}}})
    club = next(c for c in clubs if c.id == "way/200")
    assert club.name == "Club Renamed" and club.verified and club.playtomic_url == "https://playtomic.io/x"
    assert club.note == {"en": "Rooftop courts", "uk": "Корти на даху"}


def test_club_aliases_override_adds_names(data):
    _, clubs, _ = apply(data, {"clubs": {"way/200": {"aliases": ["Let's Pàdel", "LP"]}}})
    club = next(c for c in clubs if c.id == "way/200")
    assert club.aliases[-2:] == ["Let's Pàdel", "LP"]


def test_stale_override_warns(data):
    _, _, warnings = apply(data, {"courts": {"way/999999": {"verified": True}}, "hide": ["way/888"]})
    assert "stale override: way/999999" in warnings and "stale override: way/888" in warnings


def test_note_without_english_rejected(data):
    with pytest.raises(ValueError, match="way/200"):
        apply(data, {"clubs": {"way/200": {"note": {"es": "Hola"}}}})


def test_unknown_field_rejected(data):
    with pytest.raises(ValueError, match="colour"):
        apply(data, {"courts": {"way/101": {"colour": "red"}}})


def test_report(data, tmp_path):
    courts, clubs = data
    p = tmp_path / "r.md"
    write_report(courts, clubs, ["stale override: way/1"], p)
    text = p.read_text(encoding="utf-8")
    assert "Courts: 4" in text and "https://www.openstreetmap.org/way/200" in text
    assert "stale override: way/1" in text


def test_add_court_seen_on_the_aerial_photo(data):
    # a court the map lacks, placed by its centre and the bearing of its long side, joins its club
    courts, clubs, warnings = apply(data, {"add_courts": {"manual/way/200-3": {
        "club": "way/200", "lon": 2.1501, "lat": 41.3801, "bearing_deg": 90, "covered": True}}})
    c = next(c for c in courts if c.id == "manual/way/200-3")
    assert c.bearing_deg == pytest.approx(90) and c.plausible and (c.length_m, c.width_m) == (20, 10)
    assert c.covered is True and c.polygon is not None
    assert c.centroid.x == pytest.approx(2.1501) and c.centroid.y == pytest.approx(41.3801)
    assert "manual/way/200-3" in next(cl for cl in clubs if cl.id == "way/200").court_ids
    assert warnings == []


def test_add_court_to_a_missing_club_warns(data):
    courts, _, warnings = apply(data, {"add_courts": {"manual/x": {"club": "way/999", "lon": 2.15, "lat": 41.38,
                                                                      "bearing_deg": 0}}})
    assert not any(c.id == "manual/x" for c in courts)
    assert warnings == ["stale override: add manual/x to way/999"]


def test_an_added_court_without_a_club_forms_one_with_its_neighbours(raw):
    # courts found on the photo where the map has no club: they join the clustering like mapped courts
    from padelpack.overrides import loose_added_courts
    ov = {"add_courts": {"manual/a": {"lon": 2.2000, "lat": 41.4000, "bearing_deg": 0},
                         "manual/b": {"lon": 2.20013, "lat": 41.4000, "bearing_deg": 0},
                         "manual/c": {"club": "way/200", "lon": 2.15, "lat": 41.38, "bearing_deg": 0}}}
    loose = loose_added_courts(ov)
    assert [c.id for c in loose] == ["manual/a", "manual/b"]
    courts = build_courts(raw) + loose
    clubs = build_clubs(courts, raw.club_areas)
    club = next(cl for cl in clubs if "manual/a" in cl.court_ids)
    assert sorted(club.court_ids) == ["manual/a", "manual/b"]
    courts, clubs, warnings = apply_overrides(courts, clubs, ov)
    assert sum(c.id == "manual/a" for c in courts) == 1          # not added twice
    assert warnings == []


def test_a_club_can_say_how_many_courts_it_has(data):
    # the club's own count (its site's), for courts the map cannot show, like those inside a hall
    _, clubs, warnings = apply(data, {"clubs": {"way/200": {"courts_total": 16, "courts_under_roof": 16}}})
    club = next(c for c in clubs if c.id == "way/200")
    assert (club.courts_total, club.courts_under_roof) == (16, 16) and warnings == []


def test_court_in_a_hall_can_be_added_without_a_bearing(data):
    # A club under a roof the map lacks: nobody can see which way its courts run, so it is a point, as when mapped.
    from padelpack.overrides import loose_added_courts
    ov = {"add_courts": {"hall/somewhere": {"lon": 2.2000, "lat": 41.4000, "indoor": True, "name": "Somewhere Indoor"}}}
    court, = loose_added_courts(ov)
    assert court.polygon is None and court.bearing_deg is None and not court.plausible
    assert court.indoor is True and (court.centroid.x, court.centroid.y) == (2.2, 41.4)
    club, = build_clubs([court], [])
    assert club.id == "cluster/hall/somewhere" and club.name == "Somewhere Indoor"


def test_split_club_takes_some_courts_out(data):
    courts, clubs, warnings = apply(data, {
        "split_clubs": {"split/way/102": {"from": "way/200", "courts": ["way/102"]}},
        "clubs": {"split/way/102": {"name": "The other club"}}})
    ids = {c.id: c for c in clubs}
    assert ids["split/way/102"].court_ids == ["way/102"] and ids["split/way/102"].name == "The other club"
    assert "way/102" not in ids["way/200"].court_ids
    centre = next(c.centroid for c in courts if c.id == "way/102")
    assert ids["split/way/102"].centroid.distance(centre) < 1e-9
    assert not [w for w in warnings if "way/102" in w]


def test_split_club_warns_of_courts_that_are_gone(data):
    _, clubs, warnings = apply(data, {"split_clubs": {"split/x": {"from": "way/200", "courts": ["way/999"]}}})
    assert "stale override: split way/999 from way/200" in warnings
    assert "split/x" not in {c.id for c in clubs}


def test_added_single_court_is_narrower(data):
    courts, _, _ = apply(data, {"add_courts": {"photo/single": {
        "club": "way/200", "lon": 2.1, "lat": 41.4, "bearing_deg": 65, "width_m": 6}}})
    c = next(c for c in courts if c.id == "photo/single")
    assert (c.length_m, c.width_m, c.bearing_deg) == (20.0, 6.0, 65.0)
    assert to_metric(c.polygon).area == pytest.approx(120, abs=1)


def test_an_added_court_can_be_shorter_than_the_standard(data):
    courts, _, _ = apply(data, {"add_courts": {"photo/short": {
        "club": "way/200", "lon": 2.1, "lat": 41.4, "bearing_deg": 65, "width_m": 6, "length_m": 15.5}}})
    c = next(c for c in courts if c.id == "photo/short")
    assert (c.length_m, c.width_m) == (15.5, 6.0)
    assert to_metric(c.polygon).area == pytest.approx(93, abs=1)


def test_a_direction_given_to_a_court_mapped_as_a_point_counts(data):
    # the app believes a direction only of a court of a court's size
    courts, _, _ = apply(data, {"courts": {"node/103": {"bearing_deg": 30}}})
    c = next(c for c in courts if c.id == "node/103")
    assert (c.bearing_deg, c.plausible, c.length_m, c.width_m) == (30, True, 20.0, 10.0)
