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


def test_a_city_left_out_of_a_publish_stays_on_the_list_as_it_is_published(tmp_path):
    _pack(tmp_path, "madrid", "Madrid", "20261212.2")     # built again here, and not for publishing
    _pack(tmp_path, "porto", "Porto", "20261212.1")
    _pack(tmp_path, "sevilla", "Sevilla", "20261212.1")   # never published
    live = {"format": 1, "cities": [{"id": "madrid", "version": "20261211.6", "files": []},
                                    {"id": "porto", "version": "20261211.6", "files": []}]}
    index = json.loads(write_index(tmp_path, skip=["madrid", "sevilla"], published=live).read_text())
    assert {c["id"]: c["version"] for c in index["cities"]} == {"madrid": "20261211.6", "porto": "20261212.1"}
