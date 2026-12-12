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
        // left alone the map moves at 60 frames a second, on a 120 Hz screen too; a 60 Hz one takes what it can
        map.preferredFramesPerSecond = MLNMapViewPreferredFramesPerSecond(rawValue: 120)
        // the location dot points where the phone faces: among courts all round, which one is ahead
        map.showsUserHeadingIndicator = true
        map.attributionButton.isHidden = true
        map.logoView.isHidden = true
        map.compassViewPosition = .topRight
        map.compassView.image = compassImage()
        map.compassView.sizeToFit()
        for c in map.compassView.constraints where c.firstAttribute == .width || c.firstAttribute == .height { c.constant = mapControlSize }
        map.compassView.layer.shadowColor = UIColor.black.cgColor
        map.compassView.layer.shadowOpacity = 0.12
        map.compassView.layer.shadowRadius = 5
        map.compassView.layer.shadowOffset = CGSize(width: 0, height: 1.5)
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
        _ = model.isBusy
        _ = model.panelFrame
        _ = model.topBarBottom
        _ = model.forecast
        _ = model.outdoorOnly; _ = model.litOnly; _ = model.publicOnly
        map.showsUserLocation = model.location.location != nil
        placeCompass(map)
        context.coordinator.modelDidChange()
    }
}

extension MapView {
    /// The compass (shown while the map is turned) goes under the top bar, at its trailing edge, in the map tools'
    /// column; when the tools or the card reach up to that row, under the city at the leading edge; when the card
    /// covers that too (opened full, or the closed iPhone Duo's strip), it hides. Its margins count from the safe
    /// area, the bar's bottom and the card's top from the screen's top.
    fileprivate func placeCompass(_ map: MLNMapView) {
        let inset = max(0, (mapControlSize - map.compassView.bounds.width) / 2)
        let top = model.topBarBottom + mapControlMargin, bottom = top + mapControlSize
        let panel = model.panelFrame
        let sidePanel = panel.width > 0 && panel.width < map.bounds.width * 0.7
        var position = MLNOrnamentPosition.topRight
        var visible = true
        if !sidePanel, panel.height > 0 {
            let tools: CGFloat
            switch model.hasVerticalBar ? .none : model.tools {
            case .all: tools = 3 * mapControlSize + 2
            case .locate: tools = mapControlSize
            case .none: tools = 0
            }
            if tools > 0, panel.minY - mapControlMargin - tools < bottom + mapControlMargin { position = .topLeft }
            if panel.minY < bottom + mapControlMargin { visible = false }
        }
        let margins = CGPoint(x: mapControlMargin + inset, y: max(0, top - map.safeAreaInsets.top) + inset)
        if map.compassViewPosition != position { map.compassViewPosition = position }
        if map.compassViewMargins != margins { map.compassViewMargins = margins }
        let visibility: MLNOrnamentVisibility = visible ? .adaptive : .hidden
        if map.compassView.compassVisibility != visibility { map.compassView.compassVisibility = visibility }
    }
}

/// The compass in the controls' own look: a light disc as thick as they are, with their edge, and a needle whose
/// red end points north.
private func compassImage() -> UIImage {
    let size = mapControlSize
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
        let c = ctx.cgContext
        let disc = CGRect(x: 0.5, y: 0.5, width: size - 1, height: size - 1)
        c.setFillColor(StyleE.sheet.withAlphaComponent(0.96).cgColor)
        c.fillEllipse(in: disc)
        c.setStrokeColor(StyleE.ink.withAlphaComponent(0.16).cgColor)
        c.setLineWidth(1)
        c.strokeEllipse(in: disc)
        let mid = size / 2, half: CGFloat = 5, reach: CGFloat = 14
        func needle(_ tip: CGFloat, _ color: UIColor) {
            c.beginPath()
            c.move(to: CGPoint(x: mid, y: mid + tip))
            c.addLine(to: CGPoint(x: mid - half, y: mid))
            c.addLine(to: CGPoint(x: mid + half, y: mid))
            c.closePath()
            c.setFillColor(color.cgColor)
            c.fillPath()
        }
        needle(-reach, StyleE.accent)
        needle(reach, StyleE.secondaryText)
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
