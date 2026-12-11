# Pista Sol

A free iPhone app that shows padel courts on a warm, hand-styled map and tells you whether a court will be in the sun or in the shade at the hour you want to play. Over 2,500 courts in Barcelona, Madrid, València, Porto and the towns around each: pick a city and it downloads, or let it come up by itself when you are there. More cities will follow. [Get it on the App Store](https://apps.apple.com/app/id6845448587).

![Pista Sol on iPhone and iPhone Duo](release/app-store/creative-assets-1.0/product-page-header-3840x1646.png)

- **Sun and shade by the hour.** Drag the slider through the day or pick another date. Shadows of nearby buildings and trees move with it, worked out from real building heights.
- **Sun in the eyes.** The court card says which end, A or B, faces a low sun and until when.
- **Wind and weather.** Wind along the court, temperature, gusts, rain and air quality, with the best time to play.
- **Clubs.** What the club offers and what is within about 150 metres: parking, transit, shared bikes, cafés.
- **iPhone Duo.** On the open screen the card becomes a side panel clear of the fold.
- English, Spanish, Catalan, Brazilian Portuguese and Ukrainian.

Website: [iodiot.github.io/pistasol](https://iodiot.github.io/pistasol/) · [Privacy](https://iodiot.github.io/pistasol/privacy/) · [Support](https://iodiot.github.io/pistasol/support/)

## How it is built

| Part | What it does |
| --- | --- |
| `pipeline/` | Python (`padelpack`): turns OpenStreetMap, Catastro and the city's open data into an offline city pack — courts with their orientation, clubs, buildings with heights, trees, transit and a vector basemap. |
| `cities/` | Per-city config (area, time zone) and hand-checked overrides: club names, opening hours, indoor courts. |
| `app/PistaSolKit/` | Swift package with the maths: solar position, shadow casting, court exposure, sun in the eyes, weather models. Covered by Swift Testing. |
| `app/PistaSol/` | SwiftUI app on MapLibre Native, WeatherKit with Open-Meteo as a fallback. |
| `docs/` | Design spec, implementation plans and screenshots. |

### Build

```sh
cd pipeline && uv run padelpack fetch barcelona && uv run padelpack build barcelona   # writes build/barcelona/
cd app/PistaSolKit && swift test
cd app && xcodegen && open PistaSol.xcodeproj
```

The app copies the city pack from `build/barcelona/` before each build. How the pack is made, and how to add a city: [docs/adding-a-city.md](docs/adding-a-city.md). WeatherKit needs the capability on your own App ID; without it the app falls back to Open-Meteo.

## Data

Map data © OpenStreetMap contributors, under the Open Database License. Building heights also from the Spanish Cadastre; trees from Barcelona's open data. Weather from Apple Weather or Open-Meteo. Sun positions are calculated on the phone.
