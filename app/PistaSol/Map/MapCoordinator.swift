import MapLibre
import os
import PistaSolKit
import SwiftUI

@MainActor
final class MapCoordinator: NSObject, MLNMapViewDelegate {
    nonisolated static let shadowMinZoom = 15.0
    static let scrubInterval: TimeInterval = 0.066
    private static let signposter = OSSignposter(subsystem: "io.github.iodiot.pistasol", category: "shadows")

    let model: AppModel
    weak var mapView: MLNMapView?
    private var styleLoaded = false
    private var shadowSource: MLNShapeSource?
    private var courtSource: MLNShapeSource?
    private var sunPathSource: MLNShapeSource?
    private var courtShadeSource: MLNShapeSource?
    private var nightLayer: MLNBackgroundStyleLayer?

    private var requestID = 0
    private var running = false
    private var pending = false
    private var lastStart = Date.distantPast
    private var lastDate: Date?
    private var lastSelection: String?
    private var lastFilters = ""

    init(model: AppModel) {
        self.model = model
    }

    // MARK: - Model changes

    func modelDidChange() {
        guard styleLoaded else { return }
        if let target = model.flyTo, let map = mapView {
            model.flyTo = nil
            map.setCenter(CLLocationCoordinate2D(latitude: target.lat, longitude: target.lon), zoomLevel: model.flyZoom, animated: true)
        }
        let filterKey = "\(model.outdoorOnly)\(model.litOnly)\(model.publicOnly)"
        if lastDate != model.date || lastSelection != model.selectedCourtID || lastFilters != filterKey {
            lastDate = model.date
            lastSelection = model.selectedCourtID
            lastFilters = filterKey
            scheduleRefresh()
        }
    }

    // MARK: - Delegate

    nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        MainActor.assumeIsolated {
            guard let style = self.mapView?.style else { return }
            installLayers(style)
            styleLoaded = true
            lastDate = model.date
            lastSelection = model.selectedCourtID
            scheduleRefresh()
            updatePlaceLabels()
        }
    }

    nonisolated func mapViewDidFinishRenderingMap(_ mapView: MLNMapView, fullyRendered: Bool) {
        MainActor.assumeIsolated { if fullyRendered { updatePlaceLabels() } }
    }

    nonisolated func mapViewDidBecomeIdle(_ mapView: MLNMapView) {
        MainActor.assumeIsolated { updatePlaceLabels() }
    }

    /// Keep the map centre over the city pack's area so the view never drifts into empty map.
    nonisolated func mapView(_ mapView: MLNMapView, shouldChangeFrom oldCamera: MLNMapCamera, to newCamera: MLNMapCamera) -> Bool {
        let c = newCamera.centerCoordinate
        return MainActor.assumeIsolated {
            let b = model.pack.manifest.bbox
            return c.longitude >= b[0] && c.longitude <= b[2] && c.latitude >= b[1] && c.latitude <= b[3]
        }
    }

    nonisolated func mapView(_ mapView: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
        MainActor.assumeIsolated { updatePlaceLabels() }
    }

    nonisolated func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
        MainActor.assumeIsolated {
            if let c = self.mapView?.centerCoordinate { model.mapCentre = GeoPoint(lon: c.longitude, lat: c.latitude) }
            updatePlaceLabels()
            scheduleRefresh()
        }
    }

    // MARK: - Layers

    private func installLayers(_ style: MLNStyle) {
        let shadows = MLNShapeSource(identifier: "shadows", shape: nil, options: nil)
        let courts = MLNShapeSource(identifier: "courts", shape: nil, options: nil)
        let sunPath = MLNShapeSource(identifier: "sunpath", shape: nil, options: nil)
        [shadows, courts, sunPath].forEach(style.addSource)
        shadowSource = shadows
        courtSource = courts
        sunPathSource = sunPath

        let shadowFill = MLNFillStyleLayer(identifier: "shadows-fill", source: shadows)
        shadowFill.fillColor = NSExpression(forConstantValue: StyleE.shadow)
        shadowFill.fillAntialiased = NSExpression(forConstantValue: false)
        if let building = style.layer(withIdentifier: "building") {
            style.insertLayer(shadowFill, below: building)
        } else {
            style.addLayer(shadowFill)
        }

        let night = MLNBackgroundStyleLayer(identifier: "night")
        night.backgroundColor = NSExpression(forConstantValue: StyleE.night)
        night.backgroundOpacity = NSExpression(forConstantValue: 0)
        style.addLayer(night)
        nightLayer = night

        let courtFill = MLNFillStyleLayer(identifier: "courts-fill", source: courts)
        courtFill.fillColor = NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "exposure"),
            in: [
                NSExpression(forConstantValue: Exposure.sun.rawValue): NSExpression(forConstantValue: StyleE.courtSun),
                NSExpression(forConstantValue: Exposure.partly.rawValue): NSExpression(forConstantValue: StyleE.courtSun),
                NSExpression(forConstantValue: Exposure.shade.rawValue): NSExpression(forConstantValue: StyleE.courtShade),
                NSExpression(forConstantValue: Exposure.underRoof.rawValue): NSExpression(forConstantValue: StyleE.courtRoof),
            ],
            default: NSExpression(forConstantValue: StyleE.courtNoSun))
        style.addLayer(courtFill)

        // shade falling on the courts themselves, drawn over the court colour
        let courtShade = MLNShapeSource(identifier: "court-shade", shape: nil, options: nil)
        style.addSource(courtShade)
        courtShadeSource = courtShade
        let shadeFill = MLNFillStyleLayer(identifier: "court-shade-fill", source: courtShade)
        shadeFill.fillColor = NSExpression(forConstantValue: StyleE.ink)
        shadeFill.fillOpacity = NSExpression(forConstantValue: 0.38)
        shadeFill.fillAntialiased = NSExpression(forConstantValue: false)
        style.addLayer(shadeFill)

        let courtLine = MLNLineStyleLayer(identifier: "courts-line", source: courts)
        courtLine.lineColor = NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "stroke"),
            in: [NSExpression(forConstantValue: "selected"): NSExpression(forConstantValue: StyleE.ink),
                 NSExpression(forConstantValue: "partly"): NSExpression(forConstantValue: StyleE.courtShade)],
            default: NSExpression(forConstantValue: UIColor.white))
        courtLine.lineWidth = NSExpression(forKeyPath: "strokeWidth")
        style.addLayer(courtLine)

        let halo = MLNLineStyleLayer(identifier: "sunpath-halo", source: sunPath)
        halo.predicate = NSPredicate(format: "kind IN {'ring', 'arc', 'north', 'ray'}")
        halo.lineColor = NSExpression(forConstantValue: StyleE.halo)
        halo.lineOpacity = NSExpression(forConstantValue: 0.85)
        halo.lineWidth = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                      in: [NSExpression(forConstantValue: "arc"): NSExpression(forConstantValue: 5.5)],
                                      default: NSExpression(forConstantValue: 3.5))
        halo.lineCap = NSExpression(forConstantValue: "round")
        style.addLayer(halo)

        let ring = MLNLineStyleLayer(identifier: "sunpath-ring", source: sunPath)
        ring.predicate = NSPredicate(format: "kind == 'ring'")
        ring.lineColor = NSExpression(forConstantValue: StyleE.ink)
        ring.lineWidth = NSExpression(forConstantValue: 1.2)
        ring.lineDashPattern = NSExpression(forConstantValue: [3, 3])
        style.addLayer(ring)

        let arc = MLNLineStyleLayer(identifier: "sunpath-arc", source: sunPath)
        arc.predicate = NSPredicate(format: "kind IN {'arc', 'north', 'ray'}")
        arc.lineColor = NSExpression(forConstantValue: StyleE.ink)
        arc.lineWidth = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                     in: [NSExpression(forConstantValue: "arc"): NSExpression(forConstantValue: 2.2)],
                                     default: NSExpression(forConstantValue: 1.2))
        arc.lineCap = NSExpression(forConstantValue: "round")
        style.addLayer(arc)

        let dots = MLNCircleStyleLayer(identifier: "sunpath-dots", source: sunPath)
        dots.predicate = NSPredicate(format: "kind IN {'tick', 'sun'}")
        dots.circleColor = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                        in: [NSExpression(forConstantValue: "sun"): NSExpression(forConstantValue: StyleE.courtSun)],
                                        default: NSExpression(forConstantValue: StyleE.ink))
        dots.circleRadius = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                         in: [NSExpression(forConstantValue: "sun"): NSExpression(forConstantValue: 7)],
                                         default: NSExpression(forConstantValue: 2.2))
        dots.circleStrokeColor = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                              in: [NSExpression(forConstantValue: "sun"): NSExpression(forConstantValue: StyleE.ink)],
                                              default: NSExpression(forConstantValue: StyleE.halo))
        dots.circleStrokeWidth = NSExpression(forMLNMatchingKey: NSExpression(forKeyPath: "kind"),
                                              in: [NSExpression(forConstantValue: "sun"): NSExpression(forConstantValue: 2.5)],
                                              default: NSExpression(forConstantValue: 1.5))
        style.addLayer(dots)
    }

    // MARK: - Refresh (latest request wins)

    func scheduleRefresh() {
        guard styleLoaded else { return }
        if running { pending = true; return }
        let wait = model.isScrubbing ? max(0, Self.scrubInterval - Date().timeIntervalSince(lastStart)) : 0
        running = true
        Task { @MainActor in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            await refresh()
            running = false
            if pending { pending = false; scheduleRefresh() }
        }
    }

    private struct Snapshot: Sendable {
        var shadows: [[GeoPoint]]
        var states: [String: CourtSunState]
        var diagram: CourtDiagram?
        var sunUp: Bool
        var shadeCells: [[GeoPoint]] = []
    }

    private func refresh() async {
        guard let map = mapView else { return }
        lastStart = Date()
        requestID += 1
        let id = requestID
        let date = model.date
        let courts = model.courts
        let cache = model.sceneCache
        let courtScenes = model.courtScenes
        let zoom = map.zoomLevel
        let vb = map.visibleCoordinateBounds
        let bounds = GeoBounds(minLon: vb.sw.longitude, minLat: vb.sw.latitude, maxLon: vb.ne.longitude, maxLat: vb.ne.latitude)
        let timeZone = model.timeZone
        let selected = model.selectedCourt
        let signpostID = Self.signposter.makeSignpostID()
        let interval = Self.signposter.beginInterval("refresh", id: signpostID)
        let started = Date()

        let snapshot = await Task.detached(priority: .userInitiated) { () -> Snapshot in
            let centre = GeoPoint(lon: (bounds.minLon + bounds.maxLon) / 2, lat: (bounds.minLat + bounds.maxLat) / 2)
            let sun = sunPosition(at: date, lat: centre.lat, lon: centre.lon)
            let cached: CachedScene? = zoom >= Self.shadowMinZoom ? try? cache.scene(for: bounds.expanded(byMetres: 150)) : nil
            let empty = ShadowScene(buildings: [], trees: [], origin: centre)
            var shadows: [[GeoPoint]] = []
            let shadowSet = cached?.scene.shadowSet(sun: sun)
            if let cached, let shadowSet {
                shadows = shadowSet.polygons.map { $0.map(cached.scene.projection.unproject) }
            }
            let sunset = sunTimes(on: date, lat: centre.lat, lon: centre.lon, timeZone: timeZone).sunset
            // every court is judged from its own 200 m scene, so its colour does not depend on the map zoom
            var states: [String: CourtSunState] = [:]
            var shadeCells: [[GeoPoint]] = []
            let near = bounds.expanded(byMetres: 50)
            for court in courts {
                let courtSun = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
                let scene = (try? courtScenes.scene(for: court))?.scene ?? empty
                states[court.id] = courtSunState(court: court, scene: scene, sun: courtSun, at: date, sunset: sunset)
                if zoom >= Self.shadowMinZoom, near.minLon <= court.center.lon, court.center.lon <= near.maxLon,
                   near.minLat <= court.center.lat, court.center.lat <= near.maxLat {
                    let target = LocalBox([scene.projection.project(court.center)].flatMap { c in
                        [LocalPoint(x: c.x - 20, y: c.y - 20), LocalPoint(x: c.x + 20, y: c.y + 20)] })
                    shadeCells += courtShadeCells(court: court, scene: scene,
                                                  shadowSet: scene.shadowSet(sun: courtSun, reaching: target), sun: courtSun)
                }
            }
            var diagram: CourtDiagram?
            if let selected {
                let selSun = sunPosition(at: date, lat: selected.center.lat, lon: selected.center.lon)
                let scene = (try? courtScenes.scene(for: selected))?.scene ?? empty
                diagram = courtDiagram(court: selected, scene: scene, shadowSet: scene.shadowSet(sun: selSun), sun: selSun)
            }
            return Snapshot(shadows: shadows, states: states, diagram: diagram, sunUp: sun.isUp, shadeCells: shadeCells)
        }.value

        let computed = Date()
        guard id == requestID else { Self.signposter.endInterval("refresh", interval); return }   // superseded
        apply(snapshot)
        Self.signposter.endInterval("refresh", interval)
        Logger(subsystem: "io.github.iodiot.pistasol", category: "shadows").notice(
            "refresh compute \(Int(computed.timeIntervalSince(started) * 1000)) ms, apply \(Int(Date().timeIntervalSince(computed) * 1000)) ms, \(snapshot.shadows.count) shadows")
    }

    private func apply(_ snapshot: Snapshot) {
        shadowSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.shadows.map { ShadowFeatures.polygon($0) })
        let selected = model.selectedCourtID
        let courtFeatures = model.visibleCourts.map { court -> MLNPolygonFeature in
            let state = snapshot.states[court.id]
            let isSelected = court.id == selected
            let stroke = isSelected ? "selected" : state?.exposure == .partly ? "partly" : "plain"
            return ShadowFeatures.polygon(ShadowFeatures.courtRing(court), attributes: [
                "id": court.id, "exposure": state?.exposure.rawValue ?? Exposure.unknown.rawValue,
                "stroke": stroke, "strokeWidth": isSelected ? 2.5 : stroke == "partly" ? 2 : 1,
            ])
        }
        courtSource?.shape = MLNShapeCollectionFeature(shapes: courtFeatures)
        courtShadeSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.shadeCells.map { ShadowFeatures.polygon($0) })
        if let court = model.selectedCourt {
            sunPathSource?.shape = MLNShapeCollectionFeature(
                shapes: SunPathOverlay.features(court: court, date: model.date, timeZone: model.timeZone))
        } else {
            sunPathSource?.shape = nil
        }
        model.courtStates = snapshot.states
        model.selectedDiagram = snapshot.diagram
        nightLayer?.backgroundOpacity = NSExpression(forConstantValue: snapshot.sunUp ? 0 : 0.35)
        updateSelectedProfile()
    }

    /// Day profile for the selected court, recomputed when the selection or the day changes.
    private var profileKey: String?
    private func updateSelectedProfile() {
        guard let court = model.selectedCourt else { model.selectedProfile = nil; profileKey = nil; return }
        let day = localDayRange(containing: model.date, timeZone: model.timeZone).start
        let key = "\(court.id)|\(day.timeIntervalSince1970)"
        guard key != profileKey else { return }
        profileKey = key
        let courtScenes = model.courtScenes, timeZone = model.timeZone
        Task.detached(priority: .utility) {
            let scene = (try? courtScenes.scene(for: court))?.scene ?? ShadowScene(buildings: [], trees: [], origin: court.center)
            let profile = dayProfile(court: court, scene: scene, day: day, timeZone: timeZone)
            await MainActor.run { [weak self] in
                guard let self, self.profileKey == key else { return }
                self.model.selectedProfile = profile
            }
        }
    }

    // MARK: - Taps

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let map = mapView, gesture.state == .ended else { return }
        let p = gesture.location(in: map)
        let rect = CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)
        let hit = map.visibleFeatures(in: rect, styleLayerIdentifiers: ["courts-fill"]).first
        model.selectedCourtID = hit?.attribute(forKey: "id") as? String
    }

    // MARK: - Place labels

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
