import pytest

from padelpack.amenities import build_amenities
from padelpack.clubs import build_clubs
from padelpack.courts import build_courts
from padelpack.overrides import apply_overrides


@pytest.fixture
def clubs(raw):
    courts = build_courts(raw)
    return build_clubs(courts, raw.club_areas)


def by_kind(rows, club_id):
    return {a.kind: a for a in rows if a.club_id == club_id}


def test_cafe_nearby_and_far_parking(raw, clubs):
    rows = by_kind(build_amenities(clubs, raw), "way/200")
    assert rows["cafe"].count == 1 and rows["cafe"].nearest_m == pytest.approx(60, abs=6)
    assert rows["cafe"].source == "osm"
    assert "car_parking" not in rows


def test_on_site_override_rows(raw, clubs):
    import copy
    courts = build_courts(raw)
    _, clubs2, _ = apply_overrides(courts, copy.deepcopy(clubs), {"clubs": {"way/200": {"showers": True, "lockers": False}}})
    rows = by_kind(build_amenities(clubs2, raw), "way/200")
    assert rows["showers"].source == "override" and rows["showers"].nearest_m == 0
    assert "lockers" not in rows


def test_club_with_nothing_nearby_has_no_rows(raw, clubs):
    assert by_kind(build_amenities(clubs, raw), "cluster/node/103") == {}
