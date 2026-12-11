from padelpack.cli import extra_sources
from padelpack.city import CityConfig


def test_extra_sources_come_from_the_city_file():
    city = CityConfig("x", "X", "", 1, (0, 0, 1, 1), "Europe/Madrid",
                      {"others": [{"name": "Register of sports facilities", "licence": "Open licence", "date": "2026-03-17"}]})
    assert extra_sources(city) == [{"name": "Register of sports facilities", "licence": "Open licence", "date": "2026-03-17"}]
    assert extra_sources(CityConfig("x", "X", "", 1, (0, 0, 1, 1), "Europe/Madrid")) == []
