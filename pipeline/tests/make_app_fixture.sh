#!/bin/sh
# Rebuilds the small city pack used by the app's PistaSolKit tests from tests/fixtures/mini.osm.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
mkdir -p "$tmp/cities/test"
sed 's/"barcelona"/"test"/' "$here/../cities/barcelona/city.json" | sed 's/"name": "Barcelona"/"name": "Test"/' > "$tmp/cities/test/city.json"
echo '{"courts": {}, "clubs": {}, "hide": [], "merge_clubs": []}' > "$tmp/cities/test/overrides.json"
(cd "$here" && uv run padelpack build test --root "$tmp" --osm tests/fixtures/mini.osm --no-tiles >/dev/null)
dest="$here/../app/PistaSolKit/Tests/PistaSolKitTests/Fixtures/test-pack"
mkdir -p "$dest"
cp "$tmp/build/test/pack.sqlite" "$tmp/build/test/manifest.json" "$dest/"
rm -rf "$tmp"
echo "fixture pack written to $dest"
