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


def test_catastro_parts_replace_a_block_with_no_height():
    # A residential block mapped in OSM as one outline: two 12-floor wings around a 1-floor podium courtyard.
    # Parts of the same height are merged, so the two wings come back as one (multi)polygon.
    parts = load_catastro(FIXTURES / "catastro_parts_sample.gml")
    block = to_wgs84(metric_box(0, 0, 50, 40))
    result = resolve_buildings([b("way/9", {"building": "residential"}, block)], parts)
    assert sorted(r.height_m for r in result) == pytest.approx([3.2, 38.4])
    assert {r.height_source for r in result} == {"catastro_floors"}
    assert len({r.id for r in result}) == 2 and all(r.id.startswith("way/9#") for r in result)
    by_height = {round(r.height_m, 1): round(to_metric(r.footprint).area) for r in result}
    assert by_height == {3.2: 1200, 38.4: 800}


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


def test_catastro_in_another_utm_zone_is_moved_into_ours(tmp_path):
    # València's cadastre is in UTM 30N (EPSG:25830); the pipeline measures in EPSG:25831
    from pyproj import Transformer
    from padelpack.geo import to_wgs84
    from padelpack.heights import load_catastro
    x, y = Transformer.from_crs("EPSG:4326", "EPSG:25830", always_xy=True).transform(-0.3763, 39.4699)
    ring = f"{x} {y} {x + 20} {y} {x + 20} {y + 20} {x} {y + 20} {x} {y}"
    gml = tmp_path / "part.gml"
    gml.write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<gml:FeatureCollection xmlns:gml="http://www.opengis.net/gml/3.2" xmlns:bu-ext2d="http://inspire.jrc.ec.europa.eu/schemas/bu-ext2d/2.0"
  xmlns:bu-core2d="http://inspire.jrc.ec.europa.eu/schemas/bu-core2d/2.0">
 <gml:featureMember><bu-ext2d:BuildingPart gml:id="p1">
  <bu-ext2d:geometry><gml:Surface srsName="urn:ogc:def:crs:EPSG::25830"><gml:patches><gml:PolygonPatch><gml:exterior>
   <gml:LinearRing><gml:posList srsDimension="2">{ring}</gml:posList></gml:LinearRing>
  </gml:exterior></gml:PolygonPatch></gml:patches></gml:Surface></bu-ext2d:geometry>
  <bu-ext2d:numberOfFloorsAboveGround>5</bu-ext2d:numberOfFloorsAboveGround>
 </bu-ext2d:BuildingPart></gml:featureMember>
</gml:FeatureCollection>""")
    parts = load_catastro(gml)
    assert len(parts) == 1 and parts[0].floors_above_ground == 5
    c = to_wgs84(parts[0].footprint).centroid
    assert abs(c.x - -0.3762) < 0.001 and abs(c.y - 39.4700) < 0.001
    assert abs(parts[0].footprint.area - 400) < 5


def _square(osm_id, x0, y0, x1, y1, **tags):
    return RawFeature(osm_id, to_wgs84(box(430000 + x0, 4582000 + y0, 430000 + x1, 4582000 + y1)),
                      {k.replace("__", ":"): v for k, v in tags.items()})


def test_a_building_drawn_in_parts_is_its_parts():
    # The outline carries the height of its tower; the low podium around the tower is a part of its own.
    outline = _square("way/1", 0, 0, 100, 50, building="yes", building__levels="20")
    tower = _square("way/2", 0, 0, 20, 50, building__part="yes", building__levels="20")
    podium = _square("way/3", 20, 0, 100, 50, building__part="yes", building__levels="4")
    heights = {b.id: b.height_m for b in resolve_buildings([outline, tower, podium], None)}
    assert heights == {"way/2": pytest.approx(64), "way/3": pytest.approx(12.8)}


def test_the_rest_of_a_building_with_one_part_drawn_keeps_its_height():
    outline = _square("way/1", 0, 0, 100, 50, building="yes", building__levels="6")
    annex = _square("way/2", 60, 0, 100, 50, building__part="yes", building__levels="1")
    out = {b.id: b for b in resolve_buildings([outline, annex], None)}
    assert out["way/1"].height_m == pytest.approx(19.2) and out["way/2"].height_m == pytest.approx(3.2)
    assert to_metric(out["way/1"].footprint).area == pytest.approx(60 * 50, rel=0.01)


def test_a_part_without_a_height_says_nothing_about_its_building():
    outline = _square("way/1", 0, 0, 100, 50, building="yes", building__levels="6")
    part = _square("way/2", 0, 0, 100, 50, building__part="yes")
    assert "way/1" in {b.id for b in resolve_buildings([outline, part], None)}


def test_a_tower_in_the_middle_leaves_no_hole_in_the_rest():
    # the app reads outer rings only: a hole would be filled at the rest's height
    outline = _square("way/1", 0, 0, 100, 50, building="yes", building__levels="20")
    patio = _square("way/2", 40, 10, 60, 40, building__part="yes", building__levels="1")
    rest = [b.footprint for b in resolve_buildings([outline, patio], None) if b.id.startswith("way/1")]
    # each piece is a building of its own: pieces that touch do not make a valid shape together
    assert rest and all(p.geom_type == "Polygon" and p.is_valid and not p.interiors for p in rest)
    assert sum(to_metric(p).area for p in rest) == pytest.approx(100 * 50 - 20 * 30, rel=0.01)


def test_without_a_cadastre_an_unknown_height_goes_by_the_size_of_the_building():
    from shapely.geometry import box as metric_box
    def height(side):
        shape = to_wgs84(metric_box(430000, 4580000, 430000 + side, 4580000 + side))
        return resolve_buildings([b("way/1", {"building": "yes"}, shape)], None, by_size=True)[0].height_m
    assert (height(6), height(12), height(30)) == (4.0, 7.0, 10.0)       # a shed, a house, a hall
    tall = resolve_buildings([b("way/1", {"building": "yes", "building:levels": "5"},
                                to_wgs84(metric_box(430000, 4580000, 430006, 4580006)))], None, by_size=True)[0]
    assert tall.height_m == 16.0


def test_a_courtyard_in_the_outline_is_not_filled():
    # the app reads outer rings only: a court in the yard would stand on the roof
    ring = to_metric(_square("way/1", 0, 0, 60, 60, building="yes").geom).difference(
        to_metric(_square("way/2", 20, 20, 40, 40, building="yes").geom))
    outline = RawFeature("relation/1", to_wgs84(ring), {"building": "yes", "building:levels": "6"})
    out = resolve_buildings([outline], None)
    assert not any(to_metric(b.footprint).interiors for b in out)
    assert sum(to_metric(b.footprint).area for b in out) == pytest.approx(60 * 60 - 20 * 20, rel=0.01)
