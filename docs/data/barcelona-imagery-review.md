# Barcelona: imagery review of OSM padel data

All 37 clubs from the first pack build were overlaid on the ICGC orthophoto (`ortofoto_color_vigent`).
Numbers refer to the club order in `barcelona-report.md`.

## Confirmed good
- Court outlines match the imagery wherever a court polygon exists (3 random courts checked closely, all within a few degrees).
- Clear outdoor clubs: #4, #8, #10–#16, #19, #22, #24–#27, #29, #31, #32, #34, #35.

## Problems to fix in `cities/barcelona/overrides.json`
- **Indoor without polygon:** #0 (4 node courts inside a hall), #1 The Padel Box and #2 Padel's Barcelona (node courts inside buildings) — set `indoor: true` after checking the club sites.
- **Rooftop courts:** #3, #7 — outdoor on top of a building; set `indoor: false, covered: false`.
- **Several courts drawn as one polygon** (bearing unreliable, `plausible = 0`): #5 Fairplay (looks covered by a canopy, check), #30 Pàdel Nova Icària (6 courts side by side), #36 Valldaura (4 courts). Need per-court `bearing_deg` overrides or new polygons in OSM.
- **Not padel courts:** #18 Olimpia — the 8 tagged courts are clay tennis courts; #9 — 4 white rectangles are structures, not courts. Hide them.
- **Courts far from the club centroid:** #17 Can Caralleu, #23 CN Barcelona, #28 Fundació Marcet, #33 Real Club de Polo (20 courts), #20 Picornell — check that the grouped courts really belong to the club.
- **Unnamed clusters:** 15 clubs have no name in OSM; names, sites and hours need checking against the clubs' own websites.
