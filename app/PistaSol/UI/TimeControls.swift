import PistaSolKit
import SwiftUI

/// Time-of-day slider whose track shows sun and shade over the day.
struct TimeControls: View {
    @Bindable var model: AppModel

    var body: some View {
        let range = sliderRange(day: model.date, lat: model.center.lat, lon: model.center.lon, timeZone: model.timeZone)
        let value = min(max(sliderMinutes(for: model.date, timeZone: model.timeZone), range.lowerBound), range.upperBound)
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                let x = (value - range.lowerBound) / (range.upperBound - range.lowerBound) * width
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(stops: trackStops(range: range), startPoint: .leading, endPoint: .trailing))
                        .frame(height: 9)
                    Circle().fill(Color(StyleE.sheet))
                        .overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 2.5))
                        .frame(width: 24, height: 24)
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                        .offset(x: x - 12)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if !model.isScrubbing { model.isScrubbing = true }
                        let minutes = range.lowerBound + min(max(g.location.x / width, 0), 1) * (range.upperBound - range.lowerBound)
                        // whole minutes: fine enough for shadows to glide, coarse enough to skip no-op updates
                        let snapped = minutes.rounded()
                        let date = dateForSlider(minutes: snapped, day: model.date, timeZone: model.timeZone)
                        if date != model.date { model.date = date }
                    }
                    .onEnded { _ in
                        // snap to five minutes when let go, so the label reads cleanly
                        let m = sliderMinutes(for: model.date, timeZone: model.timeZone)
                        model.date = dateForSlider(minutes: (m / 5).rounded() * 5, day: model.date, timeZone: model.timeZone)
                        model.isScrubbing = false
                    })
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
    }

    private func label(_ minutes: Double) -> String {
        clockLabel(dateForSlider(minutes: minutes, day: model.date, timeZone: model.timeZone), timeZone: model.timeZone)
    }

    /// Gold where the selected court (or the city) is in sun, blue in shade, grey at night.
    private func trackStops(range: ClosedRange<Double>) -> [Gradient.Stop] {
        let span = range.upperBound - range.lowerBound
        var stops: [Gradient.Stop] = []
        let steps = 48
        for i in 0...steps {
            let minutes = range.lowerBound + span * Double(i) / Double(steps)
            let t = dateForSlider(minutes: minutes, day: model.date, timeZone: model.timeZone)
            stops.append(.init(color: color(at: t), location: Double(i) / Double(steps)))
        }
        return stops
    }

    private func color(at t: Date) -> Color {
        if model.selectedCourt != nil, let profile = model.selectedProfile {
            let exposure = profile.last { $0.0 <= t }?.1 ?? .noSun
            switch exposure {
            case .sun, .partly: return Color(StyleE.courtSun)
            case .shade: return Color(StyleE.courtShade).opacity(0.75)
            case .underRoof: return Color(StyleE.courtRoof)
            default: return Color(StyleE.courtNoSun).opacity(0.7)
            }
        }
        let sun = sunPosition(at: t, lat: model.center.lat, lon: model.center.lon)
        return sun.isUp ? Color(StyleE.courtSun) : Color(StyleE.courtShade).opacity(0.55)
    }
}
