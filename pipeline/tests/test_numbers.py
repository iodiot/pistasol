import pytest
from padelpack.numbers import parse_levels, parse_metres


@pytest.mark.parametrize("raw,expected", [
    ("15", 15.0), ("15 m", 15.0), ("15.5m", 15.5), ("12;15", 15.0),
    ("50 ft", 15.24), ("", None), (None, None), ("tall", None), ("-3", None),
    ("12,5", 12.5)])
def test_parse_metres(raw, expected):
    assert parse_metres(raw) == (pytest.approx(expected) if expected is not None else None)


@pytest.mark.parametrize("raw,expected", [
    ("4", 4.0), ("3.5", 3.5), ("2;5", 5.0), ("ground", None), ("0", None), ("120", None), (None, None)])
def test_parse_levels(raw, expected):
    assert parse_levels(raw) == (pytest.approx(expected) if expected is not None else None)
