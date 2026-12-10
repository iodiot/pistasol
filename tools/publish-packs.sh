#!/bin/sh
# Publishes the city packs the app downloads: every city built under build/ (but those named in SKIP) and the list
# cities.json, as assets of the GitHub release "city-packs". Assets are replaced in place, so the app's download links
# never change. Barcelona ships inside the app too; its pack here lets the app take a newer one without an update.
#
#   tools/publish-packs.sh                  # every built city
#   SKIP="valencia" tools/publish-packs.sh  # all but these
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tag=city-packs
skip=${SKIP-}

(cd "$root/pipeline" && uv run padelpack index)

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for dir in "$root"/build/*/; do
  city=$(basename "$dir")
  [ -f "$dir/manifest.json" ] || continue
  case " $skip " in *" $city "*) continue ;; esac
  for f in pack.sqlite manifest.json basemap.pmtiles; do ln -s "$dir/$f" "$stage/$city-$f"; done
done
cp "$root/build/cities.json" "$stage/cities.json"

if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --title "City packs" --notes "Map and court data the app downloads for each city. Updated in place."
fi
gh release upload "$tag" "$stage"/* --clobber
echo "published: $(ls "$stage" | tr '\n' ' ')"
