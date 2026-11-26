import PistaSolKit
import SwiftUI

struct TopBar: View {
    @Bindable var model: AppModel
    @State private var showCities = false
    @State private var showDate = false

    var body: some View {
        HStack(spacing: 10) {
            Button { showCities = true } label: {
                HStack(spacing: 6) {
                    Text(model.pack.manifest.name).font(StyleE.serif(15, bold: true)).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    Text("\(model.courts.count) courts").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                        .lineLimit(1).fixedSize()
                }
                .foregroundStyle(Color(StyleE.sheetText))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(Color(StyleE.sheet).opacity(0.96)))
                .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
            }
            Spacer()
            Button { showDate = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: isSunUp ? "sun.max.fill" : "moon.fill")
                    Text(dayLabel + clockLabel(model.date, timeZone: model.timeZone)).lineLimit(1).fixedSize()
                }
                .font(StyleE.serif(14, bold: true))
                .foregroundStyle(Color(StyleE.sheet))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(Color(StyleE.ink)))
            }
        }
        .padding(.horizontal, 14)
        .sheet(isPresented: $showCities) { CityPicker(model: model).presentationDetents([.height(260), .large]) }
        .sheet(isPresented: $showDate) { DateSheet(model: model).presentationDetents([.medium, .large]) }
    }

    private var isSunUp: Bool {
        sunPosition(at: model.date, lat: model.center.lat, lon: model.center.lon).isUp
    }

    private var dayLabel: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = model.timeZone
        if cal.isDate(model.date, inSameDayAs: .now) { return "" }
        let f = DateFormatter()
        f.timeZone = model.timeZone
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: model.date) + " · "
    }
}

struct CityPicker: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
        VStack(alignment: .leading, spacing: 14) {
            Text("City").font(StyleE.serif(20, bold: true))
            Button { dismiss() } label: {
                HStack {
                    Text(model.pack.manifest.name).font(StyleE.serif(17))
                    Spacer()
                    Image(systemName: "checkmark")
                }
            }
            Text("More cities are coming.").font(StyleE.serif(13, italic: true)).foregroundStyle(Color(StyleE.secondaryText))
            NavigationLink("Data sources") { AttributionView(manifest: model.pack.manifest) }
                .font(StyleE.serif(15))
            Spacer()
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .padding(24)
        .background(Color(StyleE.sheet))
        }
        .presentationBackground(Color(StyleE.sheet))
    }
}

struct DateSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Day").font(StyleE.serif(20, bold: true))
                Spacer()
                Button("Now") { model.date = .now; dismiss() }.font(StyleE.serif(16, bold: true))
            }
            DatePicker("Day", selection: dayBinding, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, model.timeZone)
                .tint(Color(StyleE.ink))
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .padding(20)
        .presentationBackground(Color(StyleE.sheet))
    }

    /// Changing the day keeps the time of day.
    private var dayBinding: Binding<Date> {
        Binding(get: { model.date }, set: { newDay in
            let minutes = sliderMinutes(for: model.date, timeZone: model.timeZone)
            model.date = dateForSlider(minutes: minutes, day: newDay, timeZone: model.timeZone)
        })
    }
}
