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


def test_trees_from_a_projected_csv(tmp_path):
    # Madrid's inventory: UTF-8 with a BOM, ";" between fields, UTM 30N metres, heights with a decimal comma
    path = tmp_path / "trees.csv"
    path.write_text("﻿ASSETNUM;X;Y;ALTURA_TOTAL\r\n"
                    "1;440300.0;4474600.0;12\r\n"
                    "2;440310.0;4474600.0;0,5\r\n"        # a sapling: no shade worth drawing
                    "3;440320.0;4474600.0;\r\n"           # no height recorded
                    "4;999999.0;4474600.0;10\r\n", encoding="utf-8")   # outside the area
    from padelpack.trees import load_trees_projected_csv
    area = box(-3.72, 40.40, -3.68, 40.43)
    columns = {"id": "ASSETNUM", "x": "X", "y": "Y", "height": "ALTURA_TOTAL", "crs": "EPSG:25830", "delimiter": ";"}
    trees = load_trees_projected_csv(path, area, columns)
    assert [t.id for t in trees] == ["1", "3"]
    t = trees[0]
    assert t.point.x == pytest.approx(-3.7037, abs=0.0002) and t.point.y == pytest.approx(40.4199, abs=0.0002)
    assert t.height_m == 12 and 2.5 <= t.canopy_radius_m <= 4.5
    assert trees[1].height_m == 8.0              # unknown height: a middling tree


def test_porto_inventory_gives_age_and_kind(tmp_path):
    from padelpack.trees import load_trees_aged_csv
    path = tmp_path / "trees.csv"
    path.write_text("'objectid','Espécie da árvore','Nome comum','Idade da árvore','esriGeometryPoint'\n"
                    "1,'Platanus x acerifolia','Plataneiro','41-50','-44325.17,165193.41'\n"
                    "2,'Camellia japonica','Cameleira; Japoneira','41-50','-44325.17,165193.41'\n"     # stays small
                    "3,'Phoenix canariensis','Palmeira-das-Canárias','41-50','-44325.17,165193.41'\n"
                    "4,'Cupressus sempervirens','Cipreste','21-30','-44325.17,165193.41'\n"            # narrow
                    "5,'Tilia x vulgaris','Tília','','-44325.17,165193.41'\n"                          # no age: middling
                    "6,'Tilia x vulgaris','Tília','sup 100','-44325.17,165193.41'\n"
                    "7,'Tilia x vulgaris','Tília','41-50','90000.0,165193.41'\n"                       # far away
                    "8,'Tilia x vulgaris','Tília','41-50',''\n", encoding="utf-8")
    trees = {t.id: t for t in load_trees_aged_csv(path, box(-8.80, 41.0, -8.50, 41.3), "EPSG:3763")}
    assert sorted(trees) == ["1", "2", "3", "4", "5", "6"]
    assert trees["1"].point.x == pytest.approx(-8.66, abs=0.01) and trees["1"].point.y == pytest.approx(41.15, abs=0.01)
    assert trees["1"].height_m == 15.0 and trees["2"].height_m == 5.0
    assert (trees["3"].height_m, trees["3"].canopy_radius_m) == (12.0, 2.0)
    assert trees["4"].canopy_radius_m == 1.5 < trees["1"].canopy_radius_m
    assert trees["5"].height_m == 8.0 and trees["6"].height_m == 20.0
