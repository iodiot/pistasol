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
    weak var mapView: MLNMapView? {
        didSet { if let mapView { pulse.attach(to: mapView); courtPulse.attach(to: mapView); sunRing.attach(to: mapView) } }
    }
    private var styleLoaded = false
    private var shadowSource: MLNShapeSource?
    private var crownSource: MLNShapeSource?
    private var courtSource: MLNShapeSource?
    private var courtShadeSource: MLNShapeSource?
    private var nightLayer: MLNBackgroundStyleLayer?
    private var courtFillLayer: MLNFillStyleLayer?

    private var clubSource: MLNShapeSource?
    /// The rings round the club dots.
    let pulse = ClubPulse()
    /// The waves round the court picked.
    private let courtPulse = CourtPulse()
    /// The sun's day round it.
    private let sunRing = SunRing()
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
    /// What the sky does through a day's hours.
    private func skyKey(_ day: ForecastDay?) -> String { (day?.hours ?? []).map { "\(Int($0.date.timeIntervalSince1970) / 3600)\($0.sky.rawValue)" }.joined() }
    /// What the map showed when it last came to rest.
    private var idleView: String?

    func modelDidChange() {
        pulse.paused = model.isBusy
        courtPulse.show(model.selectedCourt.map(ShadowFeatures.courtRing))
        showSunRing()
        guard styleLoaded else { return }
        // the forecast came, or another court's or day's is the one to go by: the clouds may hide the sun
        let key = "\(model.selectedCourtID ?? "")|\(skyKey(model.forecast))"
        if key != lastWeatherKey { lastWeatherKey = key; scheduleRefresh() }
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
        // the ring starts anew with the court, even the same one again, and waits for its day
        if lastSelection != model.selectedCourtID { profileKey = nil }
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
            idleView = nil
            lastDate = model.date
            lastSelection = model.selectedCourtID
            scheduleRefresh()
            updatePlaceLabels()
            if places.isEmpty { loadPlaces() }
        }
    }

    nonisolated func mapViewDidBecomeIdle(_ mapView: MLNMapView) {
        MainActor.assumeIsolated {
            guard let key = viewKey(), key != idleView else { return }
            idleView = key
            updatePlaceLabels()
            pulse.place()
            courtPulse.place()
            sunRing.place()
            // the map changed size (iPhone Duo folded or unfolded): frame the selected court again, and fit its ring
            keepSelectionVisible()
            showSunRing()
        }
    }

    /// What the map shows: where, how close, how turned and how big.
    private func viewKey() -> String? {
        guard let map = mapView else { return nil }
        let c = map.centerCoordinate
        return String(format: "%.6f,%.6f,%.3f,%.1f,%.0fx%.0f", c.latitude, c.longitude, map.zoomLevel, map.direction,
                      map.bounds.width, map.bounds.height)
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
        MainActor.assumeIsolated {
            updatePlaceLabels()
            pulse.place()
            courtPulse.place()
            sunRing.place()
        }
    }

    nonisolated func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
        MainActor.assumeIsolated {
            if let map = self.mapView {
                model.mapCentre = GeoPoint(lon: map.centerCoordinate.longitude, lat: map.centerCoordinate.latitude)
                model.mapZoom = map.zoomLevel
            }
            updatePlaceLabels()
            planPlacesAgainIfTurned()
            pulse.place()
            courtPulse.place()
            sunRing.place()
            scheduleRefresh()
        }
    }

    // MARK: - Layers

    private func installLayers(_ style: MLNStyle) {
        lastCourtKey = 0
        let shadows = MLNShapeSource(identifier: "shadows", shape: nil, options: nil)
        let courts = MLNShapeSource(identifier: "courts", shape: nil, options: nil)
        [shadows, courts].forEach(style.addSource)
        shadowSource = shadows
        courtSource = courts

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
        courtFill.fillColor = CourtLook.fill(noSun: StyleE.courtNoSun)
        courtFill.fillColorTransition = MLNTransition(duration: 0.35, delay: 0)
        style.addLayer(courtFill)
        courtFillLayer = courtFill

        // shade falling on the courts themselves, drawn over the court colour
        let courtShade = MLNShapeSource(identifier: "court-shade", shape: nil, options: nil)
        style.addSource(courtShade)
        courtShadeSource = courtShade
        let shadeFill = MLNFillStyleLayer(identifier: "court-shade-fill", source: courtShade)
        shadeFill.fillAntialiased = NSExpression(forConstantValue: true)
        shadeFill.fillColor = CourtLook.shade
        shadeFill.fillOutlineColor = shadeFill.fillColor
        style.addLayer(shadeFill)

        let courtLine = MLNLineStyleLayer(identifier: "courts-line", source: courts)
        courtLine.lineColor = NSExpression(forConstantValue: UIColor.white)
        courtLine.lineWidth = NSExpression(forConstantValue: 1)
        style.addLayer(courtLine)

        installClubMarkers(style)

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
        var isSunHidden = false
        var courtShade: [CourtLook.Shade] = []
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

        let isSunHidden = model.sky.hidesSun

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
            // under thick cloud no court is in the sun, and nothing throws a shadow
            if isSunHidden { for id in states.keys { states[id]?.hideSun() } }
            // shadows around the selected court, fading out towards the edge of its scene; with none selected and the
            // map close enough, around every court in view
            var shadows: [(ring: [GeoPoint], holes: [[GeoPoint]], fade: Double)] = []
            var courtShade: [CourtLook.Shade] = []
            var crowns: [(ring: [GeoPoint], fade: Double)] = []
            var diagram: CourtDiagram?
            // the shade on a court itself: the same smooth shapes the court diagram draws, of buildings, trees and the court's own walls
            func addCourtShade(_ court: Court) {
                if isSunHidden { return }
                let cs = (try? courtScenes.scene(for: court))?.scene ?? empty
                let cSun = sunPosition(at: date, lat: court.center.lat, lon: court.center.lon)
                let exposure = states[court.id]?.exposure.rawValue ?? Exposure.unknown.rawValue
                for shape in PistaSolKit.courtShade(court: court, scene: cs, shadowSet: cs.shadowSet(sun: cSun), sun: cSun) {
                    courtShade.append(CourtLook.Shade(ring: shape.outer.map(cs.projection.unproject),
                                                      holes: shape.holes.map { $0.map(cs.projection.unproject) }, exposure: exposure))
                }
            }
            if let selected {
                let selSun = sunPosition(at: date, lat: selected.center.lat, lon: selected.center.lon)
                let scene = (try? courtScenes.scene(for: selected))?.scene ?? empty
                let set = scene.shadowSet(sun: selSun)
                // the pieces of buildings and trees near the court (each building judged by its centre) become a
                // few smooth shapes: overlapping ovals and pieces merge into one outline with soft corners
                var near: [[LocalPoint]] = []
                for (piece, d) in zip(set.polygons, pieceDistances(set, scene: scene)) where d < Self.fadeEndM && !isSunHidden {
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
                if isSunHidden { diagram?.shade = [] }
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
                    if !isSunHidden { shadows = shade.shapes.map { ($0.outer, $0.holes, $0.fade) } }
                    crowns = shade.crowns
                    func offset(_ c: Court) -> Double { hypot((c.center.lon - centre.lon) * 0.75, c.center.lat - centre.lat) }
                    near.filter { wide.contains($0.center) }
                        .sorted { offset($0) < offset($1) }.prefix(Self.shadedCourtsMax).forEach(addCourtShade)
                }
            }
            return Snapshot(shadows: shadows, states: states, diagram: diagram, sunAltitudeDeg: sun.altitudeDeg,
                            isSunHidden: isSunHidden, courtShade: courtShade,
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

    /// Changes only when a visible court changes colour or the filters change.
    private func courtLayerKey(_ states: [String: CourtSunState]) -> Int {
        var h = Hasher()
        h.combine(model.outdoorOnly); h.combine(model.litOnly); h.combine(model.publicOnly)
        for court in model.visibleCourts { h.combine(states[court.id]?.exposure.rawValue) }
        return h.finalize()
    }

    private func apply(_ snapshot: Snapshot) {
        shadowSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.shadows.map { ShadowFeatures.polygon($0.ring, holes: $0.holes, attributes: ["fade": $0.fade]) })
        crownSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.crowns.map { ShadowFeatures.polygon($0.ring, attributes: ["fade": $0.fade]) })
        let courtKey = courtLayerKey(snapshot.states)
        if courtKey != lastCourtKey {
        lastCourtKey = courtKey
        let courtFeatures = model.visibleCourts.map { court -> MLNPolygonFeature in
            ShadowFeatures.polygon(ShadowFeatures.courtRing(court), attributes: [
                "id": court.id, "exposure": (snapshot.states[court.id]?.exposure ?? .unknown).rawValue])
        }
        courtSource?.shape = MLNShapeCollectionFeature(shapes: courtFeatures)
        updateClubMarkers(states: snapshot.states)
        }
        courtShadeSource?.shape = MLNShapeCollectionFeature(shapes: snapshot.courtShade.map {
            ShadowFeatures.polygon($0.ring, holes: $0.holes, attributes: ["exposure": $0.exposure])
        })
        sunRing.setExposure(model.selectedCourtID.flatMap { snapshot.states[$0]?.exposure })
        model.courtStates = snapshot.states
        model.selectedDiagram = snapshot.diagram
        // dusk deepens gradually from a low sun to the end of civil twilight; a day under thick cloud is a little dull
        let dark = max(0.35 * nightDarkness(altitudeDeg: snapshot.sunAltitudeDeg), snapshot.isSunHidden ? 0.14 : 0)
        nightLayer?.backgroundOpacity = NSExpression(forConstantValue: dark)
        courtFillLayer?.fillColor = CourtLook.fill(noSun: CourtLook.noSun(altitudeDeg: snapshot.sunAltitudeDeg))
        updateSelectedProfile()
    }

    /// Day profile for the selected court, recomputed when the selection or the day changes.
    private var profileKey: String?
    private func updateSelectedProfile() {
        guard let court = model.selectedCourt else {
            model.selectedProfile = nil; model.selectedDay = []; model.selectedTimes = SunTimes(); model.nextDayProfile = nil; profileKey = nil; return
        }
        let day = localDayRange(containing: model.date, timeZone: model.timeZone).start
        let dayAfter = localDayRange(containing: day.addingTimeInterval(36 * 3600), timeZone: model.timeZone).start
        let forecast = model.forecast
        let key = "\(court.id)|\(day.timeIntervalSince1970)|\(skyKey(forecast))"
        guard key != profileKey else { return }
        profileKey = key
        let courtScenes = model.courtScenes, timeZone = model.timeZone
        Task.detached(priority: .utility) {
            let scene = (try? courtScenes.scene(for: court))?.scene ?? ShadowScene(buildings: [], trees: [], origin: court.center)
            let profile = underSky(dayProfile(court: court, scene: scene, day: day, timeZone: timeZone), forecast)
            let bands = sunRingBands(profile: profile, at: court.center)
            let times = sunTimes(on: day, lat: court.center.lat, lon: court.center.lon, timeZone: timeZone)
            await MainActor.run { [weak self] in
                guard let self, self.profileKey == key else { return }
                self.model.selectedProfile = profile
                self.model.selectedDay = bands
                self.model.selectedTimes = times
                self.sunRing.setDay(bands, for: court.id)
            }
            // tomorrow's clouds are added where it is shown: its forecast comes later
            let nextProfile = dayProfile(court: court, scene: scene, day: dayAfter, timeZone: timeZone)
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

    /// The part of the map in sight: under the top bar (one or two rows), and beside a side panel on wide screens or
    /// above a bottom card otherwise.
    private func openMap(_ map: MLNMapView) -> CGRect {
        let panel = model.panelFrame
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
        return open
    }

    /// The ring for the court picked and the moment shown, as big as the map in sight has room for now.
    private func showSunRing() {
        if let mapView { sunRing.stage = openMap(mapView) }
        sunRing.show(model.selectedCourt, at: model.date, sky: model.sky, timeZone: model.timeZone, radius: ringRadius)
    }

    /// What the sun on the ring takes outside its radius.
    private static let ringEdge: CGFloat = 22

    /// As big as there is room for, and no bigger than it looks good.
    private var ringRadius: CGFloat {
        guard let map = mapView else { return 120 }
        let open = openMap(map)
        return min(max(min(open.width, open.height) / 2 - Self.ringEdge, 58), 124)
    }

    private func frameSelectedCourt() {
        guard let map = mapView, let court = model.selectedCourt else { return }
        let coordinate = CLLocationCoordinate2D(latitude: court.center.lat, longitude: court.center.lon)
        let p = map.convert(coordinate, toPointTo: map)
        var open = openMap(map)
        guard open.width > 20 else { return }
        if open.height < 60 {
            // a short screen (the closed iPhone Duo) leaves only a strip between the top bar and the card:
            // put the court in it rather than leave it under the card
            open.size.height = max(open.height, 1)
        } else {
            // already comfortably visible: leave the map alone
            // (with room for the sun's ring round the court)
            let room = ringRadius + Self.ringEdge
            if open.insetBy(dx: min(room, open.width / 2 - 6), dy: min(room, open.height / 2 - 6)).contains(p) { return }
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

        let dot = MLNCircleStyleLayer(identifier: "clubs-dot", source: clubs)
        dot.circleColor = colour
        dot.circleRadius = NSExpression(forMLNInterpolating: .zoomLevelVariable, curveType: .linear, parameters: nil,
                                        stops: NSExpression(forConstantValue: [11: 5.5, 14: 8]))
        dot.circleStrokeColor = NSExpression(forConstantValue: StyleE.ink)
        dot.circleStrokeWidth = NSExpression(forConstantValue: 1.5)
        dot.circleOpacity = zoomFade(1)
        dot.circleStrokeOpacity = zoomFade(1)
        style.addLayer(dot)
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
        pulse.show(model.clubs.compactMap { club in
            guard let e = best[club.id] else { return nil }
            let colour = switch e {
            case .sun, .partly: StyleE.courtSun
            case .shade: StyleE.courtShade
            case .underRoof: StyleE.courtRoof
            default: StyleE.courtNoSun
            }
            return ClubPulse.Club(id: club.id, at: CLLocationCoordinate2D(latitude: club.center.lat, longitude: club.center.lon),
                                  colour: colour)
        })
    }

    // MARK: - Taps

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let map = mapView, gesture.state == .ended else { return }
        let p = gesture.location(in: map)
        let zoom = map.zoomLevel
        // the dots stand for the courts until those are big enough to touch
        if zoom < Self.clubMarkerGoneZoom - 0.5, openClub(at: p, on: map) { return }
        let court = court(at: p, on: map)
        if court == nil, zoom < Self.clubMarkerGoneZoom, openClub(at: p, on: map) { return }
        if let court, court.id != model.selectedCourtID { Haptics.tick(firm: false) }
        model.selectedCourtID = court?.id
    }

    private func openClub(at p: CGPoint, on map: MLNMapView) -> Bool {
        let around = CGRect(x: p.x - 20, y: p.y - 20, width: 40, height: 40)
        guard let club = map.visibleFeatures(in: around, styleLayerIdentifiers: ["clubs-dot"]).first else { return false }
        map.setCenter(club.coordinate, zoomLevel: 16.5, animated: true)
        return true
    }

    /// The court under a finger, or the nearest one to it: worked out from the courts themselves, as a court is
    /// often smaller than a fingertip and its neighbour only points away.
    private func court(at p: CGPoint, on map: MLNMapView) -> Court? {
        let b = map.visibleCoordinateBounds
        let near = model.visibleCourts.filter {
            $0.center.lat >= b.sw.latitude && $0.center.lat <= b.ne.latitude && $0.center.lon >= b.sw.longitude && $0.center.lon <= b.ne.longitude
        }
        let outlines = near.map { court in
            ShadowFeatures.courtRing(court).map { corner in
                let at = map.convert(CLLocationCoordinate2D(latitude: corner.lat, longitude: corner.lon), toPointTo: map)
                return LocalPoint(x: at.x, y: at.y)
            }
        }
        return CourtPick.hit(at: LocalPoint(x: p.x, y: p.y), in: outlines, reach: 20).map { near[$0] }
    }

    // MARK: - Labels on the map

    /// Area names in Georgia italic and court numbers in small white discs. They are views MapLibre itself keeps at
    /// their points, moved in the same frame it draws the map in, so they never trail it; here they are only found:
    /// what to show, and where.
    private var placeLabelsQueued = false
    private var placeMarks: [String: MapLabel] = [:]
    private var numberMarks: [String: MapLabel] = [:]
    /// The city's named areas, the size of each name on the screen, and the zoom from which it shows. The choice is
    /// made once for the whole city, so that moving the map never swaps one name for another.
    private var places: [PlacePoint] = []
    private var placeBoxes: [LabelPlan.Label] = []
    private var placeZooms: [Double] = []
    /// The direction of the map the choice was made for: turned, names that stood clear may meet.
    private var placesTurned = 0.0
    private nonisolated static let placeAir = 18.0

    private func loadPlaces() {
        let file = model.packDirectory.appending(path: "basemap.pmtiles")
        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { () -> ([PlacePoint], [LabelPlan.Label], [Double])? in
                do {
                    let places = try PlacePoint.all(inTiles: file)
                    let boxes = places.map { place in
                        let size = MapLabelView.placeSize(place.name)
                        return LabelPlan.Label(at: place.at, width: size.width, height: size.height)
                    }
                    return (places, boxes, LabelPlan.minZooms(boxes, air: Self.placeAir))
                } catch {
                    Logger(subsystem: "io.github.iodiot.pistasol", category: "map").error("No area names: \(error)")
                    return nil
                }
            }.value
            guard let self, let loaded else { return }
            (places, placeBoxes, placeZooms) = loaded
            planPlacesAgainIfTurned()
            updatePlaceLabels()
        }
    }

    private func planPlacesAgainIfTurned() {
        guard let map = mapView, !places.isEmpty else { return }
        let turn = map.direction
        guard abs((turn - placesTurned).remainder(dividingBy: 360)) > 8 else { return }
        placesTurned = turn
        let boxes = placeBoxes
        Task { [weak self] in
            let zooms = await Task.detached(priority: .userInitiated) { LabelPlan.minZooms(boxes, air: Self.placeAir, turned: turn) }.value
            guard let self, placesTurned == turn else { return }   // turned further since
            placeZooms = zooms
            updatePlaceLabels()
        }
    }

    /// Camera moves (some of them started from inside a SwiftUI update) ask for new labels; they are worked out
    /// on the next turn of the run loop, at most once a turn.
    func updatePlaceLabels() {
        guard !placeLabelsQueued else { return }
        placeLabelsQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.placeLabelsQueued = false
            self.findLabels()
        }
    }

    private func findLabels() {
        guard styleLoaded, let map = mapView else { return }
        let zoom = map.zoomLevel
        let b = map.visibleCoordinateBounds
        // half a screen further than the screen: a name is there before it comes into sight
        let dLat = (b.ne.latitude - b.sw.latitude) * 0.5, dLon = (b.ne.longitude - b.sw.longitude) * 0.5
        var names: [String: (String, CLLocationCoordinate2D)] = [:]
        for (i, place) in places.enumerated() where placeZooms[i] <= zoom + 0.1 {
            guard place.at.lat >= b.sw.latitude - dLat, place.at.lat <= b.ne.latitude + dLat,
                  place.at.lon >= b.sw.longitude - dLon, place.at.lon <= b.ne.longitude + dLon else { continue }
            // towns next to each other share names ("Centre"), so a name alone does not tell them apart
            let key = "\(place.name)|\(place.at.lon)|\(place.at.lat)"
            // a name on the map stays a little longer than it took to come: none blinks at the edge of its zoom
            guard placeZooms[i] <= zoom || placeMarks[key] != nil else { continue }
            names[key] = (place.name, CLLocationCoordinate2D(latitude: place.at.lat, longitude: place.at.lon))
        }
        // court numbers, once the courts are big enough on screen to carry one
        var numbers: [String: (String, CLLocationCoordinate2D)] = [:]
        if zoom >= Self.courtNumberZoom {
            for court in model.visibleCourts {
                guard let number = court.number,
                      court.center.lat >= b.sw.latitude - dLat, court.center.lat <= b.ne.latitude + dLat,
                      court.center.lon >= b.sw.longitude - dLon, court.center.lon <= b.ne.longitude + dLon else { continue }
                numbers[court.id] = (number, CLLocationCoordinate2D(latitude: court.center.lat, longitude: court.center.lon))
            }
        }
        sync(&placeMarks, to: names, kind: .place, on: map)
        sync(&numberMarks, to: numbers, kind: .number, on: map)
    }

    /// Adds the labels that are new and takes away the ones that went, leaving the rest where they are.
    private func sync(_ marks: inout [String: MapLabel], to wanted: [String: (text: String, at: CLLocationCoordinate2D)],
                      kind: MapLabel.Kind, on map: MLNMapView) {
        let gone = marks.keys.filter { wanted[$0] == nil }
        if !gone.isEmpty { map.removeAnnotations(gone.compactMap { marks.removeValue(forKey: $0) }) }
        var added: [MapLabel] = []
        for (key, new) in wanted where marks[key] == nil {
            let mark = MapLabel(kind: kind, text: new.text)
            mark.coordinate = new.at
            marks[key] = mark
            added.append(mark)
        }
        if !added.isEmpty { map.addAnnotations(added) }
    }

    nonisolated func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
        if annotation is MLNUserLocation {
            nonisolated(unsafe) var dot: MLNAnnotationView?
            MainActor.assumeIsolated { dot = UserDot(reuseIdentifier: "you") }
            return dot
        }
        guard let mark = annotation as? MapLabel else { return nil }
        let kind = mark.kind, text = mark.text
        nonisolated(unsafe) var view: MLNAnnotationView?
        MainActor.assumeIsolated {
            let id = kind == .place ? "place" : "number"
            let label = self.mapView?.dequeueReusableAnnotationView(withIdentifier: id) as? MapLabelView
                ?? MapLabelView(kind: kind, reuseIdentifier: id)
            label.show(text)
            view = label
        }
        return view
    }

    /// From here a court is about 16 points across, room for its number.
    nonisolated static let courtNumberZoom = 16.5
}

/// A name or a number placed on the map.
final class MapLabel: MLNPointAnnotation {
    /// `changed` is a number on the page of corrections, for a court something was said about.
    enum Kind { case place, number, changed }
    let kind: Kind
    let text: String

    init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// How a label looks: an area's name in spaced Georgia italic capitals with a halo of the land's colour, or a court's
/// number in a small white disc. It takes no touches: a tap goes on to the court under it.
final class MapLabelView: MLNAnnotationView {
    private let label = UILabel()
    private let kind: MapLabel.Kind

    init(kind: MapLabel.Kind, reuseIdentifier: String) {
        self.kind = kind
        super.init(reuseIdentifier: reuseIdentifier)
        isEnabled = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        scalesWithViewingDistance = false
        label.textAlignment = .center
        addSubview(label)
        if kind != .place {
            label.backgroundColor = kind == .changed ? StyleE.ink : UIColor.white.withAlphaComponent(0.92)
            label.layer.masksToBounds = true
        } else {
            layer.shadowColor = StyleE.land.cgColor
            layer.shadowOpacity = 1
            layer.shadowRadius = 2
            layer.shadowOffset = .zero
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private nonisolated static func placeText(_ name: String) -> NSAttributedString {
        NSAttributedString(string: name.uppercased(), attributes: [
            .font: UIFont(name: "Georgia-Italic", size: 10) ?? .italicSystemFont(ofSize: 10),
            .kern: 2,
            .foregroundColor: UIColor(red: 0.48, green: 0.29, blue: 0.2, alpha: 1)])
    }

    /// How much room an area's name takes on the map, for keeping names apart.
    nonisolated static func placeSize(_ name: String) -> CGSize {
        let r = placeText(name).boundingRect(with: CGSize(width: 1000, height: 100), options: .usesLineFragmentOrigin, context: nil)
        return CGSize(width: ceil(r.width), height: ceil(r.height))
    }

    func show(_ text: String) {
        switch kind {
        case .place:
            label.attributedText = Self.placeText(text)
            label.sizeToFit()
        case .number, .changed:
            label.attributedText = NSAttributedString(string: text, attributes: [
                .font: UIFont(name: "Georgia-Bold", size: 10) ?? .boldSystemFont(ofSize: 10),
                .foregroundColor: kind == .changed ? StyleE.sheet : StyleE.ink])
            label.sizeToFit()
            let height: CGFloat = 15
            label.frame.size = CGSize(width: max(height, label.frame.width + (text.count > 1 ? 4 : 0)), height: height)
            label.layer.cornerRadius = height / 2
        }
        frame.size = label.frame.size
        label.frame.origin = .zero
    }
}
