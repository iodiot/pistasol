import SwiftUI

@main
struct PistaSolApp: App {
    @State private var model = AppModel.load()

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    ContentView(model: model)
                } else {
                    Text("City data is missing from the app.").font(StyleE.serif(17))
                }
            }
        }
    }
}

struct ContentView: View {
    @Bindable var model: AppModel

    /// Changes only when the selected court or the local day changes, not while scrubbing within a day.
    private var weatherKey: String {
        guard let court = model.selectedCourt else { return "" }
        return WeatherStore.key(model.weatherPlace(for: court), model.date, model.timeZone)
    }

    var body: some View {
        ZStack {
            MapView(model: model).ignoresSafeArea()
            PlaceLabelsOverlay(labels: model.placeLabels).ignoresSafeArea().allowsHitTesting(false)
            VStack {
                TopBar(model: model)
                    // devices whose safe area has no top inset (iPhone Duo) still need air under the rounded corner
                    .padding(.top, 10)
                Spacer()
                BottomPanel(model: model)
            }
        }
        .task(id: weatherKey) {
            guard let court = model.selectedCourt else { return }
            model.weatherStore.load(place: model.weatherPlace(for: court), at: court.center, day: model.date, timeZone: model.timeZone)
        }
    }
}

/// Bottom card: the time slider (the court sheet joins it in the next step).
struct BottomPanel: View {
    @Bindable var model: AppModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let court = model.selectedCourt {
                Capsule().fill(Color(StyleE.secondaryText).opacity(0.4)).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle().inset(by: -12))
                    .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }
                    .gesture(DragGesture(minimumDistance: 8).onEnded { g in
                        withAnimation(.snappy) { expanded = g.translation.height < 0 }
                    })
                    .accessibilityLabel(expanded ? "Collapse" : "Expand")
                if expanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            CourtSheet(model: model, court: court)
                            CourtDetail(model: model, court: court)
                        }
                    }
                    .frame(maxHeight: 560)
                } else {
                    CourtSheet(model: model, court: court)
                        .gesture(DragGesture(minimumDistance: 20).onEnded { g in
                            if g.translation.height < -30 { withAnimation(.snappy) { expanded = true } }
                        })
                }
            }
            TimeControls(model: model)
        }
        .onChange(of: model.selectedCourtID) { _, id in if id == nil { expanded = false } }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(StyleE.sheet)).shadow(color: .black.opacity(0.12), radius: 8, y: -2))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        // The iPhone Duo reserves a trailing inset for its status column, which only sits at the top;
        // the bottom card keeps even side margins instead.
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
    }
}
