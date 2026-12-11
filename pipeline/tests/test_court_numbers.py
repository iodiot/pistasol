"""Court numbers: the ones mapped in OSM, and the rest of a club filled in to agree with them."""
import pytest
from shapely.affinity import rotate
from shapely.geometry import Point, box

from padelpack.clubs import Club
from padelpack.courts import Court
from padelpack.geo import fit_court, to_metric, to_wgs84
from padelpack.court_numbers import court_number, number_courts
from padelpack.overrides import apply_overrides

ORIGIN = to_metric(Point(2.15, 41.38))


def _court(id_, dx=0.0, dy=0.0, bearing=0.0, number=None):
    """A 20 x 10 m court running at compass `bearing`, its centre dx m east and dy m north of the origin."""
    x, y = ORIGIN.x + dx, ORIGIN.y + dy
    poly_m = rotate(box(x - 5, y - 10, x + 5, y + 10), -bearing, origin=(x, y))
    fit = fit_court(poly_m)
    poly = to_wgs84(poly_m)
    return Court(id=id_, polygon=poly, centroid=poly.centroid, bearing_deg=fit.bearing_deg, length_m=20, width_m=10,
                 plausible=True, surface=None, lit=None, indoor=None, covered=None, access=None, fee=None, name=None,
                 number=number)


def _club(courts):
    return Club(id="club", name="Club", court_ids=[c.id for c in courts], centroid=courts[0].centroid)


def _numbers(courts):
    return {c.id: (c.number, c.number_estimated) for c in courts}


@pytest.mark.parametrize("tags, number", [
    ({"ref": "3"}, "3"),
    ({"ref": "Pista 3"}, "3"),
    ({"ref": "P3"}, "3"),
    ({"local_ref": "12"}, "12"),
    ({"name": "Pista 2"}, "2"),
    ({"name": "Pàdel 4"}, "4"),
    ({"name": "Court 1"}, "1"),
    ({"name": "Pista central"}, None),
    ({"name": "Club Natació 1979"}, None),
    ({}, None),
])
def test_court_number_from_tags(tags, number):
    assert court_number(tags) == number


def test_a_row_without_numbers_is_numbered_west_to_east():
    # three courts side by side (running north-south), 12 m apart from west to east
    courts = [_court("b", dx=12), _court("c", dx=24), _court("a", dx=0)]
    number_courts(courts, [_club(courts)])
    assert _numbers(courts) == {"a": ("1", True), "b": ("2", True), "c": ("3", True)}


def test_known_numbers_set_the_direction():
    # the club numbers its courts from the east: 3 at the west end, 1 at the east end
    courts = [_court("w", dx=0, number="3"), _court("m", dx=12), _court("e", dx=24, number="1")]
    number_courts(courts, [_club(courts)])
    assert _numbers(courts) == {"w": ("3", False), "m": ("2", True), "e": ("1", False)}


def test_known_numbers_set_where_the_count_starts():
    courts = [_court("a", dx=0, number="5"), _court("b", dx=12, number="6"), _court("c", dx=24), _court("d", dx=36)]
    number_courts(courts, [_club(courts)])
    assert _numbers(courts)["c"] == ("7", True)
    assert _numbers(courts)["d"] == ("8", True)


def test_rows_are_numbered_one_after_another():
    # two rows of two, the second row 25 m south of the first
    courts = [_court("a", dx=0), _court("b", dx=12), _court("c", dx=0, dy=-25), _court("d", dx=12, dy=-25)]
    number_courts(courts, [_club(courts)])
    assert [c.number for c in sorted(courts, key=lambda c: c.id)] == ["1", "2", "3", "4"]


def test_a_rotated_club_follows_its_courts():
    # courts running east-west stand side by side from north to south: numbered north to south
    courts = [_court("s", dy=-12, bearing=90), _court("n", dy=12, bearing=90), _court("m", dy=0, bearing=90)]
    number_courts(courts, [_club(courts)])
    assert _numbers(courts) == {"n": ("1", True), "m": ("2", True), "s": ("3", True)}


def test_an_inferred_number_never_repeats_a_known_one():
    # mapped as 1, ?, 2 from west to east: the count would give the middle court 2, which is taken
    courts = [_court("a", dx=0, number="1"), _court("b", dx=12), _court("c", dx=24, number="2")]
    number_courts(courts, [_club(courts)])
    assert _numbers(courts) == {"a": ("1", False), "b": ("3", True), "c": ("2", False)}


def test_a_single_court_gets_no_made_up_number():
    courts = [_court("only")]
    number_courts(courts, [_club(courts)])
    assert courts[0].number is None


def test_an_override_number_is_kept():
    courts = [_court("a", dx=0), _court("b", dx=12)]
    clubs = [_club(courts)]
    courts, clubs, _ = apply_overrides(courts, clubs, {"courts": {"b": {"number": "1"}}})
    number_courts(courts, clubs)
    assert _numbers(courts) == {"a": ("2", True), "b": ("1", False)}


def test_one_known_number_prefers_a_count_from_one():
    # five courts in a row, the second from the west mapped as 4: counted from the east it is 1..5, not 3..7
    courts = [_court(str(i), dx=12 * i, number="4" if i == 1 else None) for i in range(5)]
    number_courts(courts, [_club(courts)])
    assert [c.number for c in courts] == ["5", "4", "3", "2", "1"]


def test_a_north_south_club_is_counted_west_to_east_though_its_bearings_lie_on_both_sides_of_north():
    courts = [_court(f"c{i}", dx=12 * i, bearing=178 if i % 2 else 2) for i in range(4)]
    courts += [_court(f"d{i}", dx=12 * i, dy=-25, bearing=178 if i % 2 else 2) for i in range(4)]
    number_courts(courts, [_club(courts)])
    rows = {tuple(c.number for c in courts[:4]), tuple(c.number for c in courts[4:])}
    assert rows == {("1", "2", "3", "4"), ("5", "6", "7", "8")}
