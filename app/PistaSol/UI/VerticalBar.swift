import SwiftUI
import UIKit

/// Reports whether the system places a vertical bar on this scene (the iPhone Duo's column on the trailing
/// edge). Where it does, the map tools go into that bar as toolbar items instead of floating over the map.
struct VerticalBarReader: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }

    final class ReaderView: UIView {
        var onChange: ((Bool) -> Void)?
        private var last: Bool?

        override init(frame: CGRect) {
            super.init(frame: frame)
            if #available(iOS 27.1, *) {
                registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (view: ReaderView, _) in
                    view.report()
                }
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        private func report() {
            guard window != nil else { return }
            var present = false
            if #available(iOS 27.1, *) { present = traitCollection.verticalBarEdge != .unspecified }
            guard present != last else { return }
            last = present
            let onChange = onChange
            DispatchQueue.main.async { onChange?(present) }
        }
    }
}

/// Search, locate, filters and settings as toolbar items, which the system puts into the vertical bar.
struct VerticalBarTools: ToolbarContent {
    @Bindable var model: AppModel
    @Binding var showSearch: Bool
    @Binding var showSettings: Bool

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Find a court", systemImage: "magnifyingglass") { showSearch = true }
            Button("Show my location", systemImage: model.location.location == nil ? "location" : "location.fill") {
                if model.location.denied {
                    model.toast = "Location is off for Pista Sol in Settings"
                } else {
                    model.location.locate()
                }
            }
            Menu {
                Toggle("Outdoor only", isOn: $model.outdoorOnly)
                Toggle("Lit only", isOn: $model.litOnly)
                Toggle("Public only", isOn: $model.publicOnly)
            } label: {
                Label("Filters", systemImage: model.filtersActive
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
            }
            Button("Settings", systemImage: "gearshape") { showSettings = true }
        }
    }
}
