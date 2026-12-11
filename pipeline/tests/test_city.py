import pytest
from conftest import REPO_ROOT
from padelpack.city import load_city


def test_load_city():
    c = load_city("barcelona", REPO_ROOT)
    assert c.id == "barcelona"
    assert c.timezone == "Europe/Madrid"
    assert c.bbox[0] < c.bbox[2] and c.bbox[1] < c.bbox[3]
    assert c.boundary_relation_id == 347950
    assert "trees_csv" in c.sources


def test_basemap_bbox_has_margin_around_the_city():
    c = load_city("barcelona", REPO_ROOT)
    b = c.basemap_bbox
    m = c.basemap_margin_deg
    assert b[0] == pytest.approx(c.bbox[0] - m) and b[2] == pytest.approx(c.bbox[2] + m)
    assert b[1] == pytest.approx(c.bbox[1] - m) and b[3] == pytest.approx(c.bbox[3] + m)
    assert c.area_buffer_m == 7000


def test_a_city_can_say_where_its_map_opens():
    from pathlib import Path
    root = Path(__file__).resolve().parents[2]
    assert load_city("barcelona", root).center == (2.162, 41.393)
    assert load_city("madrid", root).center is None
