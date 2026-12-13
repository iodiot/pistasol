# Pista Sol: city data

The courts and maps that [Pista Sol](https://iodiot.github.io/pistasol/) downloads for each city. Pista Sol is a free
iPhone app that shows which padel courts are in the sun or in the shade.

The files are in the release [city-packs](https://github.com/iodiot/pistasol/releases/tag/city-packs) and are updated in
place. `cities.json` lists every city with the size and SHA-256 of each of its files:

- `*-pack-*.sqlite`: courts, clubs, buildings, trees and public transport stops
- `*-basemap-*.pmtiles`: the map
- `*-manifest-*.json`: the version, the area, and all sources with their licences

## Sources

The data is derived from [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, and is
available under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/). It also holds open data of
the Dirección General del Catastro, the Instituto Geográfico Nacional (PNOA), the Institut Cartogràfic i Geològic de
Catalunya, the Institut Cartogràfic Valencià, the Direção-Geral do Território, the Generalitat de Catalunya and the
cities of Barcelona, Madrid, València and Porto. Each city's manifest names its sources and their licences.

A mistake on the map? Tap the wrench on the court's card in the app.
