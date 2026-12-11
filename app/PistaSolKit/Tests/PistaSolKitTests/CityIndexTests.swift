import Foundation
import Testing
@testable import PistaSolKit

let indexJSON = """
{
  "format": 1,
  "cities": [
    {"id": "barcelona", "name": "Barcelona", "version": "20261210.16", "pack_format": 2,
     "center": [2.1405, 41.3925], "bbox": [1.989, 41.269, 2.292, 41.516],
     "files": [{"name": "pack.sqlite", "url": "https://example.test/barcelona-pack.sqlite", "bytes": 11063296, "sha256": "aa"},
               {"name": "manifest.json", "url": "https://example.test/barcelona-manifest.json", "bytes": 746, "sha256": "bb"},
               {"name": "basemap.pmtiles", "url": "https://example.test/barcelona-basemap.pmtiles", "bytes": 42276833, "sha256": "cc"}]},
    {"id": "valencia", "name": "València", "version": "20261210.18", "pack_format": 2,
     "center": [-0.376, 39.47], "bbox": [-0.49, 39.23, -0.21, 39.61],
     "files": [{"name": "pack.sqlite", "url": "https://example.test/valencia-pack.sqlite", "bytes": 9000000, "sha256": "dd"}]}
  ]
}
"""

@Test func theIndexReadsItsCitiesAndTheirFiles() throws {
    let index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    #expect(index.cities.map(\.id) == ["barcelona", "valencia"])
    let bcn = index.cities[0]
    #expect(bcn.totalBytes == 11063296 + 746 + 42276833)
    #expect(bcn.files.first?.url.absoluteString == "https://example.test/barcelona-pack.sqlite")
}

@Test func aPlaceIsInTheCityWhoseAreaHoldsIt() throws {
    let index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    #expect(index.city(at: GeoPoint(lon: -0.376, lat: 39.47))?.id == "valencia")
    #expect(index.city(at: GeoPoint(lon: 2.17, lat: 41.39))?.id == "barcelona")
    #expect(index.city(at: GeoPoint(lon: -3.70, lat: 40.42)) == nil)           // Madrid: no pack yet
}

@Test func anIndexForANewerPackFormatIsLeftOut() throws {
    var index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    index.cities[1].packFormat = CityIndex.supportedPackFormat + 1
    #expect(index.usable.map(\.id) == ["barcelona"])
}

@Test func packVersionsCompareAsNumbers() {
    #expect(packVersion("20261210.2", isOlderThan: "20261210.19"))
    #expect(!packVersion("20261210.19", isOlderThan: "20261210.2"))
    #expect(packVersion("20261209.23", isOlderThan: "20261210.1"))
    #expect(!packVersion("20261210.19", isOlderThan: "20261210.19"))
}

@Test func installedCitiesWithANewerPackAreTheUpdates() throws {
    let index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    // barcelona's download is older than the list's, valencia's is current, madrid is not on the list
    let updates = index.updates(installed: ["barcelona": "20261210.9", "valencia": "20261210.18", "madrid": "1"])
    #expect(updates.map(\.id) == ["barcelona"])
    #expect(index.updates(installed: [:]).isEmpty)
}

@Test func theFirstCityIsTheOneThePersonIsIn() throws {
    let index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    #expect(index.firstCity(near: GeoPoint(lon: -0.37, lat: 39.47))?.id == "valencia")
    #expect(index.firstCity(near: GeoPoint(lon: -3.70, lat: 40.42))?.id == "barcelona")   // elsewhere: the list's first
    #expect(index.firstCity(near: nil)?.id == "barcelona")
}

@Test func anUpdateFetchesOnlyTheFilesThatChanged() throws {
    let index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    // the map on the phone is the list's (same hash): only the pack and the manifest come again
    let fetch = index.cities[0].filesToFetch(have: ["basemap.pmtiles": "CC", "pack.sqlite": "old"])
    #expect(fetch.map(\.name) == ["pack.sqlite", "manifest.json"])
}

@Test func aPacksVersionTellsTheDayItWasMade() {
    let day = packDay("20261211.5")
    #expect(day.map { [$0.year, $0.month, $0.day] } == [2026, 12, 11])
    #expect(packDay("1.0") == nil && packDay("20261341.1") == nil && packDay("") == nil)
}

@Test func theCitiesComeByCountry() throws {
    var index = try JSONDecoder().decode(CityIndex.self, from: Data(indexJSON.utf8))
    #expect(index.cities.allSatisfy { $0.country == nil })             // a list from before there were countries
    #expect(byCountry(index.cities).map(\.code) == [nil])
    let porto = try JSONDecoder().decode(CityEntry.self, from: Data("""
        {"id": "porto", "name": "Porto", "country": "PT", "version": "1", "pack_format": 2, "center": [-8.6, 41.2], "bbox": [], "files": []}
        """.utf8))
    index.cities[0].country = "ES"; index.cities[1].country = "ES"
    let groups = byCountry([index.cities[0], porto, index.cities[1]])
    #expect(groups.map(\.code) == ["ES", "PT"])                       // in the order they first come
    #expect(groups.map { $0.cities.map(\.id) } == [["barcelona", "valencia"], ["porto"]])
}

@Test func aCountryHasItsFlagAndName() {
    #expect(countryFlag("ES") == "🇪🇸" && countryFlag("pt") == "🇵🇹")
    #expect(countryFlag("Spain") == nil && countryFlag("1A") == nil)
    #expect(countryName("PT", locale: Locale(identifier: "ca")) == "Portugal")
    #expect(countryName("ES", locale: Locale(identifier: "uk")) == "Іспанія")
}
