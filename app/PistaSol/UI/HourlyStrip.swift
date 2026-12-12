import PistaSolKit
import SwiftUI

/// One column per hour: court sun/shade, weather, wind and rain. Tapping a column moves the time there.
struct HourlyStrip: View {
    @Bindable var model: AppModel
    let court: Court
    let weather: ForecastDay?

    var body: some View {
        let range = sliderRange(day: model.date, lat: court.center.lat, lon: court.center.lon, timeZone: model.timeZone)
        let firstHour = Int((range.lowerBound / 60).rounded(.up)), lastHour = Int(range.upperBound / 60)
        // the hour on the slider stays in sight, and the hours run on to the card's edges rather than stop short of them
        ScrollViewReader { strip in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(firstHour...max(firstHour, lastHour), id: \.self) { h in
                        let t = dateForSlider(minutes: Double(h * 60), day: model.date, timeZone: model.timeZone)
                        column(t, weather?.hour(at: t), selected: abs(t.timeIntervalSince(model.date)) < 1800)
                            .onTapGesture { model.date = t }
                    }
                }
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollFade(.horizontal, length: 52)
            .onChange(of: shownHour, initial: true) { _, hour in strip.scrollTo(hour, anchor: .center) }
        }
        .padding(.horizontal, -20)
    }

    /// The hour nearest the slider's time.
    private var shownHour: Int {
        Int((sliderMinutes(for: model.date, timeZone: model.timeZone) / 60).rounded())
    }

    private func column(_ t: Date, _ w: HourlyWeather?, selected: Bool) -> some View {
        VStack(spacing: 4) {
            Text(clockLabel(t, timeZone: model.timeZone).prefix(2)).font(StyleE.serif(11, bold: selected))
            RoundedRectangle(cornerRadius: 3).fill(color(exposure(at: t))).frame(width: 34, height: 8)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(StyleE.courtShade), lineWidth: exposure(at: t) == .partly ? 2 : 0))
            if let w {
                Image(systemName: w.symbol).font(.system(size: 13)).frame(height: 16)
                Text("\(Int(w.temperatureC.rounded()))°").font(StyleE.serif(12, bold: true))
                HStack(spacing: 1) {
                    Image(systemName: "location.north.fill").font(.system(size: 7)).rotationEffect(.degrees(w.windFromDeg + 180))
                    Text("\(Int(w.windKmh.rounded()))").font(StyleE.serif(10))
                }
                Text("\(Int((w.rainChance * 100).rounded()))%").font(StyleE.serif(10)).foregroundStyle(Color(StyleE.secondaryText))
            }
        }
        .padding(.vertical, 6).frame(width: 42)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color(StyleE.land) : .clear))
    }

    private func exposure(at t: Date) -> Exposure {
        model.selectedProfile?.last { $0.0 <= t }?.1 ?? .unknown
    }

    private func color(_ e: Exposure) -> Color {
        switch e {
        case .sun, .partly: Color(StyleE.courtSun)
        case .shade: Color(StyleE.courtShade)
        case .underRoof: Color(StyleE.courtRoof)
        default: Color(StyleE.courtNoSun)
        }
    }
}
