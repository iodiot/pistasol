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
        let map = MLNMapView(frame: .zero, styleURL: StyleLoader.styleURL(packDirectory: model.packDirectory, version: model.pack.manifest.version))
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
        // the compass (shown while the map is turned) sits under the top bar, at its trailing edge, not behind it;
        // its margins count from the safe area, the bar's bottom from the screen's top
        // centred on the column of the map tools (44 pt wide, the compass less), as far under the bar as they keep
        // from the card
        let inset = max(0, (mapControlSize - map.compassView.bounds.width) / 2)
        let compass = CGPoint(x: mapControlMargin + inset,
                              y: max(0, model.topBarBottom - map.safeAreaInsets.top) + mapControlMargin + inset)
        if map.compassViewMargins != compass { map.compassViewMargins = compass }
        context.coordinator.modelDidChange()
    }
}

enum StyleLoader {
    /// Writes the style with the pack path filled in to a temporary file and returns its URL.
    ///
    /// The map keeps what it read of a style and of a tile file for as long as the app runs, by their paths: a newer
    /// pack under the same path came up blank, read with the old file's index. So each version has paths of its own,
    /// the pack's being a link to its folder.
    static func styleURL(packDirectory: URL, version: String) -> URL {
        let template = Bundle.main.url(forResource: "style-e", withExtension: "json")!
        let text = (try? String(contentsOf: template, encoding: .utf8)) ?? "{}"
        let name = "\(packDirectory.lastPathComponent)-\(version)"
        let fm = FileManager.default
        let link = fm.temporaryDirectory.appending(path: "pack-\(name)", directoryHint: .notDirectory)
        try? fm.removeItem(at: link)
        try? fm.createSymbolicLink(at: link, withDestinationURL: packDirectory.standardizedFileURL)
        let filled = text.replacingOccurrences(of: "{PACK}", with: link.path(percentEncoded: false))
        let out = fm.temporaryDirectory.appending(path: "style-e-\(name).json")
        try? filled.write(to: out, atomically: true, encoding: .utf8)
        return out
    }
}
