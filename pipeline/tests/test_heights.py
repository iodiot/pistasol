import pytest
from shapely.geometry import box

from conftest import FIXTURES
from padelpack.heights import load_catastro, resolve_buildings
from padelpack.osm import RawFeature


def b(osm_id, tags, geom=None):
    return RawFeature(osm_id, geom or box(2.16, 41.41, 2.1602, 41.4102), tags)


def one(feature, catastro=None):
    return resolve_buildings([feature], catastro)[0]


def test_osm_height():
    r = one(b("way/1", {"building": "yes", "height": "15 m"}))
    assert (r.height_m, r.height_source) == (15.0, "osm_height")


def test_levels():
    r = one(b("way/1", {"building": "yes", "building:levels": "4"}))
    assert r.height_m == pytest.approx(12.8) and r.height_source == "osm_levels"


def test_roof_levels_add_half():
    r = one(b("way/1", {"building": "yes", "building:levels": "4", "roof:levels": "1"}))
    assert r.height_m == pytest.approx(4.5 * 3.2)


def test_garbage_height_falls_back_to_levels():
    r = one(b("way/1", {"building": "yes", "height": "tall", "building:levels": "2"}))
    assert r.height_m == pytest.approx(6.4) and r.height_source == "osm_levels"


def test_default():
    r = one(b("way/1", {"building": "yes"}))
    assert (r.height_m, r.height_source, r.is_roof) == (12.0, "default", False)


def test_roof_default_height():
    r = one(b("way/1", {"building": "roof"}))
    assert r.is_roof and r.height_m == 4.0


def test_catastro_match():
    catastro = load_catastro(FIXTURES / "catastro_sample.gml")
    assert len(catastro) == 1 and catastro[0].floors_above_ground == 6
    r = one(b("way/303", {"building": "yes"}, box(2.16200, 41.41000, 2.16220, 41.41020)), catastro)
    assert r.height_m == pytest.approx(19.2) and r.height_source == "catastro_floors"


def test_catastro_no_match_far_away():
    catastro = load_catastro(FIXTURES / "catastro_sample.gml")
    r = one(b("way/1", {"building": "yes"}, box(2.17, 41.42, 2.1702, 41.4202)), catastro)
    assert r.height_source == "default"
