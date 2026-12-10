"""Markdown review report: counts, unverified clubs with links, warnings."""
from __future__ import annotations

from pathlib import Path

from .clubs import Club
from .courts import Court


def _osm_link(osm_id: str) -> str:
    if osm_id.startswith("cluster/"):
        osm_id = osm_id.removeprefix("cluster/")
    return f"https://www.openstreetmap.org/{osm_id}"


def _imagery_link(club: Club) -> str:
    # iD editor offers the ICGC orthophoto as a background layer.
    return f"https://www.openstreetmap.org/edit?editor=id#map=20/{club.centroid.y:.6f}/{club.centroid.x:.6f}"


def write_report(courts: list[Court], clubs: list[Club], warnings: list[str], path: Path) -> None:
    by_id = {c.id: c for c in courts}
    lines = ["# City pack review", "",
             f"- Courts: {len(courts)}",
             f"- Plausible court shapes: {sum(c.plausible for c in courts)}",
             f"- With orientation: {sum(c.bearing_deg is not None for c in courts)}",
             f"- Indoor: {sum(c.indoor is True for c in courts)}, covered: {sum(c.covered is True for c in courts)}, "
             f"unknown: {sum(c.indoor is None and c.covered is None for c in courts)}",
             f"- Verified courts: {sum(c.verified for c in courts)}",
             f"- Clubs: {len(clubs)} (named {sum(bool(c.name) for c in clubs)}, verified {sum(c.verified for c in clubs)})",
             "", "## Unverified clubs", "",
             "| Club | Name | Courts | Indoor/covered | OSM | Imagery | Website |",
             "|---|---|---|---|---|---|---|"]
    for club in clubs:
        if club.verified:
            continue
        flags = ",".join(
            "in" if by_id[cid].indoor else "roof" if by_id[cid].covered else "?" for cid in club.court_ids if cid in by_id)
        aka = f" (also {', '.join(club.aliases)})" if club.aliases else ""
        lines.append(f"| `{club.id}` | {club.name or '—'}{aka} | {len(club.court_ids)} | {flags} | "
                     f"[osm]({_osm_link(club.id)}) | [imagery]({_imagery_link(club)}) | {club.website or '—'} |")
    lines += ["", "## Warnings", ""] + ([f"- {w}" for w in warnings] or ["- none"])
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
