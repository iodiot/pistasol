import MapLibre
import PistaSolKit
import SwiftUI

/// What is wrong about a club and its courts: the person corrects it, as many courts as they like, and sends it.
struct FixSheet: View {
    let model: AppModel
    /// The court the page was opened from.
    let opened: Court
    /// All the club's courts.
    private let courts: [String: Court]
    @State private var all: ClubFix
    /// For each court, what was sent last and under which name: a second try is known from a changed correction.
    @State private var tried: [String: (id: String, summary: String)] = [:]
    @State private var sending = false
    @State private var sent = false
    @State private var canSend = true
    @State private var isTyping = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var trouble: FixTrouble?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(model: AppModel, court: Court) {
        self.model = model
        opened = court
        let onSite = model.amenities(for: court).filter { $0.source == "override" }.map(\.kind)
        var all = ClubFix(opened: court, among: model.courts, club: model.club(for: court), onSite: Set(onSite))
        let ids = Set(all.courts.map(\.courtID))
        courts = Dictionary(model.courts.filter { ids.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            .merging([court.id: court]) { a, _ in a }
        if let unsent = model.unsentFix, Set(unsent.fix.courts.map(\.courtID)) == ids {
            all = unsent.fix
            all.pick(court.id)
            _tried = State(initialValue: unsent.tried)
        }
        _all = State(initialValue: all)
    }

    private var fix: CourtFix { all.court }

    var body: some View {
        NavigationStack {
            VStack(spacing: all.courts.count > 1 ? -22 : 0) {
                // it stays over the list: the courts are gone through one after another, with the keyboard up
                if all.courts.count > 1 {
                    ClubCourtsMap(model: model, marks: all.courts.map(mark), picked: fix.courtID) { all.pick($0) }
                        .frame(height: 250)
                        .disabled(sending)
                        .accessibilityElement()
                        .accessibilityLabel("The court")
                        .accessibilityValue(fix.number.isEmpty ? Text("Not known") : Text(verbatim: fix.number))
                        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
                }
                page
            }
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .overlay { if sent { thanks } }
            .sensoryFeedback(.success, trigger: sent)
            .navigationTitle("Fix a mistake")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        if sending {
                            ProgressView()
                        } else {
                            Button("Send", systemImage: "paperplane.fill") { send() }.tint(Color(StyleE.ink)).disabled(!all.isWorthSending || !canSend)
                        }
                    }
                }
            }
        }
        .presentationBackground(Color(StyleE.sheet))
        .preferredColorScheme(.light)
        .interactiveDismissDisabled(sending)
        // told before anything is filled in; and seen anew on the way back from Settings
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let can = await FixBox.canSend()
            withAnimation { canSend = can }
        }
        .alert("Not sent", isPresented: Binding(get: { trouble != nil }, set: { if !$0 { trouble = nil } }), presenting: trouble) { _ in
            Button("Try again") { send() }
            Button("Close", role: .cancel) {}
        } message: {
            switch $0 {
            case .signedOut: Text("To send it, sign in to iCloud in Settings.")
            case .offline: Text("Check the connection and try again.")
            case .other: Text("Something went wrong. Try again later.")
            }
        }
    }

    private var page: some View {
        ScrollViewReader { list in
            List {
                if !canSend { signedOut }
                Section {
                    Toggle("There is no court here", isOn: $all.court.notThere).id("court")
                    if !fix.notThere { courtRows }
                } header: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The court")
                        if all.courts.count > 1 {
                            Text("Tap another court on the map to fix it too. They are all sent together.")
                                .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                        }
                    }
                }
                Section("At the club") {
                    ForEach(CourtFix.onSiteKinds, id: \.self) { kind in
                        if let style = AmenityStyle.all[kind] {
                            AnswerRow(answer: onSite(kind)) {
                                Label { Text(kind == "cafe_on_site" ? "Café or restaurant" : LocalizedStringKey(style.name)) } icon: { Image(systemName: style.icon) }
                            }
                        }
                    }
                }
                Section("The club") {
                    longField("Name", $all.club.name)
                    longField("Website", $all.club.website).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    hoursRow
                    field(String(localized: "Phone", bundle: .app), $all.club.phone, .phonePad)
                    field(String(localized: "Courts in all", bundle: .app), $all.club.courtsTotal, .numberPad)
                }
                Section {
                    TextField("What else is wrong?", text: $all.club.comment, axis: .vertical).lineLimit(3...8)
                } header: {
                    Text("Anything else")
                } footer: {
                    Text("Your corrections go straight to Pista Sol, without your name or email.")
                        .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            .disabled(sending)
            .font(StyleE.serif(15))
            .tint(Color(StyleE.ink))
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background { CardShape() }
            .contentMargins(.top, all.courts.count > 1 ? 16 : nil, for: .scrollContent)
            .clipShape(RoundTop())
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
            .onChange(of: fix.courtID) {
                // while the numbers are typed in one after another, the number is what must stay over the keyboard
                withAnimation { if isTyping, !fix.notThere { list.scrollTo("number", anchor: .bottom) } else { list.scrollTo("court", anchor: .center) } }
            }
        }
    }

    /// A court as it is on the map now, after what was said about it.
    private func mark(_ fix: CourtFix) -> ClubCourtsMap.Mark {
        var court = courts[fix.courtID] ?? opened
        if fix.changes.contains(where: { ["bearing_deg", "lon", "lat"].contains($0.field) }) {
            court.polygon = nil
            court.center = fix.center
            court.bearingDeg = fix.bearingDeg
        }
        let number = fix.number.trimmingCharacters(in: .whitespaces)
        return ClubCourtsMap.Mark(id: fix.courtID, ring: ShadowFeatures.courtRing(court), center: court.center, label: number.isEmpty ? "?" : number,
                                  isChanged: fix.isCourtChanged, isGone: fix.notThere)
    }

    /// The next court in the order of their numbers, for who does not see the map.
    private func step(_ by: Int) {
        guard let i = all.courts.firstIndex(where: { $0.courtID == fix.courtID }), all.courts.indices.contains(i + by) else { return }
        all.pick(all.courts[i + by].courtID)
    }

    @ViewBuilder private var courtRows: some View {
        field(String(localized: "Number", bundle: .app), $all.court.number, .numberPad).id("number")
        NavigationLink {
            CourtPlacePage(model: model, court: courts[fix.courtID] ?? opened, fix: $all.court)
        } label: {
            LabeledContent("Direction and place") {
                if let b = fix.bearingDeg { Text(verbatim: "\(Int(b.rounded()))° \(compassName(b))") }
            }
        }
        LabeledContent("Roof") {
            MenuValue(text: placeName(fix.place)) {
                Picker("Roof", selection: $all.court.place) {
                    ForEach(CourtFix.Place.allCases, id: \.self) { Text(placeName($0)).tag($0) }
                }
            }
        }
        AnswerRow(answer: $all.court.lit) { Text("Lights") }
        Toggle("Private, for residents", isOn: $all.court.isPrivate)
    }

    private func placeName(_ p: CourtFix.Place) -> LocalizedStringKey {
        switch p {
        case .openAir: "Open air"
        case .underRoof: "Under a roof"
        case .inHall: "In a hall"
        }
    }

    private func onSite(_ kind: String) -> Binding<Bool?> {
        Binding(get: { all.club.onSite[kind] }, set: { all.club.onSite[kind] = $0 })
    }

    /// The field takes the whole row after its title, to be easy to hit.
    private func field(_ title: String, _ text: Binding<String>, _ keyboard: UIKeyboardType) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: title).accessibilityHidden(true)
            ShortField(title: title, text: text, keyboard: keyboard, staysAtEnd: keyboard == .numberPad)
                .padding(.vertical, -5)   // as tall as a finger needs, in a row as tall as the others
        }
    }

    /// For what may take more than a line: the whole width, under its title.
    private func longField(_ title: LocalizedStringKey, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText)).accessibilityHidden(true)
            TextField("Not known", text: text, axis: .vertical).foregroundStyle(Color(StyleE.ink)).accessibilityLabel(title)
                // it grows with the text; Return is done, not a new line
                .onChange(of: text.wrappedValue) { _, new in
                    if new.contains(where: \.isNewline) { text.wrappedValue = new.filter { !$0.isNewline } }
                }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var hoursRow: some View {
        let start = model.club(for: opened)?.openingHours ?? ""
        if let page = HoursPage(start: start, hours: $all.club.openingHours) {
            NavigationLink { page } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Opening hours").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    if let rows = openingHoursRows(all.club.openingHours, words: hoursWords(locale), on: model.date, timeZone: model.timeZone) {
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                            ForEach(rows.indices, id: \.self) { i in
                                GridRow(alignment: .firstTextBaseline) {
                                    Text(rows[i].days ?? String(localized: "Every day", bundle: .app)).foregroundStyle(Color(StyleE.sheetText))
                                    Text(rows[i].times).monospacedDigit().foregroundStyle(Color(StyleE.ink))
                                }
                            }
                        }
                    } else {
                        Text("Not known").foregroundStyle(Color(StyleE.secondaryText))
                    }
                }
                .padding(.vertical, 2)
            }
        } else {
            longField("Opening hours", $all.club.openingHours)
        }
    }

    // MARK: - Sending

    private func report(_ fix: CourtFix) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?", build = info?["CFBundleVersion"] as? String ?? "?"
        let manifest = model.pack.manifest
        return fix.report(city: manifest.city, pack: manifest.version, app: "\(version) (\(build))",
                          system: UIDevice.current.systemVersion, device: FixBox.device,
                          language: AppLanguage.current.locale.language.languageCode?.identifier ?? "en")
    }

    private func send() {
        sending = true
        let letters = all.letters.map { fix in
            let comment = fix.comment.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = [comment, fix.summary].filter { !$0.isEmpty }.joined(separator: "\n")
            // a try that seemed to fail may have arrived: the same again is one record, but what was changed since is another
            let id = tried[fix.courtID].flatMap { $0.summary == summary ? $0.id : nil } ?? UUID().uuidString
            tried[fix.courtID] = (id, summary)
            return FixBox.Letter(id: id, report: report(fix), summary: summary, city: model.pack.manifest.city, court: fix.courtID)
        }
        Task {
            do {
                try await FixBox.send(letters)
                thank()
            } catch {
                if let why = FixTrouble(error) {
                    // "Try again" may fail at once, with its alert still on the way out: another would not come up
                    try? await Task.sleep(for: .seconds(0.7))
                    model.unsentFix = (all, tried)
                    trouble = why
                } else {
                    thank()
                }
            }
            sending = false
        }
    }

    private var signedOut: some View {
        Section {
            Label {
                Text("To send corrections, sign in to iCloud in Settings.")
            } icon: {
                Image(systemName: "exclamationmark.icloud.fill").foregroundStyle(Color(StyleE.accent))
            }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
    }

    private var thanks: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(Color(StyleE.ink))
            Text("Thank you!").font(StyleE.serif(24, bold: true)).foregroundStyle(Color(StyleE.sheetText))
            Text("We will check your correction and put the map right.")
                .font(StyleE.serif(15)).foregroundStyle(Color(StyleE.secondaryText)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(StyleE.sheet).ignoresSafeArea())
        .accessibilityElement(children: .combine)
    }

    private func thank() {
        model.unsentFix = nil
        withAnimation { sent = true }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            dismiss()
        }
    }
}

/// Round at the top as a card is, and going on past the bottom, where the list runs under the home indicator.
private struct RoundTop: Shape {
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + 200))
    }
}

/// A value that opens a menu of its own, in the app's font (the list's own picker keeps to the system's).
private struct MenuValue<Choices: View>: View {
    let text: LocalizedStringKey
    @ViewBuilder let choices: Choices

    var body: some View {
        Menu { choices } label: {
            HStack(spacing: 5) {
                Text(text).font(StyleE.serif(15))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Color(StyleE.ink))
        }
    }
}

/// Yes, no, or nobody knows.
private struct AnswerRow<Title: View>: View {
    @Binding var answer: Bool?
    @ViewBuilder let title: Title

    var body: some View {
        LabeledContent {
            MenuValue(text: name(answer)) {
                Picker(selection: $answer) {
                    ForEach([true, false, nil] as [Bool?], id: \.self) { Text(name($0)).tag($0) }
                } label: { title }
            }
        } label: { title }
    }

    private func name(_ a: Bool?) -> LocalizedStringKey {
        switch a {
        case true?: "Yes"
        case false?: "No"
        case nil: "Not known"
        }
    }
}

/// The court in the middle of a map: the map moves under it, and a handle, or the buttons below, turn it.
private struct CourtPlacePage: View {
    let model: AppModel
    /// As the app has it.
    let court: Court
    @Binding var fix: CourtFix
    /// Where the handle points; the court's bearing is this, half a turn being no turn at all.
    @State private var turn: Double
    @State private var turning = false
    @State private var zoom = PlaceMap.startZoom
    @State private var resets = 0

    init(model: AppModel, court: Court, fix: Binding<CourtFix>) {
        self.model = model
        self.court = court
        _fix = fix
        _turn = State(initialValue: fix.wrappedValue.bearingDeg ?? 0)
    }

    var body: some View {
        VStack(spacing: -22) {
            GeometryReader { geo in
                ZStack {
                    PlaceMap(model: model, start: fix.center, home: court.center, resets: resets,
                             moved: { fix.center = $0 }, zoomed: { zoom = $0 })
                    courtAndHandle(CGPoint(x: geo.size.width / 2, y: geo.size.height / 2))
                }
                .coordinateSpace(.named("map"))
            }
            panel
        }
        // the iPhone Duo's vertical bar stands over the map and ends above the panel
        .ignoresSafeArea(.container, edges: .horizontal)
        .background(Color(StyleE.sheet).ignoresSafeArea())
        .navigationTitle("Direction and place")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - The court

    /// Metres to a point of the map.
    private var metres: Double { 78_271.517 * cos(fix.center.lat * .pi / 180) / pow(2, zoom) }

    private func courtAndHandle(_ middle: CGPoint) -> some View {
        let w = (court.widthM.map { $0 < 8 ? $0 : 10 } ?? 10) / metres, h = 20 / metres   // a single court is narrower
        let a = turn * .pi / 180, reach = h / 2 + 46
        let knob = CGPoint(x: middle.x + sin(a) * reach, y: middle.y - cos(a) * reach)
        let home = LocalProjection(origin: fix.center).project(court.center)
        return ZStack {
            // where the app has it now
            Rectangle().stroke(Color(StyleE.ink).opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: w, height: h)
                .rotationEffect(.degrees(court.bearingDeg ?? 0))
                .position(x: middle.x + home.x / metres, y: middle.y - home.y / metres)
                .opacity(isChanged ? 1 : 0)
            Path { p in p.move(to: middle); p.addLine(to: knob) }
                .stroke(Color(StyleE.ink), lineWidth: 2.5)
            Rectangle().fill(Color(StyleE.courtShade).opacity(0.9))
                .overlay {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                        for y in [h * 0.15, h * 0.85] { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)) }
                        p.move(to: CGPoint(x: w / 2, y: h * 0.15)); p.addLine(to: CGPoint(x: w / 2, y: h * 0.85))
                    }
                    .stroke(.white, lineWidth: 1.5)
                }
                .overlay(Rectangle().stroke(Color(StyleE.ink), lineWidth: 2.5))
                .frame(width: w, height: h)
                .rotationEffect(.degrees(turn))
                .position(middle)
        }
        .allowsHitTesting(false)
        .overlay {
            Circle().fill(Color(turning ? StyleE.courtSun : StyleE.sheet)).overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 2.5))
                .overlay(Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(StyleE.ink)))
                .frame(width: 44, height: 44)
                .contentShape(Circle().inset(by: -14))
                .position(knob)
                .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("map"))
                    .onChanged { g in
                        if !turning { turning = true; Haptics.prepare() }
                        let d = atan2(g.location.x - middle.x, middle.y - g.location.y) * 180 / .pi
                        face(d, every: 5)
                    }
                    .onEnded { _ in turning = false })
                .accessibilityHidden(true)   // the buttons below turn it too
        }
    }

    /// Turns the court to a whole degree; the hand feels each step of so many, and more firmly the quarters of the
    /// compass, their halves, and the way the app had it.
    private func face(_ degrees: Double, every step: Int) {
        let new = (Int(degrees.rounded()) % 360 + 360) % 360, old = Int(turn.rounded())
        guard new != old else { return }
        turn = Double(new)
        fix.bearingDeg = Double(new % 180)
        let home = court.bearingDeg.map { Int($0.rounded()) % 180 }
        if new % 45 == 0 || new % 180 == home {
            Haptics.tick(firm: true)
        } else if new / step != old / step {
            Haptics.tick(firm: false)
        }
    }

    private var isChanged: Bool {
        fix.changes.contains { ["bearing_deg", "lon", "lat"].contains($0.field) }
    }

    private func reset() {
        Haptics.snap()
        fix.bearingDeg = court.bearingDeg
        fix.center = court.center
        withAnimation(.snappy) { turn = court.bearingDeg ?? 0 }
        resets += 1
    }

    // MARK: - The panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Move the map to put the court in its place. Turn it by the round handle or with the buttons.")
                .font(StyleE.serif(14)).foregroundStyle(Color(StyleE.secondaryText)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                stepButton("minus", "Turn left", -1)
                Text(verbatim: fix.bearingDeg.map { "\(Int($0.rounded()))° \(compassName($0))" } ?? "–")
                    .font(StyleE.serif(20, bold: true)).monospacedDigit().lineLimit(1).frame(minWidth: 96)
                stepButton("plus", "Turn right", 1)
                Spacer(minLength: 0)
                Button { reset() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise").font(StyleE.serif(15, bold: true)).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(Capsule().fill(Color(StyleE.land)))
                }
                .disabled(!isChanged).opacity(isChanged ? 1 : 0.4)
            }
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CardShape() }
    }

    private func stepButton(_ icon: String, _ name: LocalizedStringKey, _ by: Double) -> some View {
        Button { face(turn + by, every: 1) } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .bold))
                .frame(width: 44, height: 44).background(Circle().fill(Color(StyleE.land)))
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(name)
    }
}

/// The map under the court being placed, north up.
private struct PlaceMap: UIViewRepresentable {
    static let startZoom = 18.8

    let model: AppModel
    let start: GeoPoint
    /// Where it goes back to when `resets` counts up.
    let home: GeoPoint
    let resets: Int
    let moved: (GeoPoint) -> Void
    let zoomed: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: StyleLoader.styleURL(packDirectory: model.packDirectory, version: model.pack.manifest.version))
        map.delegate = context.coordinator
        map.automaticallyAdjustsContentInset = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.anchorRotateOrZoomGesturesToCenterCoordinate = true
        map.attributionButton.isHidden = true
        map.logoView.isHidden = true
        map.minimumZoomLevel = 16.5
        map.maximumZoomLevel = 20
        map.setCenter(CLLocationCoordinate2D(latitude: start.lat, longitude: start.lon), zoomLevel: Self.startZoom, animated: false)
        context.coordinator.resets = resets
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        let c = context.coordinator
        c.moved = moved
        c.zoomed = zoomed
        if c.resets != resets {
            c.resets = resets
            c.byHand = false
            map.setCenter(CLLocationCoordinate2D(latitude: home.lat, longitude: home.lon), zoomLevel: Self.startZoom, animated: true)
        }
    }

    @MainActor final class Coordinator: NSObject, MLNMapViewDelegate {
        var resets = 0
        var byHand = false
        var moved: (GeoPoint) -> Void = { _ in }
        var zoomed: (Double) -> Void = { _ in }

        nonisolated func mapView(_ map: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            MainActor.assumeIsolated { byHand = reason.contains(.gesturePan) || reason.contains(.gesturePinch) }
        }

        nonisolated func mapView(_ map: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
            MainActor.assumeIsolated { look(map, reason) }
        }

        nonisolated func mapView(_ map: MLNMapView, regionDidChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            MainActor.assumeIsolated { look(map, reason) }
        }

        private func look(_ map: MLNMapView, _ reason: MLNCameraChangeReason) {
            zoomed(map.zoomLevel)
            // the map moving by itself, back to where it was, does not move the court
            guard reason.contains(.gesturePan) || reason.contains(.gesturePinch) || byHand else { return }
            moved(GeoPoint(lon: map.centerCoordinate.longitude, lat: map.centerCoordinate.latitude))
        }
    }
}

extension View {
    /// The corrections over the whole screen, like Settings: a sheet on the closed iPhone Duo stands off its edges.
    func fixCover(isPresented: Binding<Bool>, model: AppModel) -> some View {
        fullScreenCover(isPresented: isPresented) {
            if let court = model.selectedCourt { FixSheet(model: model, court: court) }
        }
    }
}
