import json
import sqlite3

import pytest
import shapely
from shapely.geometry import LineString, box

from padelpack.basemap import sea_polygons
from padelpack.clubs import build_clubs
from padelpack.court_numbers import number_courts
from padelpack.courts import build_courts
from padelpack.heights import resolve_buildings
from padelpack.pack import write_pack
from padelpack.transit import transit_points


@pytest.fixture
def pack_dir(raw, test_city, tmp_path):
    courts = build_courts(raw)
    clubs = build_clubs(courts, raw.club_areas)
    number_courts(courts, clubs)
    write_pack(tmp_path, test_city, courts, clubs, resolve_buildings(raw.buildings, None), [], transit_points(raw),
               sources=[{"name": "OpenStreetMap", "licence": "ODbL", "date": "2026-12-10"}])
    return tmp_path


def test_courts_table(pack_dir):
    db = sqlite3.connect(pack_dir / "pack.sqlite")
    assert db.execute("SELECT count(*) FROM courts").fetchone()[0] == 4   # + the unmapped GO! Padel court
    assert db.execute("SELECT polygon_geojson FROM courts WHERE id='node/103'").fetchone()[0] is None
    poly = db.execute("SELECT polygon_geojson, club_id, covered, bearing_deg FROM courts WHERE id='way/101'").fetchone()
    assert json.loads(poly[0])["type"] == "Polygon" and poly[1] == "way/200" and poly[2] == 1
    assert poly[3] == pytest.approx(90, abs=1)


def test_club_court_counts(raw, test_city, tmp_path):
    courts = build_courts(raw)
    clubs = build_clubs(courts, raw.club_areas)
    next(c for c in clubs if c.id == "way/200").courts_total = 12
    write_pack(tmp_path, test_city, courts, clubs, [], [], [], sources=[])
    db = sqlite3.connect(tmp_path / "pack.sqlite")
    assert db.execute("SELECT courts_total, courts_under_roof FROM clubs WHERE id='way/200'").fetchone() == (12, None)


def test_court_numbers(pack_dir):
    db = sqlite3.connect(pack_dir / "pack.sqlite")
    rows = dict((r[0], (r[1], r[2])) for r in db.execute("SELECT id, number, number_estimated FROM courts"))
    assert rows["way/101"] == ("2", 0)          # mapped as "Pista 2"
    assert rows["way/102"] == ("1", 1)          # its neighbour at the club, counted to agree
    assert rows["node/103"] == (None, 0)        # mapped as a point: no place to count from


def test_buildings_rtree_finds_roof(pack_dir):
    db = sqlite3.connect(pack_dir / "pack.sqlite")
    rows = db.execute("""SELECT b.id, b.is_roof, b.footprint_wkb FROM buildings b JOIN buildings_rtree r ON b.rowid = r.rowid
                         WHERE r.max_lon >= 2.1500 AND r.min_lon <= 2.1502 AND r.max_lat >= 41.4000 AND r.min_lat <= 41.4001""").fetchall()
    assert [(r[0], r[1]) for r in rows] == [("way/300", 1)]
    assert shapely.from_wkb(rows[0][2]).geom_type == "Polygon"


def test_clubs_and_transit(pack_dir):
    db = sqlite3.connect(pack_dir / "pack.sqlite")
    assert db.execute("SELECT name FROM clubs WHERE id='way/200'").fetchone()[0] == "Club Test"
    assert db.execute("SELECT aliases_json FROM clubs WHERE id='way/200'").fetchone()[0] is None
    assert db.execute("SELECT count(*) FROM transit").fetchone()[0] == 4


def test_manifest(pack_dir):
    m = json.loads((pack_dir / "manifest.json").read_text())
    assert m["city"] == "test" and m["timezone"] == "Europe/Madrid"
    assert {"name": "OpenStreetMap", "licence": "ODbL", "date": "2026-12-10"} in m["sources"]
    assert m["counts"]["courts"] == 4 and len(m["bbox"]) == 4 and len(m["center"]) == 2
    assert m["version"].count(".") == 1


def test_sea_on_right_of_coastline():
    # coastline running north along x=5 has land on the left (west) and sea on the right (east)
    sea = sea_polygons([LineString([(5, -1), (5, 11)])], box(0, 0, 10, 10))
    assert sea.area == pytest.approx(50) and sea.contains(shapely.Point(8, 5))


def test_building_footprint_simplified(test_city, tmp_path):
    from shapely.geometry import Polygon
    from padelpack.heights import Building
    # square ~17 x 22 m with an extra vertex ~0.1 m off the south edge
    poly = Polygon([(2.16, 41.41), (2.16010, 41.4100009), (2.1602, 41.41), (2.1602, 41.4102), (2.16, 41.4102)])
    write_pack(tmp_path, test_city, [], [], [Building("way/1", poly, 10.0, "default", False)], [], [], sources=[])
    wkb = sqlite3.connect(tmp_path / "pack.sqlite").execute("SELECT footprint_wkb FROM buildings").fetchone()[0]
    stored = shapely.from_wkb(wkb)
    assert len(stored.exterior.coords) == 5
    assert stored.area == pytest.approx(poly.area, rel=0.02)


def test_sea_with_a_bay_and_harbour_pier():
    # coast runs north along x=5, then a pier sticks out east at y=6..7 and comes back; land is west
    coast = LineString([(5, -1), (5, 6), (9, 6), (9, 7), (5, 7), (5, 11)])
    sea = sea_polygons([coast], box(0, 0, 10, 10))
    assert sea.contains(shapely.Point(8, 2)) and sea.contains(shapely.Point(8, 9))
    assert not sea.contains(shapely.Point(7, 6.5))      # the pier is land
    assert not sea.contains(shapely.Point(2, 5))


def test_the_map_opens_where_the_courts_are(pack_dir, raw):
    # the median court, not the middle of the bbox: a city's area can hold far more fields than streets
    import statistics
    m = json.loads((pack_dir / "manifest.json").read_text())
    courts = build_courts(raw)
    assert m["center"] == [round(statistics.median(c.centroid.x for c in courts), 7),
                           round(statistics.median(c.centroid.y for c in courts), 7)]
