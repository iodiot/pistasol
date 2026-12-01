#!/bin/sh
# Rebuilds the small city pack used by the app's PistaSolKit tests from tests/fixtures/mini.osm.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
mkdir -p "$tmp/cities/test"
python3 - "$here/../cities/barcelona/city.json" "$tmp/cities/test/city.json" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
c.update(id="test", name="Test", area_buffer_m=0, bbox=[2.05, 41.31, 2.24, 41.47])
json.dump(c, open(sys.argv[2], "w"))
PY
echo '{"courts": {}, "clubs": {}, "hide": [], "merge_clubs": []}' > "$tmp/cities/test/overrides.json"
(cd "$here" && uv run padelpack build test --root "$tmp" --osm tests/fixtures/mini.osm --no-tiles >/dev/null)
dest="$here/../app/PistaSolKit/Tests/PistaSolKitTests/Fixtures/test-pack"
mkdir -p "$dest"
cp "$tmp/build/test/pack.sqlite" "$tmp/build/test/manifest.json" "$dest/"
rm -rf "$tmp"
echo "fixture pack written to $dest"
