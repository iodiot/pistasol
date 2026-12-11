"""Hand-written corrections from cities/<id>/overrides.json, applied last."""
from __future__ import annotations

from shapely.affinity import rotate
from shapely.geometry import MultiPoint, Point, box

from .clubs import Club
from .courts import NOMINAL_LENGTH_M, NOMINAL_WIDTH_M, Court
from .geo import to_metric, to_wgs84

COURT_FIELDS = {"indoor", "covered", "lit", "bearing_deg", "surface", "access", "fee", "name", "verified", "number"}
ON_SITE_FIELDS = {"showers", "lockers", "changing_rooms", "racket_rental", "cafe_on_site", "parking_on_site"}
CLUB_FIELDS = ({"name", "aliases", "website", "phone", "address", "opening_hours", "playtomic_url", "note", "verified",
                "courts_total", "courts_under_roof"}
               | ON_SITE_FIELDS)
ADD_FIELDS = {"club", "lon", "lat", "bearing_deg", "width_m", "length_m"} | (COURT_FIELDS - {"bearing_deg"})
LANGUAGES = {"en", "es", "ca", "uk"}


def _added_court(cid: str, fields: dict) -> Court:
    """A standard court the map lacks, placed by hand from the aerial photo: its centre and its long side's bearing.

    Without a bearing (a court inside a hall, or one no photo shows yet) it is a point, like a court the map only marks."""
    point = Point(fields["lon"], fields["lat"])
    court = Court(id=cid, polygon=None, centroid=point, bearing_deg=None, length_m=None, width_m=None, plausible=False,
                  surface=None, lit=None, indoor=None, covered=None, access=None, fee=None, name=None)
    if "bearing_deg" in fields:
        centre = to_metric(point)
        width = float(fields.get("width_m", NOMINAL_WIDTH_M))       # a single court is as long, but 6 m wide
        length = float(fields.get("length_m", NOMINAL_LENGTH_M))    # some single courts are shorter still
        hl, hw = length / 2, width / 2
        rect = rotate(box(centre.x - hw, centre.y - hl, centre.x + hw, centre.y + hl), -fields["bearing_deg"],
                      origin=(centre.x, centre.y))
        court.polygon, court.bearing_deg, court.plausible = to_wgs84(rect), float(fields["bearing_deg"]), True
        court.length_m, court.width_m = length, width
    for key, value in fields.items():
        if key in COURT_FIELDS - {"bearing_deg"}:
            setattr(court, key, value)
    return court


def _check(kind: str, item_id: str, fields: dict, allowed: set[str]) -> None:
    unknown = set(fields) - allowed
    if unknown:
        raise ValueError(f"{kind} {item_id}: unknown override fields {sorted(unknown)}")
    note = fields.get("note")
    if note is not None:
        if "en" not in note:
            raise ValueError(f"{kind} {item_id}: note needs an 'en' text")
        extra = set(note) - LANGUAGES
        if extra:
            raise ValueError(f"{kind} {item_id}: unsupported note languages {sorted(extra)}")


def loose_added_courts(overrides: dict) -> list[Court]:
    """Added courts that name no club: found on the photo where the map has none, they are clustered into clubs
    with the mapped courts."""
    out = []
    for cid, fields in overrides.get("add_courts", {}).items():
        _check("added court", cid, fields, ADD_FIELDS)
        if "club" not in fields:
            out.append(_added_court(cid, fields))
    return out


def apply_overrides(courts: list[Court], clubs: list[Club], overrides: dict) -> tuple[list[Court], list[Club], list[str]]:
    warnings: list[str] = []
    club_by_id = {c.id: c for c in clubs}
    courts = list(courts)
    for cid, fields in overrides.get("add_courts", {}).items():
        _check("added court", cid, fields, ADD_FIELDS)
        if "club" not in fields:
            continue            # added before the clubs were built (loose_added_courts)
        club = club_by_id.get(fields["club"])
        if club is None:
            warnings.append(f"stale override: add {cid} to {fields['club']}")
            continue
        courts.append(_added_court(cid, fields))
        club.court_ids.append(cid)
    court_by_id = {c.id: c for c in courts}

    for cid, fields in overrides.get("courts", {}).items():
        _check("court", cid, fields, COURT_FIELDS)
        court = court_by_id.get(cid)
        if court is None:
            warnings.append(f"stale override: {cid}")
            continue
        for key, value in fields.items():
            setattr(court, key, value)
        if "bearing_deg" in fields and not court.plausible:     # a direction is believed only of a court of a court's size
            court.plausible, court.length_m, court.width_m = True, NOMINAL_LENGTH_M, NOMINAL_WIDTH_M

    for source_id, target_id in overrides.get("merge_clubs", []):
        source, target = club_by_id.get(source_id), club_by_id.get(target_id)
        if source is None or target is None:
            warnings.append(f"stale override: merge {source_id} -> {target_id}")
            continue
        target.court_ids = sorted(set(target.court_ids) | set(source.court_ids))
        del club_by_id[source_id]

    # a club's courts that are really its neighbour's, under a new id
    for club_id, split in overrides.get("split_clubs", {}).items():
        _check("split", club_id, split, {"from", "courts"})
        source = club_by_id.get(split["from"])
        taken = [cid for cid in split["courts"] if source is not None and cid in source.court_ids]
        warnings += [f"stale override: split {cid} from {split['from']}" for cid in split["courts"] if cid not in taken]
        if not taken:
            continue
        source.court_ids = [cid for cid in source.court_ids if cid not in taken]
        where = [court_by_id[cid].centroid for cid in taken]
        club_by_id[club_id] = Club(id=club_id, name=None, court_ids=taken, centroid=MultiPoint(where).centroid)

    for club_id, fields in overrides.get("clubs", {}).items():
        _check("club", club_id, fields, CLUB_FIELDS)
        club = club_by_id.get(club_id)
        if club is None:
            warnings.append(f"stale override: {club_id}")
            continue
        for key, value in fields.items():
            if key in ON_SITE_FIELDS:
                club.on_site[key] = bool(value)
            elif key == "aliases":
                # names people know the club by, added to the ones the map already has
                club.aliases += [a for a in value if a not in club.aliases and a != club.name]
            else:
                setattr(club, key, value)

    hidden = set()
    for hid in overrides.get("hide", []):
        if hid in court_by_id:
            hidden.add(hid)
        else:
            warnings.append(f"stale override: {hid}")
    kept_courts = [c for c in courts if c.id not in hidden]
    kept_clubs = []
    for club in club_by_id.values():
        club.court_ids = [cid for cid in club.court_ids if cid not in hidden]
        if club.court_ids:
            kept_clubs.append(club)
    return kept_courts, sorted(kept_clubs, key=lambda c: c.id), warnings
