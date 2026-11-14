"""Tolerant parsing of OSM numeric tags such as height and building:levels."""
from __future__ import annotations

import re

_NUMBER = re.compile(r"^\s*(-?\d+(?:[.,]\d+)?)\s*(m|ft|')?\s*$", re.IGNORECASE)
FEET = 0.3048
MAX_LEVELS = 60


def _parse_one(part: str) -> float | None:
    match = _NUMBER.match(part)
    if not match:
        return None
    value = float(match.group(1).replace(",", "."))
    unit = (match.group(2) or "").lower()
    if unit in ("ft", "'"):
        value *= FEET
    return value


def _max_positive(value: str | None) -> float | None:
    if not value:
        return None
    numbers = [n for n in (_parse_one(p) for p in value.split(";")) if n is not None and n > 0]
    return max(numbers) if numbers else None


def parse_metres(value: str | None) -> float | None:
    return _max_positive(value)


def parse_levels(value: str | None) -> float | None:
    levels = _max_positive(value)
    if levels is None or levels > MAX_LEVELS:
        return None
    return levels
