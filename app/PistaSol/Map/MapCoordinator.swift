import MapLibre
import PistaSolKit
import SwiftUI

@MainActor
final class MapCoordinator: NSObject, MLNMapViewDelegate {
    let model: AppModel
    weak var mapView: MLNMapView?
    private var styleLoaded = false

    init(model: AppModel) {
        self.model = model
    }

    func modelDidChange() {}

    nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        MainActor.assumeIsolated {
            styleLoaded = true
            updatePlaceLabels()
        }
    }

    nonisolated func mapViewDidFinishRenderingMap(_ mapView: MLNMapView, fullyRendered: Bool) {
        MainActor.assumeIsolated { if fullyRendered { updatePlaceLabels() } }
    }

    nonisolated func mapViewDidBecomeIdle(_ mapView: MLNMapView) {
        MainActor.assumeIsolated { updatePlaceLabels() }
    }

    nonisolated func mapView(_ mapView: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
        MainActor.assumeIsolated { updatePlaceLabels() }
    }

    nonisolated func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
        MainActor.assumeIsolated { updatePlaceLabels() }
    }

    /// Area names drawn by SwiftUI in Georgia italic, positioned from the basemap's place points.
    func updatePlaceLabels() {
        guard styleLoaded, let map = mapView else { return }
        let features = map.visibleFeatures(in: map.bounds, styleLayerIdentifiers: ["place-points"])
        var seen = Set<String>()
        var labels: [PlaceLabel] = []
        for f in features {
            guard let name = f.attribute(forKey: "name") as? String, !name.isEmpty, seen.insert(name).inserted else { continue }
            let point = map.convert(f.coordinate, toPointTo: map)
            if labels.contains(where: { hypot($0.point.x - point.x, $0.point.y - point.y) < 70 }) { continue }
            labels.append(PlaceLabel(name: name, point: point))
        }
        if labels != model.placeLabels { model.placeLabels = labels }
    }
}

struct PlaceLabelsOverlay: View {
    let labels: [PlaceLabel]

    var body: some View {
        GeometryReader { _ in
            ForEach(labels) { label in
                Text(label.name.uppercased())
                    .font(StyleE.serif(10, italic: true))
                    .tracking(2)
                    .foregroundStyle(Color(red: 0.48, green: 0.29, blue: 0.2))
                    .shadow(color: Color(StyleE.land), radius: 2)
                    .position(label.point)
            }
        }
    }
}
