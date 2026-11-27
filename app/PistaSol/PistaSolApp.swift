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
    }
}

/// Bottom card: the time slider (the court sheet joins it in the next step).
struct BottomPanel: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let court = model.selectedCourt {
                CourtSheet(model: model, court: court)
            }
            TimeControls(model: model)
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(StyleE.sheet)).shadow(color: .black.opacity(0.12), radius: 8, y: -2))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        // The iPhone Duo reserves a trailing inset for its status column, which only sits at the top;
        // the bottom card keeps even side margins instead.
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
    }
}
