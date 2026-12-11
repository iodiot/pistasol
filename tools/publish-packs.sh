#!/bin/sh
# Publishes the city packs the app downloads: every city built under build/ (but those named in SKIP) and the list
# cities.json, as assets of the GitHub release "city-packs". Assets are replaced in place, so the app's download links
# never change. A city named in SKIP stays on the list as it is published now; the list goes up last, so that it never
# names files that are not there yet. If this stops half way, run it again.
#
#   tools/publish-packs.sh                  # every built city
#   SKIP="valencia" tools/publish-packs.sh  # all but these
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tag=city-packs
skip=${SKIP-}

(cd "$root/pipeline" && uv run padelpack index ${skip:+--skip "$skip"})

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for dir in "$root"/build/*/; do
  city=$(basename "$dir")
  [ -f "$dir/manifest.json" ] || continue
  case " $skip " in *" $city "*) continue ;; esac
  for f in pack.sqlite manifest.json basemap.pmtiles; do ln -s "$dir/$f" "$stage/$city-$f"; done
done

if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --title "City packs" --notes "Map and court data the app downloads for each city. Updated in place."
fi
gh release upload "$tag" "$stage"/* --clobber
gh release upload "$tag" "$root/build/cities.json" --clobber
echo "published: $(ls "$stage" | tr '\n' ' ')cities.json"
