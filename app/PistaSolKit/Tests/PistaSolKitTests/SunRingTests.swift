import Foundation
import Testing
@testable import PistaSolKit

private let spain = TimeZone(identifier: "Europe/Madrid")!
private let place = GeoPoint(lon: 2.1266, lat: 41.3962)
private func at(_ hour: Double, month: Int = 12, day: Int = 12) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = spain
    return c.date(from: DateComponents(year: 2026, month: month, day: day))!.addingTimeInterval(hour * 3600)
}
/// A day in steps of a quarter of an hour, in shade before ten.
private func profile() -> [(Date, Exposure)] {
    stride(from: 0.0, to: 24, by: 0.25).map { h in
        let up = sunPosition(at: at(h), lat: place.lat, lon: place.lon).isUp
        return (at(h), !up ? .noSun : h < 10 ? .shade : h < 14 ? .sun : .partly)
    }
}

struct SunRingTests {
    @Test func theDayIsBandsOneAfterAnotherFromSunriseToSunset() throws {
        let bands = sunRingBands(profile: profile(), at: place)
        #expect(bands.map(\.light) == [.shade, .sun])          // a court partly in the shade counts as in the sun
        let first = try #require(bands.first), last = try #require(bands.last)
        #expect(first.to == last.from)                         // no gap between them
        #expect(abs(first.from - 120) < 4 && abs(last.to - 240) < 4)   // December: up in the southeast, down in the southwest
        let ten = sunPosition(at: at(10), lat: place.lat, lon: place.lon).azimuthDeg
        #expect(abs(first.to - ten) < 0.01)
    }

    @Test func underARoofTheWholeDayIsOneBand() {
        let bands = sunRingBands(profile: profile().map { ($0.0, $0.1 == .noSun ? .noSun : .underRoof) }, at: place)
        #expect(bands.map(\.light) == [.roof])
    }

    @Test func withNoSunUpThereIsNothing() {
        #expect(sunRingBands(profile: profile().filter { $0.1 == .noSun }, at: place).isEmpty)
        #expect(sunRingBands(profile: [], at: place).isEmpty)
    }
}
