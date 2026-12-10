import copy

import pytest

from padelpack.clubs import build_clubs
from padelpack.courts import build_courts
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
