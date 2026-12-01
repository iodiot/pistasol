from shapely.geometry import Point, box

from padelpack.osm import RawFeature, RawFeatures
from padelpack.transit import transit_points


def test_fixture_transit(raw):
    kinds = {p.id: (p.kind, p.name) for p in transit_points(raw)}
    assert kinds == {"node/400": ("bus", "Test Bus"), "node/401": ("bicing", "Bicing 1"), "node/402": ("parking", None), "node/405": ("parking", None)}


def test_kind_mapping():
    def f(i, tags, geom=None):
        return RawFeature(f"node/{i}", geom or Point(2.15, 41.4), tags)
    raw = RawFeatures(boundary=box(2, 41, 3, 42), stops=[
        f(1, {"railway": "subway_entrance", "name": "Diagonal"}),
        f(2, {"railway": "station", "station": "subway"}),
        f(3, {"railway": "station", "train": "yes"}),
        f(4, {"railway": "tram_stop", "route_ref": "T4;T5"}),
        f(5, {"public_transport": "platform", "bus": "yes"})],
        parking=[f(6, {"amenity": "bicycle_parking"}, box(2.15, 41.4, 2.1501, 41.4001))])
    got = {p.id: p.kind for p in transit_points(raw)}
    assert got == {"node/1": "metro", "node/2": "metro", "node/3": "rail", "node/4": "tram", "node/5": "bus", "node/6": "bike_parking"}
    tram = next(p for p in transit_points(raw) if p.id == "node/4")
    assert tram.lines == "T4;T5"
    assert next(p for p in transit_points(raw) if p.id == "node/6").point.geom_type == "Point"
