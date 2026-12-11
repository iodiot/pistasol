"""City configuration: everything city-specific lives in cities/<id>/city.json."""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class CityConfig:
    id: str
    name: str
    osm_extract_url: str
    boundary_relation_id: int
    bbox: tuple[float, float, float, float]  # min_lon, min_lat, max_lon, max_lat
    timezone: str
    sources: dict[str, Any] = field(default_factory=dict)
    basemap_margin_deg: float = 0.12
    # Courts, clubs and shade are kept this far around the city boundary (neighbouring towns count too).
    area_buffer_m: float = 0.0
    # Where the map opens, for a city whose middle court is out in the hills.
    center: tuple[float, float] | None = None

    @property
    def basemap_bbox(self) -> tuple[float, float, float, float]:
        """Area drawn on the map: the city bbox plus a margin, so the edges of the view look natural."""
        m = self.basemap_margin_deg
        return (self.bbox[0] - m, self.bbox[1] - m, self.bbox[2] + m, self.bbox[3] + m)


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
        basemap_margin_deg=float(raw.get("basemap_margin_deg", 0.12)),
        area_buffer_m=float(raw.get("area_buffer_m", 0.0)),
        center=tuple(float(v) for v in raw["center"]) if "center" in raw else None,
    )
