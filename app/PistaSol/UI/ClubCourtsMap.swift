import MapLibre
import PistaSolKit
import SwiftUI

/// The club's courts over the page of corrections, as they are after what was filled in: touching one picks it. They
/// are all of one blue, the main map's for shade, as the sun does not matter here, and waves run out from the picked one.
struct ClubCourtsMap: UIViewRepresentable {
    struct Mark: Equatable {
        var id: String
        var ring: [GeoPoint]
        var center: GeoPoint
        /// Its number, "?" when there is none.
        var label: String
        var isChanged: Bool
        var isGone: Bool
    }

    let model: AppModel
    let marks: [Mark]
    let picked: String
    let pick: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FittingMap {
        let map = FittingMap(frame: .zero, styleURL: StyleLoader.styleURL(packDirectory: model.packDirectory, version: model.pack.manifest.version))
        map.delegate = context.coordinator
        context.coordinator.pulse.attach(to: map)
        map.automaticallyAdjustsContentInset = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.attributionButton.isHidden = true
        map.logoView.isHidden = true
        map.minimumZoomLevel = 15
        map.maximumZoomLevel = 20
        map.courts = marks.flatMap(\.ring)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        map.gestureRecognizers?.filter { $0 is UITapGestureRecognizer }.forEach { tap.require(toFail: $0) }
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: FittingMap, context: Context) {
        let c = context.coordinator
        c.pick = pick
        guard c.marks != marks || c.picked != picked else { return }
        c.marks = marks
        c.picked = picked
        c.draw(on: map)
    }

    /// Shows all the courts at once, until it is moved by hand.
    final class FittingMap: MLNMapView {
        var courts: [GeoPoint] = []
        var movedByHand = false
        private var fitted = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0, bounds.size != fitted, !movedByHand, !courts.isEmpty else { return }
            fitted = bounds.size
            let lons = courts.map(\.lon), lats = courts.map(\.lat)
            let box = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: lats.min()!, longitude: lons.min()!),
                                          ne: CLLocationCoordinate2D(latitude: lats.max()!, longitude: lons.max()!))
            // the page's rounded top covers the map's lowest part
            setVisibleCoordinateBounds(box, edgePadding: UIEdgeInsets(top: 22, left: 28, bottom: 22 + 22, right: 28), animated: false, completionHandler: nil)
            if zoomLevel > 18.6 { zoomLevel = 18.6 }
        }
    }

    @MainActor final class Coordinator: NSObject, MLNMapViewDelegate {
        var marks: [Mark] = []
        var picked = ""
        var pick: (String) -> Void = { _ in }
        private var source: MLNShapeSource?
        private var numbers: [String: MapLabel] = [:]
        let pulse = CourtPulse()

        nonisolated func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) {
            MainActor.assumeIsolated {
                guard let style = map.style else { return }
                let courts = MLNShapeSource(identifier: "club-courts", shape: nil, options: nil)
                style.addSource(courts)
                source = courts
                func line(_ id: String, _ look: String, _ colour: UIColor, _ width: Double) -> MLNLineStyleLayer {
                    let line = MLNLineStyleLayer(identifier: id, source: courts)
                    line.predicate = NSPredicate(format: look)
                    line.lineColor = NSExpression(forConstantValue: colour)
                    line.lineWidth = NSExpression(forConstantValue: width)
                    line.lineJoin = NSExpression(forConstantValue: "round")
                    return line
                }
                let fill = MLNFillStyleLayer(identifier: "club-courts-fill", source: courts)
                fill.predicate = NSPredicate(format: "gone == NO")
                fill.fillColor = NSExpression(forConstantValue: StyleE.courtShade)
                style.addLayer(fill)
                style.addLayer(line("club-courts-line", "gone == NO", StyleE.sheet, 1.2))
                // one that is not there is only an outline
                let goneLine = line("club-gone-line", "gone == YES", StyleE.ink, 1)
                goneLine.lineDashPattern = NSExpression(forConstantValue: [3, 2])
                style.addLayer(goneLine)
                draw(on: map)
            }
        }

        func draw(on map: MLNMapView) {
            source?.shape = MLNShapeCollectionFeature(shapes: marks.map {
                ShadowFeatures.polygon($0.ring, attributes: ["gone": $0.isGone])
            })
            pulse.show(marks.first { $0.id == picked }?.ring)
            let wanted = Dictionary(uniqueKeysWithValues: marks.map { ("\($0.id)|\($0.label)|\($0.isChanged)|\($0.isGone)|\($0.center.lon)|\($0.center.lat)", $0) })
            let old = numbers.keys.filter { wanted[$0] == nil }
            map.removeAnnotations(old.compactMap { numbers.removeValue(forKey: $0) })
            for (key, mark) in wanted where numbers[key] == nil {
                let label = MapLabel(kind: mark.isChanged ? .changed : .number, text: mark.isGone ? "✕" : mark.label)
                label.coordinate = CLLocationCoordinate2D(latitude: mark.center.lat, longitude: mark.center.lon)
                numbers[key] = label
                map.addAnnotation(label)
            }
        }

        nonisolated func mapView(_ map: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard let mark = annotation as? MapLabel else { return nil }
            let kind = mark.kind, text = mark.text
            nonisolated(unsafe) var view: MLNAnnotationView?
            MainActor.assumeIsolated {
                let label = MapLabelView(kind: kind, reuseIdentifier: kind == .changed ? "changed" : "number")
                label.show(text)
                view = label
            }
            return view
        }

        nonisolated func mapView(_ map: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            MainActor.assumeIsolated {
                if reason.contains(.gesturePan) || reason.contains(.gesturePinch) { (map as? FittingMap)?.movedByHand = true }
            }
        }

        nonisolated func mapView(_ map: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
            MainActor.assumeIsolated { pulse.place() }
        }

        nonisolated func mapView(_ map: MLNMapView, regionDidChangeAnimated animated: Bool) {
            MainActor.assumeIsolated { pulse.place() }
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let map = tap.view as? MLNMapView else { return }
            let p = tap.location(in: map)
            let outlines = marks.map { mark in
                mark.ring.map { corner in
                    let at = map.convert(CLLocationCoordinate2D(latitude: corner.lat, longitude: corner.lon), toPointTo: map)
                    return LocalPoint(x: at.x, y: at.y)
                }
            }
            guard let i = CourtPick.hit(at: LocalPoint(x: p.x, y: p.y), in: outlines, reach: 24), marks[i].id != picked else { return }
            Haptics.tick(firm: false)
            pick(marks[i].id)
        }
    }
}
