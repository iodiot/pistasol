"""City configuration: everything city-specific lives in cities/<id>/city.json."""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path


@dataclass(frozen=True)
class CityConfig:
    id: str
    name: str
    osm_extract_url: str
    boundary_relation_id: int
    bbox: tuple[float, float, float, float]  # min_lon, min_lat, max_lon, max_lat
    timezone: str
    sources: dict[str, str] = field(default_factory=dict)


def city_dir(city_id: str, root: Path) -> Path:
    return root / "cities" / city_id


def load_city(city_id: str, root: Path) -> CityConfig:
    raw = json.loads((city_dir(city_id, root) / "city.json").read_text(encoding="utf-8"))
    return CityConfig(
        id=raw["id"],
        name=raw["name"],
        osm_extract_url=raw["osm_extract_url"],
        boundary_relation_id=int(raw["boundary_relation_id"]),
        bbox=tuple(float(v) for v in raw["bbox"]),
        timezone=raw["timezone"],
        sources=dict(raw.get("sources", {})),
    )
