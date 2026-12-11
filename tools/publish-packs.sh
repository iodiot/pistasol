#!/bin/sh
# Publishes the city packs the app downloads: every city built under build/ (but those named in SKIP) and the list
# cities.json, as assets of the GitHub release "city-packs". A file that changed goes up under a name of its own, the
# list goes up last, and the files of the list before stay: whichever of the two lists a phone gets, its files are
# there. A city named in SKIP stays on the list as it is published now. If this stops half way, run it again.
#
#   tools/publish-packs.sh                  # every built city
#   SKIP="valencia" tools/publish-packs.sh  # all but these
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tag=city-packs
skip=${SKIP-}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --title "City packs" --notes "Map and court data the app downloads for each city. Updated in place."
fi
gh release view "$tag" --json assets --jq '.assets[].name' > "$stage/have"
# the list that is published now, from GitHub itself: its download link may be minutes behind
gh release download "$tag" -p cities.json -O "$stage/previous.json" 2>/dev/null || echo '{}' > "$stage/previous.json"

(cd "$root/pipeline" && uv run padelpack index --published "$stage/previous.json" ${skip:+--skip "$skip"})

mkdir "$stage/up"
(cd "$root/pipeline" && uv run python - "$root" "$stage") <<'PY'
import json, sys
from pathlib import Path
from padelpack.index import to_drop, to_upload
root, stage = Path(sys.argv[1]), Path(sys.argv[2])
index = json.loads((root / "build" / "cities.json").read_text())
previous = json.loads((stage / "previous.json").read_text())
have = (stage / "have").read_text().split()
for name, path in to_upload(index, root, have).items():
    (stage / "up" / name).symlink_to(path)
(stage / "drop").write_text("".join(n + "\n" for n in to_drop(index, previous, have)))
PY

if [ -n "${DRY-}" ]; then
  echo "would upload:"; ls "$stage/up"; echo "would drop:"; cat "$stage/drop"
  exit 0
fi
for f in "$stage"/up/*; do
  [ -e "$f" ] && gh release upload "$tag" "$f" --clobber
done
gh release upload "$tag" "$root/build/cities.json" --clobber
while read -r name; do gh release delete-asset "$tag" "$name" --yes; done < "$stage/drop"
echo "published: $(ls "$stage/up" | tr '\n' ' ')cities.json"
