"""Generates tests/fixtures/mini.osm. Run: uv run python tests/make_fixture.py"""
from pathlib import Path

nodes, ways, rels = [], [], []
_next = [1000]


def node(lon, lat, tags=None, nid=None):
    nid = nid or _next[0]
    _next[0] += 1
    nodes.append((nid, lon, lat, tags or {}))
    return nid


def box(wid, lon1, lat1, lon2, lat2, tags):
    ids = [node(lon1, lat1), node(lon2, lat1), node(lon2, lat2), node(lon1, lat2)]
    ways.append((wid, ids + [ids[0]], tags))


# city boundary: square 2.10..2.20 x 41.35..41.45
box(10, 2.10, 41.35, 2.20, 41.45, {})
rels.append((347950, [("way", 10, "outer")],
             {"type": "boundary", "boundary": "administrative", "admin_level": "8", "name": "Barcelona"}))
# club area with two courts
box(200, 2.14990, 41.39990, 2.15040, 41.40040, {"leisure": "sports_centre", "name": "Club Test",
                                                "website": "https://club.test", "phone": "+34 900 000 000",
                                                "addr:street": "Carrer Test", "addr:housenumber": "1",
                                                "opening_hours": "Mo-Su 08:00-23:00"})
box(101, 2.15000, 41.40000, 2.15024, 41.40009, {"leisure": "pitch", "sport": "padel", "lit": "yes"})
box(102, 2.15000, 41.40020, 2.15024, 41.40029, {"leisure": "pitch", "sport": "padel;tennis", "lit": "no"})
# roof over court 101
box(300, 2.14998, 41.39998, 2.15026, 41.40011, {"building": "roof"})
# node court
node(2.17, 41.42, {"leisure": "pitch", "sport": "padel"}, nid=103)
# court outside the boundary but inside bbox
box(104, 2.22000, 41.40000, 2.22024, 41.40009, {"leisure": "pitch", "sport": "padel"})
# tennis court (ignored)
box(105, 2.16000, 41.40000, 2.16030, 41.40015, {"leisure": "pitch", "sport": "tennis"})
# buildings
box(301, 2.16000, 41.41000, 2.16020, 41.41020, {"building": "yes", "height": "15 m"})
box(302, 2.16100, 41.41000, 2.16120, 41.41020, {"building": "apartments", "building:levels": "4"})
box(303, 2.16200, 41.41000, 2.16220, 41.41020, {"building": "yes"})
# buildings just outside the boundary: ~85 m (kept for shade) and ~850 m (dropped)
box(304, 2.20100, 41.40000, 2.20120, 41.40020, {"building": "yes"})
box(305, 2.21000, 41.40000, 2.21020, 41.40020, {"building": "yes"})
# canopy part with zero levels (dropped)
box(306, 2.16300, 41.41000, 2.16320, 41.41020, {"building:part": "yes", "building:levels": "0"})
# sports shop selling padel gear (not a court)
node(2.158, 41.405, {"shop": "sports", "sport": "padel", "name": "Padel Shop"}, nid=403)
# amenities around the club way/200 (centroid ~2.15015, 41.40015)
node(2.15087, 41.40015, {"amenity": "cafe", "name": "Cafe Test"}, nid=404)          # ~60 m east
node(2.15494, 41.40015, {"amenity": "parking"}, nid=405)                            # ~400 m east
# named padel places: one next to the unnamed node court 103, one far from any court (indoor club, no mapped courts)
node(2.1702, 41.4201, {"leisure": "sports_centre", "name": "Bela Padel Center", "website": "https://bela.test"}, nid=406)
node(2.1900, 41.4300, {"leisure": "sports_centre", "sport": "padel", "name": "GO! Padel Indoor"}, nid=407)
node(2.1550, 41.4060, {"amenity": "cafe", "name": "Padel Bar"}, nid=408)        # a café, not a club
# transit and parking
node(2.155, 41.405, {"highway": "bus_stop", "name": "Test Bus"}, nid=400)
node(2.156, 41.405, {"amenity": "bicycle_rental", "network": "Bicing", "name": "Bicing 1"}, nid=401)
node(2.157, 41.405, {"amenity": "parking"}, nid=402)


def esc(v):
    return v.replace("&", "&amp;").replace('"', "&quot;").replace("<", "&lt;")


def tags_xml(t):
    return "".join(f'<tag k="{esc(k)}" v="{esc(v)}"/>' for k, v in t.items())


lines = ['<?xml version="1.0" encoding="UTF-8"?>', '<osm version="0.6" generator="fixture">']
for nid, lon, lat, t in sorted(nodes):
    lines.append(f'<node id="{nid}" version="1" lat="{lat:.7f}" lon="{lon:.7f}">{tags_xml(t)}</node>')
for wid, refs, t in sorted(ways):
    lines.append(f'<way id="{wid}" version="1">' + "".join(f'<nd ref="{r}"/>' for r in refs) + tags_xml(t) + "</way>")
for rid, members, t in rels:
    m = "".join(f'<member type="{ty}" ref="{ref}" role="{role}"/>' for ty, ref, role in members)
    lines.append(f'<relation id="{rid}" version="1">{m}{tags_xml(t)}</relation>')
lines.append("</osm>")
(Path(__file__).parent / "fixtures" / "mini.osm").write_text("\n".join(lines) + "\n", encoding="utf-8")
