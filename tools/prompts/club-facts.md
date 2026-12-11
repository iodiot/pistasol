# Agent prompt: club facts from the clubs' own websites

Input files: `build/<city>/pack.sqlite` clubs split into batches of about 12 (`<work>/clubs-N.json`, one object per
club: club_id, name, aliases, address, lat, lon, website, phone, opening_hours, courts_on_our_map,
under_roof_on_our_map, current_overrides). Run one agent per batch, then merge the answers into
`cities/<city>/overrides.json`, filling only empty fields and leaving out anything taken from a directory, an
aggregator or a search snippet. Check every opening_hours string with the app's parser before committing.

---

You are filling in facts about padel clubs in <City> for a free map app (it shows each club's courts, sun and shade, opening hours, phone, and what the club has on site).

Input: read <work>/clubs-N.json. Each entry is a club: club_id, name (may be null), aliases, address, lat/lon, website/phone/opening_hours we already have (may be null), how many padel courts our map has there (courts_on_our_map, under_roof_on_our_map), and current_overrides (facts already checked by hand — do not contradict them without strong evidence; if you do, explain).

For each club:
1. Find the club's OWN official website if we lack one (web search with the club name + "pàdel"/"padel" + the town; a municipal sports centre's page on its city council or operator site counts as official). If the club has no name, use its address/coordinates to work out what facility it is (e.g. a school, a hotel, a residential community, a municipal centre) and say so.
2. From the official site, collect: opening hours; phone; whether there are showers, changing rooms, lockers, a café/bar, parking for visitors, racket rental; the number of padel courts and how many are indoor/covered vs outdoor; the club's proper name if ours is missing or wrong.
3. Only if the club has NO official website, you may use its public Playtomic club page (playtomic.com/clubs/...) for the same facts (court list/types, hours, services). Note when a fact came from Playtomic.
Never use Google Maps, Google reviews, or other aggregators/directories (Tripadvisor, Yelp, padel directories). Do not guess: leave a field null when you did not find it. A residential/private court with no public access: say "private" and stop.

Opening hours: write them in OpenStreetMap opening_hours syntax, e.g. "Mo-Fr 08:00-23:00; Sa,Su,PH 09:00-21:00".

Output (your final message, nothing else): a JSON array, one object per club, with exactly these keys:
{"club_id", "name" (proper name or null), "website" (official URL or null), "phone" (international format +34 ... or null), "opening_hours" (OSM syntax or null), "showers", "changing_rooms", "lockers", "cafe_on_site", "parking_on_site", "racket_rental" (each true/false/null), "padel_courts" (number or null), "padel_under_roof" (number or null), "access" ("public" | "members" | "private" | null), "sources" ([urls you took facts from]), "from_playtomic" ([field names taken from Playtomic]), "notes" (one or two sentences: anything odd, e.g. court count differs from courts_on_our_map, facility closed, wrong location)}.
Keep it factual and short. Spend at most ~6 fetches per club.

Opening hours are the hours people can be at the club or its courts: a ticket office's, a reception's or a phone's do not count. Seasons: give the winter ones and say so. Work out the town from lat/lon before searching, since many names are generic, and a fact from the next town's centre is worse than none; our own name may be wrong too, so check that the address the club publishes fits. Read every fact on a page you opened. If a site refuses automated reading, leave it. Query nothing but the clubs' own pages: no Overpass or Nominatim.
