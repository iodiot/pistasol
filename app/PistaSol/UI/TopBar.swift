import PistaSolKit
import SwiftUI

struct TopBar: View {
    @Bindable var model: AppModel
    @Binding var language: AppLanguage
    @State private var showCities = false
    @State private var showDate = false
    @State private var showSearch = false

    var body: some View {
        // one row where it fits; on narrow screens the map buttons sit in a row under the date
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                leading
                mapButtons
                Spacer(minLength: 10)
                dateButton
            }
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    leading
                    Spacer(minLength: 8)
                    dateButton
                }
                mapButtons
            }
        }
        .padding(.horizontal, 14)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.topBarBottom = $0 }
        .sheet(isPresented: $showCities) { CityPicker(model: model).presentationDetents([.height(260), .large]) }
        .sheet(isPresented: $showSearch) { SearchSheet(model: model).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showDate) { DateSheet(model: model).presentationDetents([.medium, .large]) }
    }

    private var mapButtons: some View {
        HStack(spacing: 8) {
            LocateButton(model: model)
            FiltersButton(model: model)
            SettingsButton(language: $language)
        }
    }

    private var leading: some View {
        HStack(spacing: 10) {
            Button { showCities = true } label: {
                ViewThatFits(in: .horizontal) {
                    cityLabel(withCount: true)
                    cityLabel(withCount: false)
                }
            }
            Button { showSearch = true } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(StyleE.sheetText))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color(StyleE.sheet).opacity(0.96)))
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
            }
            .accessibilityLabel("Find a court")
        }
    }

    private var dateButton: some View {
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

    private func cityLabel(withCount: Bool) -> some View {
        HStack(spacing: 6) {
            Text(model.pack.manifest.name).font(StyleE.serif(15, bold: true)).lineLimit(1).fixedSize()
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            if withCount {
                Text("\(model.visibleCourts.count) courts").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    .lineLimit(1).fixedSize()
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Capsule().fill(Color(StyleE.sheet).opacity(0.96)))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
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
        f.locale = AppLanguage.current.locale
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
        .preferredColorScheme(.light)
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
        .preferredColorScheme(.light)
    }

    /// Changing the day keeps the time of day.
    private var dayBinding: Binding<Date> {
        Binding(get: { model.date }, set: { newDay in
            model.date = sameWallTime(as: model.date, onDayOf: newDay, timeZone: model.timeZone)
        })
    }
}
