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
    assert {b.osm_id for b in raw.buildings} == {"way/300", "way/301", "way/302", "way/303"}
    assert any(b.tags.get("building") == "roof" for b in raw.buildings)


def test_club_area(raw):
    assert [a.osm_id for a in raw.club_areas] == ["way/200"]


def test_stops_and_parking(raw):
    assert {s.osm_id for s in raw.stops} == {"node/400", "node/401"}
    assert [p.osm_id for p in raw.parking] == ["node/402"]
