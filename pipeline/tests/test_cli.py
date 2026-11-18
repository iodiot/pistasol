import json
import shutil

from conftest import FIXTURES, REPO_ROOT
from padelpack.cli import main


def test_build_fixture_city(tmp_path):
    city = tmp_path / "cities" / "test"
    city.mkdir(parents=True)
    cfg = json.loads((REPO_ROOT / "cities" / "barcelona" / "city.json").read_text())
    cfg.update(id="test", name="Test", sources={})
    (city / "city.json").write_text(json.dumps(cfg))
    (city / "overrides.json").write_text(json.dumps({"clubs": {"way/200": {"verified": True}}, "courts": {}, "hide": [], "merge_clubs": []}))
    code = main(["build", "test", "--root", str(tmp_path), "--osm", str(FIXTURES / "mini.osm"), "--no-tiles"])
    out = tmp_path / "build" / "test"
    assert code == 0
    assert (out / "pack.sqlite").exists() and (out / "manifest.json").exists() and (out / "report.md").exists()
    assert "verified 1" in (out / "report.md").read_text()
