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
        }
    }
}
