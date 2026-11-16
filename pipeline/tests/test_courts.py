import pytest
from shapely.geometry import Polygon

from padelpack.courts import build_courts
from padelpack.osm import RawFeature, RawFeatures


@pytest.fixture(scope="module")
def courts(raw):
    return {c.id: c for c in build_courts(raw)}


def test_way_court_has_orientation(courts):
    c = courts["way/101"]
    assert c.bearing_deg == pytest.approx(90, abs=1)
    assert c.length_m == pytest.approx(20, abs=1) and c.width_m == pytest.approx(10, abs=1)
    assert c.plausible


def test_roof_detected_as_covered(courts):
    assert courts["way/101"].covered is True
    assert courts["way/101"].indoor is None


def test_open_court_unknown_not_false(courts):
    assert courts["way/102"].indoor is None and courts["way/102"].covered is None


def test_node_court(courts):
    c = courts["node/103"]
    assert c.polygon is None and c.bearing_deg is None and c.plausible is False
    assert c.centroid.x == pytest.approx(2.17)


def test_lit_parsing(courts):
    assert courts["way/101"].lit is True
    assert courts["way/102"].lit is False
    assert courts["node/103"].lit is None


def _square(lon, lat, dlon, dlat):
    return Polygon([(lon, lat), (lon + dlon, lat), (lon + dlon, lat + dlat), (lon, lat + dlat)])


def test_tags_and_other_buildings():
    court_geom = _square(2.15, 41.40, 0.00024, 0.00009)
    big = _square(2.15, 41.40, 0.00048, 0.00018)  # 40 x 20 m
    raw = RawFeatures(
        boundary=_square(2.0, 41.0, 1, 1),
        courts=[RawFeature("way/1", court_geom, {"sport": "padel", "indoor": "yes"}),
                RawFeature("way/2", court_geom, {"sport": "padel", "covered": "yes", "access": "private", "fee": "yes", "surface": "artificial_turf"}),
                RawFeature("way/3", court_geom, {"sport": "padel"}),
                RawFeature("way/4", big, {"sport": "padel"})],
        buildings=[RawFeature("way/9", _square(2.14999, 41.39999, 0.0003, 0.00012), {"building": "sports_hall"})])
    cs = {c.id: c for c in build_courts(raw)}
    assert cs["way/1"].indoor is True
    assert cs["way/2"].covered is True and cs["way/2"].access == "private" and cs["way/2"].fee is True
    assert cs["way/2"].surface == "artificial_turf"
    assert cs["way/3"].indoor is True          # inside a non-roof building
    assert cs["way/4"].plausible is False      # tennis-sized, still returned
