import hashlib
import json

from padelpack.index import RELEASE_URL, to_drop, to_upload, write_index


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
    sha = hashlib.sha256(b"sqlite valencia").hexdigest()
    assert files["pack.sqlite"]["url"] == f"{RELEASE_URL}/valencia-pack-{sha[:12]}.sqlite"


def test_a_changed_file_has_a_link_of_its_own_and_an_unchanged_one_keeps_its_link(tmp_path):
    d = _pack(tmp_path, "porto", "Porto", "20261211.1")
    def links():
        return {f["name"]: f["url"] for f in json.loads(write_index(tmp_path).read_text())["cities"][0]["files"]}
    before = links()
    (d / "pack.sqlite").write_bytes(b"newer")
    after = links()
    assert after["pack.sqlite"] != before["pack.sqlite"]
    assert after["basemap.pmtiles"] == before["basemap.pmtiles"]


def test_only_files_the_release_lacks_are_uploaded(tmp_path):
    d = _pack(tmp_path, "porto", "Porto", "20261211.1")
    index = json.loads(write_index(tmp_path).read_text())
    every = to_upload(index, tmp_path, have=[])
    assert {path.name for path in every.values()} == {"pack.sqlite", "manifest.json", "basemap.pmtiles"}
    (d / "pack.sqlite").write_bytes(b"newer")
    newer = json.loads(write_index(tmp_path).read_text())
    changed = to_upload(newer, tmp_path, have=list(every))
    assert list(changed.values()) == [d / "pack.sqlite"]


def test_files_of_the_list_before_stay_for_apps_that_still_read_it(tmp_path):
    d = _pack(tmp_path, "porto", "Porto", "20261211.1")
    lists = []
    for body in (b"one", b"two", b"three"):
        (d / "pack.sqlite").write_bytes(body)
        lists.append(json.loads(write_index(tmp_path).read_text()))
    names = [sorted(to_upload(i, tmp_path, have=[])) for i in lists]
    have = sorted({n for some in names for n in some} | {"cities.json", "notes.txt"})
    oldest = next(n for n in names[0] if n not in names[1])
    assert to_drop(lists[2], lists[1], have) == [oldest]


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
