"""Corrections people send from the app: read, checked, and turned into overrides.

A correction is somebody's word, not a fact: what it says is shown first and written only when asked to (`fix --write`)."""
from __future__ import annotations

import copy
import json
import re
from typing import Any

from shapely.geometry import Point

from .geo import grid_bearing

START = "--- Pista Sol data"
END = "--- end ---"
FORMAT = 1
MAX_TEXT = 200
ACCESS = {"private", "yes"}
ON_SITE = {"showers", "lockers", "changing_rooms", "racket_rental", "cafe_on_site", "parking_on_site"}
TEXTS = {"name", "phone", "website", "opening_hours"}
COURT_FLAGS = {"covered", "indoor", "lit", "hide"}
PLACE = {"lon", "lat"}
NOW = {"covered", "indoor", "lit", "access"}
ID = re.compile(r"^[A-Za-z0-9_./,#:-]{1,120}$")
CITY = re.compile(r"^[a-z][a-z0-9-]{1,40}$")
_DAYS = r"(?:Mo|Tu|We|Th|Fr|Sa|Su|PH)"
_DATE = r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d\d?"
_RULE = rf"(?:{_DATE}(?:,{_DATE})* off|(?:{_DAYS}(?:-{_DAYS})?(?:,{_DAYS}(?:-{_DAYS})?)* )?(?:off|\d\d:\d\d-\d\d:\d\d(?:,\d\d:\d\d-\d\d:\d\d)*))"
OPENING_HOURS = re.compile(rf"^(?:24/7|{_RULE}(?:; ?{_RULE})*)$")


def parse_fix(text: str) -> dict[str, Any]:
    """The data, checked: alone, as the app sends it to iCloud, or in a mail, as it did until 1.0.2.
    Raises ValueError when there is none or it holds what a fix cannot."""
    if text.lstrip().startswith("{"):
        return _read(text)
    text = "\n".join(re.sub(r"^(?:>\s?)+", "", line) for line in text.replace("\u00a0", " ").splitlines())
    start = text.find(START)
    end = text.find(END, start + 1)
    if start < 0 or end < 0:
        raise ValueError("no Pista Sol data in the mail")
    return _read(text[text.find("\n", start) + 1:end].replace("\u201c", '"').replace("\u201d", '"'))


def _read(body: str) -> dict[str, Any]:
    try:
        fix = json.loads(body, strict=False)   # a mail program may have broken a long line inside a string
    except json.JSONDecodeError as e:
        raise ValueError(f"the data cannot be read: {e}") from None
    _check(fix)
    return fix


def _check(fix: Any) -> None:
    if not isinstance(fix, dict) or fix.get("pista_sol_fix") != FORMAT:
        raise ValueError("not a fix this tool reads")
    if not isinstance(fix.get("city"), str) or not CITY.match(fix["city"]):
        raise ValueError("city: not a city's id")
    for key in ("court", "club"):
        value = fix.get(key)
        if value is None and key == "club":
            continue
        if not isinstance(value, str) or not ID.match(value):
            raise ValueError(f"{key}: not an id")
    for group, allowed in (("court_changes", COURT_FLAGS | PLACE | {"number", "bearing_deg", "access"}),
                           ("club_changes", TEXTS | ON_SITE | {"courts_total"})):
        changes = fix.get(group, {})
        if not isinstance(changes, dict):
            raise ValueError(f"{group}: not a table")
        for field, change in changes.items():
            if field not in allowed:
                raise ValueError(f"{group}: unknown field {field}")
            if not isinstance(change, dict) or "to" not in change:
                raise ValueError(f"{field}: no new value")
            if not _fits(field, change["to"]):
                raise ValueError(f"{field}: {change['to']!r} does not fit")


    now = fix.get("court_now", {})
    if not isinstance(now, dict):
        raise ValueError("court_now: not a table")
    for field in NOW & now.keys():
        as_mapped = field == "access" and isinstance(now[field], str) and re.fullmatch(r"[a-z]{1,20}", now[field])
        if not as_mapped and not _fits(field, now[field]):
            raise ValueError(f"court_now: {field}: {now[field]!r} does not fit")
    for field in ("lon", "lat", "bearing_deg"):
        if not _fits(field, fix.get(field)):
            raise ValueError(f"{field}: {fix[field]!r} does not fit")


def _fits(field: str, v: Any) -> bool:
    if v is None:
        return True
    number = isinstance(v, (int, float)) and not isinstance(v, bool)
    if field in COURT_FLAGS | ON_SITE:
        return isinstance(v, bool)
    if field == "number":
        return isinstance(v, str) and re.fullmatch(r"\d{1,2}", v) is not None
    if field == "bearing_deg":
        return number and 0 <= v <= 360
    if field == "lon":
        return number and -20 <= v <= 10     # Spain and its islands
    if field == "lat":
        return number and 25 <= v <= 45
    if field == "access":
        return v in ACCESS
    if field == "courts_total":
        return number and v == int(v) and 1 <= v <= 60
    if field == "website":
        return isinstance(v, str) and len(v) <= MAX_TEXT and re.match(r"^(https?://)?[\w.-]+\.\w{2,}", v) is not None
    return isinstance(v, str) and 0 < len(v) <= MAX_TEXT


def apply_fix(overrides: dict, fix: dict) -> tuple[dict, list[str]]:
    """The overrides with the fix in them, and what a person has to look at. The ones given are left alone."""
    out = copy.deepcopy(overrides)
    notes: list[str] = []
    court = fix["court"]
    changes = {k: c["to"] for k, c in fix.get("court_changes", {}).items()}
    _apply_court(out, fix, court, changes, notes)

    club_id = fix.get("club")
    for field, change in fix.get("club_changes", {}).items():
        value = change["to"]
        if club_id is None:
            notes.append(f"{field} = {value!r}, but the court has no club")
        elif value is None:
            notes.append(f"{field} is said to be wrong ({change.get('from')!r}), with nothing in its place")
        elif field == "opening_hours" and not OPENING_HOURS.match(value):
            notes.append(f"opening hours in the person's own words, to be rewritten: {value!r}")
        else:
            if field == "website" and not value.startswith("http"):
                value = "https://" + value
            out.setdefault("clubs", {}).setdefault(club_id, {})[field] = value
    if comment := (fix.get("comment") or "").strip():
        notes.append(f"comment: {comment}")
    return out, notes


def _apply_court(out: dict, fix: dict, court: str, changes: dict, notes: list[str]) -> None:
    added = out.get("add_courts", {})
    if changes.pop("hide", False):
        if court in added:
            del added[court]
        else:
            out.setdefault("hide", []).append(court)
        return
    if "bearing_deg" in changes and changes["bearing_deg"] is not None:
        # the app's bearings are from true north, the overrides' from the grid's (as read off the photo)
        changes["bearing_deg"] = round(grid_bearing(changes["bearing_deg"], Point(fix["lon"], fix["lat"])), 1)
    for field in [f for f, v in changes.items() if v is None]:
        del changes[field]
        notes.append(f"the court's {field} is said to be wrong, with nothing in its place")
    if not changes:
        return
    if court in added:
        added[court].update(changes)
    elif PLACE & changes.keys():
        # the map draws its shape where it is: hidden, and one placed by hand in its stead
        out.setdefault("hide", []).append(court)
        entry = {"club": fix["club"]} if fix.get("club") else {}
        entry |= {"lon": fix["lon"], "lat": fix["lat"]}
        if fix.get("bearing_deg") is not None:
            entry["bearing_deg"] = round(grid_bearing(fix["bearing_deg"], Point(fix["lon"], fix["lat"])), 1)
        now = fix.get("court_now", {})
        entry |= {f: now[f] for f in sorted(NOW & now.keys()) if now[f] not in (None, False)}
        if fix.get("court_number") and now and not now.get("number_estimated"):
            entry["number"] = fix["court_number"]
        out.setdefault("add_courts", {})[f"fix/{court}"] = entry | changes
    else:
        out.setdefault("courts", {}).setdefault(court, {}).update(changes)


def describe(fix: dict) -> list[str]:
    """What the fix says, a line each."""
    lines = [f"{fix.get('club_name') or 'unnamed club'}, court {fix.get('court_number') or '?'} "
             f"({fix['city']} {fix.get('pack')}): {fix['court']}, club {fix.get('club')}",
             f"app {fix.get('app')}, iOS {fix.get('ios')}, {fix.get('device')}, {fix.get('language')}, sent {fix.get('sent')}",
             f"https://www.openstreetmap.org/?mlat={fix.get('lat')}&mlon={fix.get('lon')}#map=19/{fix.get('lat')}/{fix.get('lon')}"]
    for group in ("court_changes", "club_changes"):
        lines += [f"  {field}: {c.get('from')!r} -> {c['to']!r}" for field, c in fix.get(group, {}).items()]
    return lines
