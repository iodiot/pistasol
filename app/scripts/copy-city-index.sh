#!/bin/sh
# Copies the list of cities (build/cities.json, written by `padelpack index`) into the app bundle, so the first
# launch can list the cities while the newest list is fetched from the release. No city pack ships in the app: every
# city is downloaded. Run by Xcode before compiling.
set -eu
res="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
rm -rf "$res/Pack"   # a city pack an earlier build put in the app
index="${SRCROOT}/../build/cities.json"
if [ -f "$index" ]; then cp "$index" "$res/cities.json"; fi
