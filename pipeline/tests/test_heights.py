import pytest
from shapely.geometry import box

from conftest import FIXTURES
from padelpack.geo import to_metric, to_wgs84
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


PARTS_ORIGIN = (430000.0, 4584600.0)


def metric_box(x0, y0, x1, y1):
    ox, oy = PARTS_ORIGIN
    return box(ox + x0, oy + y0, ox + x1, oy + y1)


def test_load_catastro_parts_skips_parts_with_no_floors_above_ground():
    parts = load_catastro(FIXTURES / "catastro_parts_sample.gml")
    assert sorted(p.floors_above_ground for p in parts) == [1, 5, 12, 12]


def test_near_courts_catastro_parts_replace_a_block_with_no_height():
    # A residential block mapped in OSM as one outline: two 12-floor wings around a 1-floor podium courtyard.
    # Parts of the same height are merged, so the two wings come back as one (multi)polygon.
    parts = load_catastro(FIXTURES / "catastro_parts_sample.gml")
    block = to_wgs84(metric_box(0, 0, 50, 40))
    near = metric_box(20, 20, 21, 21).buffer(300)
    result = resolve_buildings([b("way/9", {"building": "residential"}, block)], parts, detail_area=near)
    assert sorted(r.height_m for r in result) == pytest.approx([3.2, 38.4])
    assert {r.height_source for r in result} == {"catastro_floors"}
    assert len({r.id for r in result}) == 2 and all(r.id.startswith("way/9#") for r in result)
    by_height = {round(r.height_m, 1): round(to_metric(r.footprint).area) for r in result}
    assert by_height == {3.2: 1200, 38.4: 800}


def test_far_from_courts_a_block_keeps_its_outline_with_the_parts_mean_height():
    parts = load_catastro(FIXTURES / "catastro_parts_sample.gml")
    block = to_wgs84(metric_box(0, 0, 50, 40))
    far = metric_box(5000, 5000, 5001, 5001).buffer(300)
    result = resolve_buildings([b("way/9", {"building": "residential"}, block)], parts, detail_area=far)
    assert [(r.id, r.height_source) for r in result] == [("way/9", "catastro_floors")]
    # area-weighted: (400 * 38.4 + 1200 * 3.2 + 400 * 38.4) / 2000
    assert result[0].height_m == pytest.approx(17.28)
    assert result[0].footprint.equals(block)


def test_osm_height_keeps_the_osm_outline_over_catastro_parts():
    parts = load_catastro(FIXTURES / "catastro_parts_sample.gml")
    block = to_wgs84(metric_box(0, 0, 50, 40))
    result = resolve_buildings([b("way/9", {"building": "yes", "building:levels": "5"}, block)], parts)
    assert [(r.id, r.height_source) for r in result] == [("way/9", "osm_levels")]


def test_merged_parts_never_fill_a_courtyard():
    # Four 12-floor wings in a ring around an open courtyard: merging them would make a ring with a hole,
    # and the app reads outer rings only, so the courtyard would turn into a tower.
    ox, oy = PARTS_ORIGIN
    wings = [metric_box(0, 0, 50, 10), metric_box(0, 30, 50, 40), metric_box(0, 10, 10, 30), metric_box(40, 10, 50, 30)]
    from padelpack.heights import CatastroBuilding
    parts = [CatastroBuilding(w, 12) for w in wings]
    block = to_wgs84(metric_box(0, 0, 50, 40))
    result = resolve_buildings([b("way/9", {"building": "residential"}, block)], parts)
    courtyard = metric_box(25, 20, 25.1, 20.1)
    for r in result:
        for poly in getattr(to_metric(r.footprint), "geoms", [to_metric(r.footprint)]):
            assert not poly.interiors
            assert not poly.contains(courtyard)
    assert sum(to_metric(r.footprint).area for r in result) == pytest.approx(1400)
