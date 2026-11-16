"""Street trees from Barcelona's open inventory, with canopy size estimated by category."""
from __future__ import annotations

import csv
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

import shapely
from shapely.geometry import Point
from shapely.geometry.base import BaseGeometry

# (height_m, canopy_radius_m). In the inventory PRIMERA holds the smallest species and
# EXEMPLAR the largest (mostly plane trees), so sizes grow along this order.
CATEGORY_SIZE = {
    "PRIMERA": (6.0, 2.5),
    "SEGONA": (10.0, 3.5),
    "TERCERA": (15.0, 5.0),
    "EXEMPLAR": (20.0, 6.0),
}
PALM_SIZE = (12.0, 2.0)
UNKNOWN_SIZE = (8.0, 2.5)


@dataclass(frozen=True)
class Tree:
    id: str
    point: Point  # WGS84
    height_m: float
    canopy_radius_m: float
    canopy_source: Literal["bcn_category_estimate"] = "bcn_category_estimate"


def _size(row: dict[str, str]) -> tuple[float, float]:
    if "PALMERA" in row.get("tipus_element", "").upper():
        return PALM_SIZE
    return CATEGORY_SIZE.get(row.get("categoria_arbrat", "").strip().upper(), UNKNOWN_SIZE)


def load_trees(csv_path: Path, boundary: BaseGeometry) -> list[Tree]:
    shapely.prepare(boundary)
    trees = []
    with open(csv_path, encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            try:
                point = Point(float(row["longitud"]), float(row["latitud"]))
            except (KeyError, ValueError):
                continue
            if not boundary.contains(point):
                continue
            height, radius = _size(row)
            trees.append(Tree(row["codi"], point, height, radius))
    return trees
