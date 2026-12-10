import MapLibre
import PistaSolKit
import SwiftUI

struct MapView: UIViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> MapCoordinator { MapCoordinator(model: model) }

    func makeUIView(context: Context) -> MLNMapView {
        MLNLoggingConfiguration.shared.loggingLevel = .error
        MLNLoggingConfiguration.shared.handler = { level, path, line, message in
            NSLog("MLN[%ld] %@", level.rawValue, message)
        }
        let map = MLNMapView(frame: .zero, styleURL: StyleLoader.styleURL(packDirectory: model.packDirectory))
        map.delegate = context.coordinator
        if let cam = model.initialCamera {
            map.setCenter(CLLocationCoordinate2D(latitude: cam.lat, longitude: cam.lon), zoomLevel: cam.zoom, animated: false)
        } else {
            map.setCenter(CLLocationCoordinate2D(latitude: model.center.lat, longitude: model.center.lon), zoomLevel: 13, animated: false)
        }
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(MapCoordinator.handleTap(_:)))
        map.gestureRecognizers?.filter { $0 is UITapGestureRecognizer }.forEach { tap.require(toFail: $0) }
        map.addGestureRecognizer(tap)
        map.isPitchEnabled = false
        map.attributionButton.isHidden = true
        map.logoView.isHidden = true
        map.compassViewPosition = .topRight
        map.maximumZoomLevel = 19
        map.minimumZoomLevel = 12
        context.coordinator.mapView = map
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        _ = model.date
        _ = model.selectedCourtID
        _ = model.flyTo
        _ = model.isScrubbing
        _ = model.panelFrame
        _ = model.topBarBottom
        if let c = model.selectedCourt { _ = model.weatherStore.state(place: model.weatherPlace(for: c), day: model.date, timeZone: model.timeZone) }
        _ = model.outdoorOnly; _ = model.litOnly; _ = model.publicOnly
        map.showsUserLocation = model.location.location != nil
        context.coordinator.modelDidChange()
    }
}

enum StyleLoader {
    /// Writes the style with the pack path filled in to a temporary file and returns its URL.
    static func styleURL(packDirectory: URL) -> URL {
        let template = Bundle.main.url(forResource: "style-e", withExtension: "json")!
        let text = (try? String(contentsOf: template, encoding: .utf8)) ?? "{}"
        var packPath = packDirectory.standardizedFileURL.path(percentEncoded: false)
        while packPath.hasSuffix("/") { packPath.removeLast() }
        let filled = text.replacingOccurrences(of: "{PACK}", with: packPath)
        // one file per city: the map would otherwise keep the first city's style
        let out = FileManager.default.temporaryDirectory.appending(path: "style-e-\(packDirectory.lastPathComponent).json")
        try? filled.write(to: out, atomically: true, encoding: .utf8)
        return out
    }
}
