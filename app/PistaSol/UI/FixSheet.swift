import MapLibre
import MessageUI
import PistaSolKit
import SwiftUI

/// What is wrong about a court or its club: the person corrects it and sends it by email.
struct FixSheet: View {
    let model: AppModel
    let court: Court
    @State private var fix: CourtFix
    @State private var mail: FixMail?
    @State private var noMail = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    init(model: AppModel, court: Court) {
        self.model = model
        self.court = court
        let onSite = model.amenities(for: court).filter { $0.source == "override" }.map(\.kind)
        _fix = State(initialValue: CourtFix(court: court, club: model.club(for: court), onSite: Set(onSite)))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("The court") {
                    Toggle("There is no court here", isOn: $fix.notThere)
                    if !fix.notThere { courtRows }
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
                    longField("Name", $fix.name)
                    longField("Website", $fix.website).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    hoursRow
                    field("Phone", $fix.phone).keyboardType(.phonePad)
                    field("Courts in all", $fix.courtsTotal).keyboardType(.numberPad)
                }
                Section {
                    TextField("What else is wrong?", text: $fix.comment, axis: .vertical).lineLimit(3...8)
                } header: {
                    Text("Anything else")
                } footer: {
                    Text("Next you see the email with your corrections. It goes only when you send it.")
                        .font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
            .font(StyleE.serif(15))
            .tint(Color(StyleE.ink))
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color(StyleE.sheet).ignoresSafeArea())
            .navigationTitle("Fix a mistake")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send", systemImage: "paperplane.fill") { send() }.tint(Color(StyleE.ink)).disabled(!fix.isWorthSending)
                }
            }
        }
        .presentationBackground(Color(StyleE.sheet))
        .preferredColorScheme(.light)
        .sheet(item: $mail) { letter in
            MailView(letter: letter) { sent in
                mail = nil
                if sent { thank() }
            }
            .ignoresSafeArea()
        }
        .alert("No email app", isPresented: $noMail) {
            Button("Copy") {
                let l = letter
                UIPasteboard.general.string = l.subject + "\n\n" + l.body
            }
            Button("Close", role: .cancel) {}
        } message: {
            Text("Copy the corrections and send them to \(FixMail.address).")
        }
    }

    @ViewBuilder private var courtRows: some View {
        field("Number", $fix.number).keyboardType(.numberPad)
        NavigationLink {
            CourtPlacePage(model: model, court: court, fix: $fix)
        } label: {
            LabeledContent("Direction and place") {
                if let b = fix.bearingDeg { Text(verbatim: "\(Int(b.rounded()))° \(compassName(b))") }
            }
        }
        LabeledContent("Roof") {
            MenuValue(text: placeName(fix.place)) {
                Picker("Roof", selection: $fix.place) {
                    ForEach(CourtFix.Place.allCases, id: \.self) { Text(placeName($0)).tag($0) }
                }
            }
        }
        AnswerRow(answer: $fix.lit) { Text("Lights") }
        Toggle("Private, for residents", isOn: $fix.isPrivate)
    }

    private func placeName(_ p: CourtFix.Place) -> LocalizedStringKey {
        switch p {
        case .openAir: "Open air"
        case .underRoof: "Under a roof"
        case .inHall: "In a hall"
        }
    }

    private func onSite(_ kind: String) -> Binding<Bool?> {
        Binding(get: { fix.onSite[kind] }, set: { fix.onSite[kind] = $0 })
    }

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField("Not known", text: text).multilineTextAlignment(.trailing).foregroundStyle(Color(StyleE.ink))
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
        let start = model.club(for: court)?.openingHours ?? ""
        if let page = HoursPage(start: start, hours: $fix.openingHours) {
            NavigationLink { page } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Opening hours").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    if let rows = openingHoursRows(fix.openingHours, words: hoursWords(locale), on: model.date, timeZone: model.timeZone) {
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
            longField("Opening hours", $fix.openingHours)
        }
    }

    // MARK: - Sending

    private var letter: FixMail {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?", build = info?["CFBundleVersion"] as? String ?? "?"
        let manifest = model.pack.manifest
        let name = model.club(for: court)?.name ?? "Padel court"
        let title = [name, court.number.map { "court \($0)" }, court.id].compactMap { $0 }.joined(separator: ", ")
        let report = fix.report(city: manifest.city, pack: manifest.version, app: "\(version) (\(build))",
                                system: UIDevice.current.systemVersion, device: FixMail.device,
                                language: AppLanguage.current.locale.language.languageCode?.identifier ?? "en")
        let comment = fix.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let about = "\(title)\n\(manifest.name), data \(manifest.version)\nPista Sol \(version) (\(build))"
        return FixMail(subject: "Pista Sol fix: \(title) (\(manifest.name))",
                       body: [comment, fix.summary, about, report].filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n")
    }

    private func send() {
        let l = letter
        if MFMailComposeViewController.canSendMail() { mail = l; return }
        // no account in Mail: whatever app takes mail links, else the text to copy
        guard let url = l.link else { noMail = true; return }
        openURL(url) { opened in if opened { thank() } else { noMail = true } }
    }

    private func thank() {
        model.toast = String(localized: "Thank you!", bundle: .app)
        dismiss()
    }
}

/// The email with the corrections.
struct FixMail: Identifiable {
    static let address = "iodiot@gmail.com"
    let id = UUID()
    let subject: String
    let body: String

    var link: URL? { mailLink(to: Self.address, subject: subject, body: body) }

    /// The phone's model, as "iPhone18,2".
    static var device: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

private struct MailView: UIViewControllerRepresentable {
    let letter: FixMail
    let done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let c = MFMailComposeViewController()
        c.setToRecipients([FixMail.address])
        c.setSubject(letter.subject)
        c.setMessageBody(letter.body, isHTML: false)
        c.mailComposeDelegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }

        @MainActor func mailComposeController(_ c: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            done(result == .sent)
        }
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
            Rectangle().fill(Color(StyleE.courtSun).opacity(0.85))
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
