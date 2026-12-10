import pytest
from shapely.geometry import box

from conftest import FIXTURES
from padelpack.trees import load_trees

CITY = box(2.0, 41.3, 2.3, 41.5)


@pytest.fixture(scope="module")
def trees():
    return {t.id: t for t in load_trees(FIXTURES / "trees_sample.csv", CITY)}


def test_exemplar_tree(trees):
    t = trees["0000423AR"]
    assert (t.height_m, t.canopy_radius_m, t.canopy_source) == (20, 6, "bcn_category_estimate")
    assert t.point.x == pytest.approx(2.1651098) and t.point.y == pytest.approx(41.4378722)


def test_palm_uses_palm_size(trees):
    t = trees["0000692AR"]
    assert (t.height_m, t.canopy_radius_m) == (12, 2)


def test_all_sample_rows_loaded(trees):
    assert len(trees) == 20


def test_outside_boundary_and_missing_coords_skipped(tmp_path):
    src = (FIXTURES / "trees_sample.csv").read_text(encoding="utf-8").splitlines()
    header, row = src[0], src[1]
    bad = row.replace('"41.4378722","2.1651098"', '"",""').replace("0000423AR", "NOCOORD")
    p = tmp_path / "t.csv"
    p.write_text("\n".join([header, row, bad]) + "\n", encoding="utf-8")
    assert [t.id for t in load_trees(p, CITY)] == ["0000423AR"]
    assert load_trees(p, box(0, 0, 1, 1)) == []


def test_valencia_inventory_gives_height_and_crown_from_its_classes():
    from shapely.geometry import box
    from padelpack.trees import load_trees_geojson
    valencia = box(-0.45, 39.40, -0.30, 39.55)
    trees = {t.id: t for t in load_trees_geojson(FIXTURES / "trees_valencia_sample.geojsonl", valencia)}
    assert sorted(trees) == ["1", "2", "3", "4"]            # the Barcelona point is outside
    assert (trees["1"].height_m, trees["1"].canopy_radius_m) == (6.0, 3.0)
    assert (trees["2"].height_m, trees["2"].canopy_radius_m) == (10.0, 1.0)
    assert (trees["3"].height_m, trees["3"].canopy_radius_m) == (14.0, 7.0)
    assert (trees["4"].height_m, trees["4"].canopy_radius_m) == (8.0, 2.5)   # no data: a middling tree
    assert trees["1"].canopy_source == "inventory_classes"
