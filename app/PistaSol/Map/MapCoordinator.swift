import MapLibre
import os
import PistaSolKit
import SwiftUI

@MainActor
final class MapCoordinator: NSObject, MLNMapViewDelegate {
    /// With no court selected, shadows show from this zoom on, around the courts in view: where the club markers
    /// have given way to the courts themselves.
    nonisolated static let shadowMinZoom = clubMarkerGoneZoom
    /// At most this many courts in view (the closest to the middle) get their own shade drawn.
    nonisolated static let shadedCourtsMax = 40
    /// Shadows around the selected court are full strength up to here and fade into the land by fadeEndM.
    nonisolated static let fadeStartM = 160.0
    nonisolated static let fadeEndM = 240.0
    /// Up to one refresh per screen frame while scrubbing; a refresh never starts before the last one is drawn,
    /// so a slower phone simply gets fewer updates instead of a backlog.
    static let scrubInterval: TimeInterval = 1.0 / 60
    private static let signposter = OSSignposter(subsystem: "io.github.iodiot.pistasol", category: "shadows")

    let model: AppModel
    weak var mapView: MLNMapView?
    private var styleLoaded = false
    private var shadowSource: MLNShapeSource?
    private var crownSource: MLNShapeSource?
    private var courtSource: MLNShapeSource?
    private var sunPathSource: MLNShapeSource?
    private var courtShadeSource: MLNShapeSource?
    private var nightLayer: MLNBackgroundStyleLayer?
    private var courtFillLayer: MLNFillStyleLayer?

    /// Courts coloured by their sun; with the sun down, `noSun`.
    private static func courtFillColor(noSun: UIColor) -> NSExpression {
        NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "exposure"),
            in: [
                NSExpression(forConstantValue: Exposure.sun.rawValue): NSExpression(forConstantValue: StyleE.courtSun),
                NSExpression(forConstantValue: Exposure.partly.rawValue): NSExpression(forConstantValue: StyleE.courtSun),
                NSExpression(forConstantValue: Exposure.shade.rawValue): NSExpression(forConstantValue: StyleE.courtShade),
                NSExpression(forConstantValue: Exposure.underRoof.rawValue): NSExpression(forConstantValue: StyleE.courtRoof),
            ],
            default: NSExpression(forConstantValue: noSun))
    }
    private var clubSource: MLNShapeSource?
    private var pulseLayer: MLNCircleStyleLayer?
    private var pulseTimer: Timer?
    private let pulseStart = Date()
    /// Club markers show when zoomed out and fade away as the courts themselves become readable.
    nonisolated static let clubMarkerFullZoom = 14.0
    nonisolated static let clubMarkerGoneZoom = 15.5

    private var requestID = 0
    private var running = false
    private var pending = false
    private var lastStart = Date.distantPast
    private var lastDate: Date?
    private var lastSelection: String?
    private var lastFilters = ""
    private var lastScrubbing = false

    init(model: AppModel) {
        self.model = model
    }

    // MARK: - Model changes

    private var lastWeatherKey: String?

    func modelDidChange() {
        guard styleLoaded else { return }
        if let court = model.selectedCourt {
            let state = model.weatherStore.state(place: model.weatherPlace(for: court), day: model.date, timeZone: model.timeZone)
            let key = "\(court.id)|\(String(describing: state))"
            if key != lastWeatherKey { lastWeatherKey = key; scheduleRefresh() }
        }
        if let target = model.flyTo, let map = mapView {
            model.flyTo = nil
            // keepSelectionVisible's own pan would cut the zoom short, so it waits until the flight lands
            flying = true
            map.setCenter(CLLocationCoordinate2D(latitude: target.lat, longitude: target.lon), zoomLevel: model.flyZoom,
                          direction: map.direction, animated: true) { [weak self] in
                guard let self else { return }
                self.flying = false
                self.framedSelection = nil
                self.keepSelectionVisible()
            }
        }
        if !flying { keepSelectionVisible() }
        let filterKey = "\(model.outdoorOnly)\(model.litOnly)\(model.publicOnly)"
        if lastScrubbing && !model.isScrubbing { lastScrubbing = false; scheduleRefresh() }
        lastScrubbing = model.isScrubbing
        if lastDate != model.date || lastSelection != model.selectedCourtID || lastFilters != filterKey {
            lastDate = model.date
            lastSelection = model.selectedCourtID
            if lastFilters != filterKey { updatePlaceLabels() }   // the numbers of the courts that come and go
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
        MainActor.assumeIsolated {
            updatePlaceLabels()
            // the map changed size (iPhone Duo folded or unfolded): frame the selected court again
            keepSelectionVisible()
        }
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
            if let map = self.mapView {
                model.mapCentre = GeoPoint(lon: map.centerCoordinate.longitude, lat: map.centerCoordinate.latitude)
                model.mapZoom = map.zoomLevel
            }
            updatePlaceLabels()
            scheduleRefresh()
        }
    }

    // MARK: - Layers

    private func installLayers(_ style: MLNStyle) {
        lastCourtKey = 0
        let shadows = MLNShapeSource(identifier: "shadows", shape: nil, options: nil)
        let courts = MLNShapeSource(identifier: "courts", shape: nil, options: nil)
        let sunPath = MLNShapeSource(identifier: "sunpath", shape: nil, options: nil)
        [shadows, courts, sunPath].forEach(style.addSource)
        shadowSource = shadows
        courtSource = courts
        sunPathSource = sunPath

        // Shadows are see-through, so roads and parks show under them. A fill layer's opacity applies to each
        // polygon, and the overlapping pieces of a building's or a tree row's shadow would darken; a flat
        // fill-extrusion layer's opacity applies to the layer as a whole, so the shade stays even.
        let shadowFill = MLNFillExtrusionStyleLayer(identifier: "shadows-fill", source: shadows)
        // ink fading to land towards the edge of the selected court's scene
        shadowFill.fillExtrusionColor = NSExpression(forMLNInterpolating: NSExpression(forKeyPath: "fade"),
                                                     curveType: .linear, parameters: nil,
                                                     stops: NSExpression(forConstantValue: [0: StyleE.ink, 1: StyleE.land]))
        shadowFill.fillExtrusionHeight = NSExpression(forConstantValue: 0.05)
        shadowFill.fillExtrusionBase = NSExpression(forConstantValue: 0)
        shadowFill.fillExtrusionOpacity = NSExpression(forConstantValue: StyleE.shadowOpacity)
        if let building = style.layer(withIdentifier: "building") {
            style.insertLayer(shadowFill, below: building)
        } else {
            style.addLayer(shadowFill)
        }
        // the trees whose shadows these are, over their shade and under the buildings
        let crowns = MLNShapeSource(identifier: "crowns", shape: nil, options: nil)
        style.addSource(crowns)
        crownSource = crowns
        let crownFill = MLNFillStyleLayer(identifier: "crowns-fill", source: crowns)
        crownFill.fillColor = NSExpression(forConstantValue: StyleE.crown)
        crownFill.fillOpacity = NSExpression(forMLNInterpolating: NSExpression(forKeyPath: "fade"), curveType: .linear,
                                             parameters: nil, stops: NSExpression(forConstantValue: [0: 0.9, 1: 0]))
        style.insertLayer(crownFill, above: shadowFill)

        let night = MLNBackgroundStyleLayer(identifier: "night")
        night.backgroundColor = NSExpression(forConstantValue: StyleE.night)
        night.backgroundOpacity = NSExpression(forConstantValue: 0)
        night.backgroundOpacityTransition = MLNTransition(duration: 0.35, delay: 0)
        style.addLayer(night)
        nightLayer = night

        let courtFill = MLNFillStyleLayer(identifier: "courts-fill", source: courts)
        courtFill.fillColor = Self.courtFillColor(noSun: StyleE.courtNoSun)
        courtFill.fillColorTransition = MLNTransition(duration: 0.35, delay: 0)
        style.addLayer(courtFill)
        courtFillLayer = courtFill

        // shade falling on the courts themselves, drawn over the court colour
        let courtShade = MLNShapeSource(identifier: "court-shade", shape: nil, options: nil)
        style.addSource(courtShade)
        courtShadeSource = courtShade
        let shadeFill = MLNFillStyleLayer(identifier: "court-shade-fill", source: courtShade)
        shadeFill.fillAntialiased = NSExpression(forConstantValue: true)
        shadeFill.fillColor = NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "exposure"),
            in: [NSExpression(forConstantValue: Exposure.sun.rawValue): NSExpression(forConstantValue: StyleE.shaded(StyleE.courtSun)),
                 NSExpression(forConstantValue: Exposure.partly.rawValue): NSExpression(forConstantValue: StyleE.shaded(StyleE.courtSun)),
                 NSExpression(forConstantValue: Exposure.shade.rawValue): NSExpression(forConstantValue: StyleE.shaded(StyleE.courtShade))],
            default: NSExpression(forConstantValue: StyleE.shaded(StyleE.courtNoSun)))
        shadeFill.fillOutlineColor = shadeFill.fillColor
        style.addLayer(shadeFill)

        let courtLine = MLNLineStyleLayer(identifier: "courts-line", source: courts)
        courtLine.lineColor = NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "stroke"),
            in: [NSExpression(forConstantValue: "selected"): NSExpression(forConstantValue: StyleE.ink),
                 NSExpression(forConstantValue: "partly"): NSExpression(forConstantValue: StyleE.courtShade)],
            default: NSExpression(forConstantValue: UIColor.white))
        courtLine.lineWidth = NSExpression(forKeyPath: "strokeWidth")
        style.addLayer(courtLine)

        installClubMarkers(style)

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
        var shadows: [(ring: [GeoPoint], holes: [[GeoPoint]], fade: Double)]
        var states: [String: CourtSunState]
        var diagram: CourtDiagram?
        /// The sun's altitude over the map's centre, for how dark the map is drawn.
        var sunAltitudeDeg: Double
        var courtShade: [(ring: [GeoPoint], holes: [[GeoPoint]], exposure: String)] = []
        var crowns: [(ring: [GeoPoint], fade: Double)] = []
        var partial = false   // only courts in view were recomputed (while scrubbing)
    }

    private func refresh() async {
        guard let map = mapView else { return }
        lastStart = Date()
        requestID += 1
        let id = requestID
        let date = model.date
        let courts = model.courts
        let courtScenes = model.courtScenes
        let vb = map.visibleCoordinateBounds
        let bounds = GeoBounds(minLon: vb.sw.longitude, minLat: vb.sw.latitude, maxLon: vb.ne.longitude, maxLat: vb.ne.latitude)
        let timeZone = model.timeZone
        let selected = model.selectedCourt
        let scrubbing = model.isScrubbing
        let previous = model.courtStates
        let sceneCache = model.sceneCache
        let showShade = selected == nil && map.zoomLevel >= Self.shadowMinZoom
        let shownIDs = showShade ? Set(model.visibleCourts.map(\.id)) : []
        let signpostID = Self.signposter.makeSignpostID()
        let interval = Self.signposter.beginInterval("refresh", id: signpostID)
        let started = Date()

        let snapshot = await Task.detached(priority: .userInitiated) { () -> Snapshot in
            let centre = GeoPoint(lon: (bounds.minLon + bounds.maxLon) / 2, lat: (bounds.minLat + bounds.maxLat) / 2)
            let sun = sunPosition(at: date, lat: centre.lat, lon: centre.lon)
            let empty = ShadowScene(buildings: [], trees: [], origin: centre)
            let sunset = sunTimes(on: date, lat: centre.lat, lon: centre.lon, timeZone: timeZone).sunset
            // every court is judged from its own scene, so its colour does not depend on the map zoom
            // while scrubbing only courts in view (and the selected club) are recomputed; the rest keep their state
            var states: [String: CourtSunState] = scrubbing ? previous : [:]
            let view = bounds.expanded(byMetres: 100)
            for court in courts {
                if scrubbing, court.clubID != selected?.clubID || selected == nil,
                   !(view.minLon <= court.center.lon && court.center.lon <= view.maxLon
                     && view.minLat <= court.center.lat && court.center.lat <= view.maxLat) { continue }
                let courtSun = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
                let scene = (try? courtScenes.scene(for: court))?.scene ?? empty
                states[court.id] = courtSunState(court: court, scene: scene, sun: courtSun, at: date, sunset: sunset)
            }
            // shadows around the selected court, fading out towards the edge of its scene; with none selected and the
            // map close enough, around every court in view
            var shadows: [(ring: [GeoPoint], holes: [[GeoPoint]], fade: Double)] = []
            var courtShade: [(ring: [GeoPoint], holes: [[GeoPoint]], exposure: String)] = []
            var crowns: [(ring: [GeoPoint], fade: Double)] = []
            var diagram: CourtDiagram?
            // the shade on a court itself: the same smooth shapes the court diagram draws, of buildings, trees and the court's own walls
            func addCourtShade(_ court: Court) {
                let cs = (try? courtScenes.scene(for: court))?.scene ?? empty
                let cSun = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
                let exposure = states[court.id]?.exposure.rawValue ?? Exposure.unknown.rawValue
                for shape in PistaSolKit.courtShade(court: court, scene: cs, shadowSet: cs.shadowSet(sun: cSun), sun: cSun) {
                    courtShade.append((shape.outer.map(cs.projection.unproject),
                                       shape.holes.map { $0.map(cs.projection.unproject) }, exposure))
                }
            }
            if let selected {
                let selSun = sunPosition(at: date, lat: selected.center.lat, lon: selected.center.lon)
                let scene = (try? courtScenes.scene(for: selected))?.scene ?? empty
                let set = scene.shadowSet(sun: selSun)
                // the pieces of buildings and trees near the court (each building judged by its centre) become a
                // few smooth shapes: overlapping ovals and pieces merge into one outline with soft corners
                var near: [[LocalPoint]] = []
                for (piece, d) in zip(set.polygons, pieceDistances(set, scene: scene)) where d < Self.fadeEndM {
                    near.append(piece)
                }
                // (on a coarser grid while the time slider moves, to keep up with the finger)
                // roofs stay lit: the shade lies on the ground and starts at each building's walls
                let roofs = scene.footprints(within: Self.fadeEndM + 180)
                for shape in softShade(near, halfExtentM: Self.fadeEndM + 180, cellM: scrubbing ? 2.5 : 1, roofs: roofs) {
                    // a shape fades by where its outline's middle lies
                    let c = shape.outer.reduce(LocalPoint(x: 0, y: 0), +) * (1 / Double(shape.outer.count))
                    let fade = min(1, max(0, (hypot(c.x, c.y) - Self.fadeStartM) / (Self.fadeEndM - Self.fadeStartM)))
                    guard fade < 1 else { continue }
                    shadows.append((shape.outer.map(scene.projection.unproject),
                                    shape.holes.map { $0.map(scene.projection.unproject) }, fade))
                }
                for crown in scene.crowns(within: Self.fadeEndM) {
                    let d = hypot(crown.center.x, crown.center.y)
                    let fade = min(1, max(0, (d - Self.fadeStartM) / (Self.fadeEndM - Self.fadeStartM)))
                    let ring = (0..<16).map { i -> LocalPoint in
                        let a = Double(i) / 16 * 2 * .pi
                        return crown.center + LocalPoint(x: cos(a) * crown.radiusM, y: sin(a) * crown.radiusM)
                    }
                    crowns.append((ring.map(scene.projection.unproject), fade))
                }
                diagram = courtDiagram(court: selected, scene: scene, shadowSet: set, sun: selSun)
                for court in courts where court.id == selected.id || (selected.clubID != nil && court.clubID == selected.clubID) {
                    addCourtShade(court)
                }
            } else if showShade {
                // a little more than the view, so a small drag does not uncover the edge of the shade
                let wide = bounds.expanded(byMetres: 60)
                let around = wide.expanded(byMetres: Self.fadeEndM)
                let near = courts.filter { around.contains($0.center) && shownIDs.contains($0.id) }
                if !near.isEmpty, let scene = (try? sceneCache.scene(for: wide))?.scene {
                    let shade = mapShade(scene: scene, sun: sun, courts: near.map(\.center), view: wide,
                                         nearM: Self.fadeStartM, farM: Self.fadeEndM, quick: scrubbing)
                    shadows = shade.shapes.map { ($0.outer, $0.holes, $0.fade) }
                    crowns = shade.crowns
                    func offset(_ c: Court) -> Double { hypot((c.center.lon - centre.lon) * 0.75, c.center.lat - centre.lat) }
                    near.filter { wide.contains($0.center) }
                        .sorted { offset($0) < offset($1) }.prefix(Self.shadedCourtsMax).forEach(addCourtShade)
                }
            }
            return Snapshot(shadows: shadows, states: states, diagram: diagram, sunAltitudeDeg: sun.altitudeDeg, courtShade: courtShade,
                            crowns: crowns, partial: scrubbing)
        }.value

        let computed = Date()
        guard id == requestID else { Self.signposter.endInterval("refresh", interval); return }   // superseded
        apply(snapshot)
        Self.signposter.endInterval("refresh", interval)
        Logger(subsystem: "io.github.iodiot.pistasol", category: "shadows").notice(
            "refresh compute \(Int(computed.timeIntervalSince(started) * 1000)) ms, apply \(Int(Date().timeIntervalSince(computed) * 1000)) ms, \(snapshot.shadows.count) shadows")
    }

    private var lastCourtKey = 0

    /// Changes only when a visible court changes colour, the selection or the filters change.
    private func courtLayerKey(_ states: [String: CourtSunState], selected: String?) -> Int {
        var h = Hasher()
        h.combine(selected)
        h.combine(model.outdoorOnly); h.combine(model.litOnly); h.combine(model.publicOnly)
        for court in model.visibleCourts { h.combine(states[court.id]?.exposure.rawValue) }
        return h.finalize()
    }

    private func apply(_ snapshot: Snapshot) {
        shadowSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.shadows.map { ShadowFeatures.polygon($0.ring, holes: $0.holes, attributes: ["fade": $0.fade]) })
        crownSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.crowns.map { ShadowFeatures.polygon($0.ring, attributes: ["fade": $0.fade]) })
        let selected = model.selectedCourtID
        let courtKey = courtLayerKey(snapshot.states, selected: selected)
        if courtKey != lastCourtKey {
        lastCourtKey = courtKey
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
        updateClubMarkers(states: snapshot.states)
        }
        courtShadeSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.courtShade.map {
            ShadowFeatures.polygon($0.ring, holes: $0.holes, attributes: ["exposure": $0.exposure])
        })
        if let court = model.selectedCourt {
            // the wind is shown on the court diagram in the card, not again on the map
            sunPathSource?.shape = MLNShapeCollectionFeature(shapes: SunPathOverlay.features(court: court, date: model.date,
                                                                                            timeZone: model.timeZone))
        } else {
            sunPathSource?.shape = nil
        }
        model.courtStates = snapshot.states
        model.selectedDiagram = snapshot.diagram
        // dusk deepens gradually from a low sun to the end of civil twilight
        nightLayer?.backgroundOpacity = NSExpression(forConstantValue: 0.35 * nightDarkness(altitudeDeg: snapshot.sunAltitudeDeg))
        // at sunset the courts keep the colour of shade, turning to their night colour through dusk
        courtFillLayer?.fillColor = Self.courtFillColor(
            noSun: StyleE.courtShade.mixed(with: StyleE.courtNoSun, amount: duskProgress(altitudeDeg: snapshot.sunAltitudeDeg)))
        updateSelectedProfile()
    }

    /// Day profile for the selected court, recomputed when the selection or the day changes.
    private var profileKey: String?
    private func updateSelectedProfile() {
        guard let court = model.selectedCourt else {
            model.selectedProfile = nil; model.nextDayProfile = nil; profileKey = nil; return
        }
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
            let next = localDayRange(containing: day.addingTimeInterval(36 * 3600), timeZone: timeZone).start
            let nextProfile = dayProfile(court: court, scene: scene, day: next, timeZone: timeZone)
            await MainActor.run { [weak self] in
                guard let self, self.profileKey == key else { return }
                self.model.nextDayProfile = nextProfile
            }
        }
    }

    // MARK: - Keeping the selected court in view

    private var framedSelection: String?
    private var framedLayout: [CGFloat] = []
    /// A flight to a point (search, locate) is under way; framing the selected court waits for it.
    private var flying = false
    private var reframeTask: Task<Void, Never>?

    /// A new court is framed at once. When the layout around it changes (the card grows, the top bar wraps,
    /// the iPhone Duo folds or unfolds), the map waits until things settle and frames the court again.
    private func keepSelectionVisible() {
        guard let map = mapView, let court = model.selectedCourt else { framedSelection = nil; return }
        let panel = model.panelFrame
        let layout = [panel.minX, panel.minY, panel.maxX, panel.maxY, model.topBarBottom, map.bounds.width, map.bounds.height]
        if court.id != framedSelection {
            framedSelection = court.id
            framedLayout = layout
            reframeTask?.cancel()
            frameSelectedCourt()
        } else if zip(layout, framedLayout).contains(where: { abs($0 - $1) > 8 }) || layout.count != framedLayout.count {
            framedLayout = layout
            reframeTask?.cancel()
            reframeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.frameSelectedCourt()
            }
        }
    }

    private func frameSelectedCourt() {
        guard let map = mapView, let court = model.selectedCourt else { return }
        let panel = model.panelFrame
        let coordinate = CLLocationCoordinate2D(latitude: court.center.lat, longitude: court.center.lon)
        let p = map.convert(coordinate, toPointTo: map)
        // the open part of the map: under the top bar (one or two rows), and beside a side panel on wide screens
        // or above a bottom card otherwise
        var open = map.bounds
        open.origin.y = max(model.topBarBottom, map.safeAreaInsets.top + 50) + 12
        open.size.height = map.bounds.height - open.origin.y
        if panel.width > 0, panel.width < map.bounds.width * 0.7 {
            let left = panel.maxX + 16
            open.origin.x = left
            open.size.width = map.bounds.width - left - 16
        } else if panel.height > 0 {
            open.size.height = min(panel.minY, map.bounds.height) - 24 - open.origin.y
        }
        guard open.width > 20 else { return }
        if open.height < 60 {
            // a short screen (the closed iPhone Duo) leaves only a strip between the top bar and the card:
            // put the court in it rather than leave it under the card
            open.size.height = max(open.height, 1)
        } else {
            // already comfortably visible: leave the map alone
            // (with room for the sun ring around the court, about 100 pt across)
            let margin = min(90, open.width / 4, open.height / 4)
            if open.insetBy(dx: margin, dy: margin).contains(p) { return }
        }
        let target = CGPoint(x: open.midX, y: open.midY)
        let centre = CGPoint(x: map.bounds.midX + (p.x - target.x), y: map.bounds.midY + (p.y - target.y))
        map.setCenter(map.convert(centre, toCoordinateFrom: map), animated: true)
    }

    // MARK: - Club markers

    private func zoomFade(_ value: Double) -> NSExpression {
        NSExpression(forMLNInterpolating: .zoomLevelVariable, curveType: .linear, parameters: nil,
                     stops: NSExpression(forConstantValue: [Self.clubMarkerFullZoom: value, Self.clubMarkerGoneZoom: 0]))
    }

    private func installClubMarkers(_ style: MLNStyle) {
        let clubs = MLNShapeSource(identifier: "clubs", shape: nil, options: nil)
        style.addSource(clubs)
        clubSource = clubs
        let colour = NSExpression(
            forMLNMatchingKey: NSExpression(forKeyPath: "exposure"),
            in: [NSExpression(forConstantValue: Exposure.sun.rawValue): NSExpression(forConstantValue: StyleE.courtSun),
                 NSExpression(forConstantValue: Exposure.shade.rawValue): NSExpression(forConstantValue: StyleE.courtShade),
                 NSExpression(forConstantValue: Exposure.underRoof.rawValue): NSExpression(forConstantValue: StyleE.courtRoof)],
            default: NSExpression(forConstantValue: StyleE.courtNoSun))

        let pulse = MLNCircleStyleLayer(identifier: "clubs-pulse", source: clubs)
        pulse.circleColor = colour
        pulse.circleRadius = NSExpression(forConstantValue: 8)
        pulse.circleOpacity = zoomFade(0)
        pulse.circleStrokeColor = colour
        pulse.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
        pulse.circleStrokeOpacity = zoomFade(0)
        pulse.circlePitchAlignment = NSExpression(forConstantValue: "map")
        style.addLayer(pulse)
        pulseLayer = pulse

        let dot = MLNCircleStyleLayer(identifier: "clubs-dot", source: clubs)
        dot.circleColor = colour
        dot.circleRadius = NSExpression(forMLNInterpolating: .zoomLevelVariable, curveType: .linear, parameters: nil,
                                        stops: NSExpression(forConstantValue: [11: 5.5, 14: 8]))
        dot.circleStrokeColor = NSExpression(forConstantValue: StyleE.ink)
        dot.circleStrokeWidth = NSExpression(forConstantValue: 1.5)
        dot.circleOpacity = zoomFade(1)
        dot.circleStrokeOpacity = zoomFade(1)
        style.addLayer(dot)

        pulseTimer?.invalidate()
        pulseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickPulse() }
        }
    }

    /// One ring grows out of every club dot and fades, every 1.8 s. Idle when zoomed in or in the background.
    private func tickPulse() {
        guard let map = mapView, let pulse = pulseLayer, map.window != nil,
              map.window?.windowScene?.activationState == .foregroundActive,
              map.zoomLevel < Self.clubMarkerGoneZoom else { return }
        let period = 1.8
        let t = Date().timeIntervalSince(pulseStart).truncatingRemainder(dividingBy: period) / period
        let eased = 1 - pow(1 - t, 2)
        pulse.circleRadius = NSExpression(forConstantValue: 7 + 21 * eased)
        pulse.circleOpacity = zoomFade(0.22 * (1 - t))
        pulse.circleStrokeOpacity = zoomFade(0.9 * (1 - t))
    }

    /// One point per club with visible courts, coloured by its sunniest court.
    private func updateClubMarkers(states: [String: CourtSunState]) {
        var best: [String: Exposure] = [:]
        func rank(_ e: Exposure) -> Int {
            switch e { case .sun, .partly: 0; case .shade: 1; case .underRoof: 2; default: 3 }
        }
        for court in model.visibleCourts {
            guard let clubID = court.clubID else { continue }
            let e = states[court.id]?.exposure ?? .unknown
            if let old = best[clubID], rank(old) <= rank(e) { continue }
            best[clubID] = e
        }
        let points = model.clubs.compactMap { club -> MLNPointFeature? in
            guard let e = best[club.id] else { return nil }
            let f = MLNPointFeature()
            f.coordinate = CLLocationCoordinate2D(latitude: club.center.lat, longitude: club.center.lon)
            f.attributes = ["id": club.id, "exposure": (e == .partly ? .sun : e).rawValue]
            return f
        }
        clubSource?.shape = MLNShapeCollectionFeature(shapes: points)
    }

    // MARK: - Taps

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let map = mapView, gesture.state == .ended else { return }
        let p = gesture.location(in: map)
        let rect = CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)
        if map.zoomLevel < Self.clubMarkerGoneZoom - 0.5,
           let club = map.visibleFeatures(in: rect.insetBy(dx: -6, dy: -6), styleLayerIdentifiers: ["clubs-dot"]).first {
            map.setCenter(club.coordinate, zoomLevel: 16.5, animated: true)
            return
        }
        let hit = map.visibleFeatures(in: rect, styleLayerIdentifiers: ["courts-fill"]).first
        model.selectedCourtID = hit?.attribute(forKey: "id") as? String
    }

    // MARK: - Place labels

    /// Area names drawn by SwiftUI in Georgia italic, positioned from the basemap's place points.
    private var placeLabelsQueued = false

    /// Camera moves (some of them started from inside a SwiftUI update) ask for new labels; they are worked out
    /// on the next turn of the run loop, at most once a turn, so the model never changes in the middle of an update.
    func updatePlaceLabels() {
        guard !placeLabelsQueued else { return }
        placeLabelsQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.placeLabelsQueued = false
            self.computePlaceLabels()
        }
    }

    private func computePlaceLabels() {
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

        // court numbers, once the courts are big enough on screen to carry one
        var numbers: [CourtNumberLabel] = []
        if map.zoomLevel >= Self.courtNumberZoom {
            let b = map.visibleCoordinateBounds
            for court in model.visibleCourts {
                guard let number = court.number,
                      court.center.lat >= b.sw.latitude, court.center.lat <= b.ne.latitude,
                      court.center.lon >= b.sw.longitude, court.center.lon <= b.ne.longitude else { continue }
                let point = map.convert(CLLocationCoordinate2D(latitude: court.center.lat, longitude: court.center.lon),
                                        toPointTo: map)
                numbers.append(CourtNumberLabel(id: court.id, number: number, point: point))
            }
        }
        if numbers != model.courtNumberLabels { model.courtNumberLabels = numbers }
    }

    /// From here a court is about 16 points across, room for its number.
    nonisolated static let courtNumberZoom = 16.5
}

/// Court numbers in small white discs over the courts, below the place names.
struct CourtNumbersOverlay: View {
    let labels: [CourtNumberLabel]

    var body: some View {
        GeometryReader { _ in
            ForEach(labels) { label in
                Text(label.number)
                    .font(StyleE.serif(10, bold: true))
                    .monospacedDigit()
                    .foregroundStyle(Color(StyleE.ink))
                    .frame(minWidth: 15, minHeight: 15)
                    .padding(.horizontal, label.number.count > 1 ? 2 : 0)
                    .background(Capsule().fill(.white.opacity(0.92)))
                    .position(label.point)
            }
        }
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
