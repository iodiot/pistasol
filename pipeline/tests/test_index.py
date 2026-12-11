import hashlib
import json

from padelpack.index import RELEASE_URL, write_index


def _pack(root, city, name, version):
    d = root / "build" / city
    d.mkdir(parents=True)
    (d / "manifest.json").write_text(json.dumps({"city": city, "name": name, "version": version,
                                                 "bbox": [1, 2, 3, 4], "center": [2, 3]}))
    (d / "pack.sqlite").write_bytes(b"sqlite " + city.encode())
    (d / "basemap.pmtiles").write_bytes(b"tiles")
    return d


def test_index_lists_every_built_city_with_its_files(tmp_path):
    _pack(tmp_path, "barcelona", "Barcelona", "20261210.16")
    _pack(tmp_path, "valencia", "València", "20261210.18")
    out = write_index(tmp_path)
    index = json.loads(out.read_text())
    assert index["format"] == 1
    assert [c["id"] for c in index["cities"]] == ["barcelona", "valencia"]
    vlc = index["cities"][1]
    assert vlc["name"] == "València" and vlc["version"] == "20261210.18" and vlc["pack_format"] == 2
    assert vlc["bbox"] == [1, 2, 3, 4] and vlc["center"] == [2, 3]
    files = {f["name"]: f for f in vlc["files"]}
    assert sorted(files) == ["basemap.pmtiles", "manifest.json", "pack.sqlite"]
    assert files["pack.sqlite"]["bytes"] == len(b"sqlite valencia")
    assert files["pack.sqlite"]["sha256"] == hashlib.sha256(b"sqlite valencia").hexdigest()
    assert files["pack.sqlite"]["url"] == f"{RELEASE_URL}/valencia-pack.sqlite"


def test_index_says_which_country_a_city_is_in(tmp_path):
    _pack(tmp_path, "porto", "Porto", "20261211.1")
    _pack(tmp_path, "elsewhere", "Elsewhere", "20261211.1")
    config = tmp_path / "cities" / "porto"
    config.mkdir(parents=True)
    (config / "city.json").write_text(json.dumps({"id": "porto", "country": "PT"}))
    cities = {c["id"]: c for c in json.loads(write_index(tmp_path).read_text())["cities"]}
    assert cities["porto"]["country"] == "PT"
    assert "country" not in cities["elsewhere"]
