import PistaSolKit
import SwiftUI

/// Time-of-day slider whose track shows sun and shade over the day.
struct TimeControls: View {
    @Bindable var model: AppModel
    /// Where on the handle it was taken hold of, from its middle: the handle does not jump under the finger.
    @State private var grip: CGFloat?
    /// A finger is on the slider. The system clears it even when it takes the touch away (an alert, a call), where a
    /// gesture's end never comes.
    @GestureState private var held = false

    var body: some View {
        let range = sliderRange(day: model.date, lat: model.center.lat, lon: model.center.lon, timeZone: model.timeZone)
        let value = min(max(sliderMinutes(for: model.date, timeZone: model.timeZone), range.lowerBound), range.upperBound)
        VStack(spacing: 6) {
            if model.selectedCourt == nil { CityWeather(model: model) }
            GeometryReader { geo in
                let width = geo.size.width
                let x = (value - range.lowerBound) / (range.upperBound - range.lowerBound) * width
                ZStack(alignment: .leading) {
                    Track(day: localDayRange(containing: model.date, timeZone: model.timeZone).start, range: range,
                          profile: model.selectedCourt == nil ? nil : model.selectedProfile, forecast: model.forecast, centre: model.center)
                        .equatable()
                        .frame(height: 9)
                    Circle().fill(Color(StyleE.sheet))
                        .overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 2.5))
                        .frame(width: 24, height: 24)
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                        .offset(x: x - 12)
                }
                .frame(height: 28)
                .accessibilityElement()
                .accessibilityLabel(Text("Time of day"))
                .accessibilityValue(Text(label(value)))
                .accessibilityAdjustableAction { way in
                    let minutes = min(max(value + (way == .increment ? 30 : -30), range.lowerBound), range.upperBound)
                    model.date = dateForSlider(minutes: minutes, day: model.date, timeZone: model.timeZone)
                }
                // a finger's width above and below takes hold too, before the card does
                .contentShape(Rectangle().inset(by: -14))
                .highPriorityGesture(DragGesture(minimumDistance: 0)
                    .updating($held) { _, held, _ in held = true }
                    .onChanged { g in
                        if !model.isScrubbing { model.isScrubbing = true }
                        let offset = grip ?? (abs(g.startLocation.x - x) <= 24 ? g.startLocation.x - x : 0)
                        if grip == nil { grip = offset }
                        let minutes = range.lowerBound + min(max((g.location.x - offset) / width, 0), 1) * (range.upperBound - range.lowerBound)
                        // whole minutes: fine enough for shadows to glide, coarse enough to skip no-op updates
                        let snapped = minutes.rounded()
                        let date = dateForSlider(minutes: snapped, day: model.date, timeZone: model.timeZone)
                        if date != model.date { model.date = date }
                    }
                )
            }
            .frame(height: 28)
            HStack {
                Text(label(range.lowerBound))
                Spacer()
                Text(label(((range.lowerBound + range.upperBound) / 2 / 60).rounded() * 60))
                Spacer()
                Text(label(range.upperBound))
            }
            .font(StyleE.serif(10))
            .foregroundStyle(Color(StyleE.secondaryText))
        }
        // the iPhone Duo folded under the finger: this slider goes, and another comes
        .onDisappear { if model.isScrubbing { letGo() } }
        .onChange(of: held) { _, held in if held { Haptics.prepare() } else { letGo() } }
        // under the finger: a tick every half hour, a firmer one where the sun comes or goes
        .onChange(of: notch) { before, now in
            guard model.isScrubbing else { return }
            Haptics.tick(firm: before.light != now.light)
        }
    }

    /// What the slider's handle stands on.
    private struct Notch: Equatable {
        var halfHour: Int
        var light: TrackLight
    }

    private var notch: Notch {
        let minutes = sliderMinutes(for: model.date, timeZone: model.timeZone)
        return Notch(halfHour: Int((minutes / 30).rounded(.down)),
                     light: TrackLight(at: model.date, profile: model.selectedCourt == nil ? nil : model.selectedProfile,
                                       forecast: model.forecast, centre: model.center))
    }

    /// Snaps to five minutes, so the label reads cleanly.
    private func letGo() {
        let m = sliderMinutes(for: model.date, timeZone: model.timeZone)
        model.date = dateForSlider(minutes: (m / 5).rounded() * 5, day: model.date, timeZone: model.timeZone)
        model.isScrubbing = false
        grip = nil
    }

    private func label(_ minutes: Double) -> String {
        clockLabel(dateForSlider(minutes: minutes, day: model.date, timeZone: model.timeZone), timeZone: model.timeZone)
    }
}

/// The slider's track: gold where the selected court (or the city) is in sun, blue in shade, grey at night. Equatable,
/// so it is drawn again for another day or court, not for every minute the slider passes.
private struct Track: View, Equatable {
    /// The shown day's first moment.
    let day: Date
    let range: ClosedRange<Double>
    /// The selected court's day, nil with none selected (or its day still being worked out).
    let profile: [(Date, Exposure)]?
    let forecast: ForecastDay?
    let centre: GeoPoint

    nonisolated static func == (a: Track, b: Track) -> Bool {
        a.day == b.day && a.range == b.range && a.centre.lon == b.centre.lon && a.centre.lat == b.centre.lat && a.forecast == b.forecast
            && (a.profile == nil) == (b.profile == nil)
            && (a.profile ?? []).elementsEqual(b.profile ?? []) { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    var body: some View {
        Capsule().fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
    }

    private var stops: [Gradient.Stop] {
        let steps = 48
        return (0...steps).map { i in
            let share = Double(i) / Double(steps)
            let t = day.addingTimeInterval((range.lowerBound + (range.upperBound - range.lowerBound) * share) * 60)
            return .init(color: color(at: t), location: share)
        }
    }

    private func color(at t: Date) -> Color {
        switch TrackLight(at: t, profile: profile, forecast: forecast, centre: centre) {
        case .sun: Color(StyleE.courtSun)
        case .shade: Color(StyleE.courtShade).opacity(0.75)
        case .roof: Color(StyleE.courtRoof)
        case .dark: Color(StyleE.courtNoSun).opacity(0.7)
        case .cityNight: Color(StyleE.courtShade).opacity(0.55)
        }
    }
}

/// The stretches of the day the slider's track shows: of the selected court, or of the city with none selected.
private enum TrackLight: Equatable {
    case sun, shade, roof, dark, cityNight

    init(at t: Date, profile: [(Date, Exposure)]?, forecast: ForecastDay?, centre: GeoPoint) {
        guard let profile else {
            let isUp = sunPosition(at: t, lat: centre.lat, lon: centre.lon).isUp
            self = !isUp ? .cityNight : forecast?.hour(at: t)?.sky.hidesSun == true ? .shade : .sun
            return
        }
        switch profile.last(where: { $0.0 <= t })?.1 ?? .noSun {
        case .sun, .partly: self = .sun
        case .shade: self = .shade
        case .underRoof: self = .roof
        default: self = .dark
        }
    }
}
