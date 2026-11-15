from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path(__file__).resolve().parent / "fixtures"

import pytest

from padelpack.city import CityConfig


@pytest.fixture(scope="session")
def test_city():
    return CityConfig(id="test", name="Test", osm_extract_url="", boundary_relation_id=347950,
                      bbox=(2.05, 41.31, 2.24, 41.47), timezone="Europe/Madrid", sources={})


@pytest.fixture(scope="session")
def raw(test_city):
    from padelpack.osm import extract
    return extract(FIXTURES / "mini.osm", test_city)
