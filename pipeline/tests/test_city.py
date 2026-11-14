from conftest import REPO_ROOT
from padelpack.city import load_city


def test_load_city():
    c = load_city("barcelona", REPO_ROOT)
    assert c.id == "barcelona"
    assert c.timezone == "Europe/Madrid"
    assert c.bbox[0] < c.bbox[2] and c.bbox[1] < c.bbox[3]
    assert c.boundary_relation_id == 347950
    assert "trees_csv" in c.sources
