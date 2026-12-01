def test_courts_selected_and_clipped(raw):
    assert {f.osm_id for f in raw.courts} == {"way/101", "way/102", "node/103"}


def test_node_court_kept_as_point(raw):
    court = next(f for f in raw.courts if f.osm_id == "node/103")
    assert court.geom.geom_type == "Point"


def test_way_court_is_polygon_with_tags(raw):
    court = next(f for f in raw.courts if f.osm_id == "way/101")
    assert court.geom.geom_type in ("Polygon", "MultiPolygon")
    assert court.tags["lit"] == "yes"


def test_boundary_loaded(raw):
    assert raw.boundary.contains(raw.boundary.centroid)
    assert raw.boundary.bounds[0] == 2.10


def test_buildings_and_roof(raw):
    assert {b.osm_id for b in raw.buildings} == {"way/300", "way/301", "way/302", "way/303", "way/304"}
    assert any(b.tags.get("building") == "roof" for b in raw.buildings)


def test_club_area(raw):
    assert [a.osm_id for a in raw.club_areas] == ["way/200"]


def test_stops_and_parking(raw):
    assert {s.osm_id for s in raw.stops} == {"node/400", "node/401"}
    assert [p.osm_id for p in raw.parking] == ["node/402", "node/405"]


def test_shade_area_reaches_past_boundary(raw):
    assert raw.shade_area.contains(raw.boundary)
    assert raw.shade_area.bounds[2] > 2.2010


def test_is_court_rejects_shops_and_clubs():
    from padelpack.osm import is_court
    assert is_court({"leisure": "pitch", "sport": "padel"})
    assert is_court({"sport": "padel"})
    assert not is_court({"shop": "sports", "sport": "padel"})
    assert not is_court({"club": "sport", "sport": "padel"})
    assert not is_court({"building": "yes", "sport": "padel"})


def test_area_buffer_includes_nearby_towns(test_city):
    import dataclasses
    from conftest import FIXTURES
    from padelpack.osm import extract
    wide = dataclasses.replace(test_city, area_buffer_m=5000)
    raw = extract(FIXTURES / "mini.osm", wide)
    assert "way/104" in {f.osm_id for f in raw.courts}       # ~1.7 km past the city boundary
    assert raw.area.contains(raw.boundary)
