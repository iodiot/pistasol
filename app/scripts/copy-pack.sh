#!/bin/sh
# Copies the built Barcelona city pack into the app bundle (Pack/), and the list of downloadable cities
# (cities.json) when it has been built. Run by Xcode before compiling.
set -eu
src="${SRCROOT}/../build/barcelona"
dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/Pack"
for f in pack.sqlite manifest.json basemap.pmtiles; do
  if [ ! -f "$src/$f" ]; then
    echo "error: $src/$f is missing. Build it first: cd pipeline && uv run padelpack build barcelona"
    exit 1
  fi
done
mkdir -p "$dest"
for f in pack.sqlite manifest.json basemap.pmtiles; do
  if [ ! -f "$dest/$f" ] || [ "$src/$f" -nt "$dest/$f" ]; then cp "$src/$f" "$dest/$f"; fi
done
# the cities the app can download (padelpack index); the app also fetches a newer list from the release
index="${SRCROOT}/../build/cities.json"
if [ -f "$index" ]; then cp "$index" "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/cities.json"; fi
