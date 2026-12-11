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
                    field("Name", $fix.name)
                    field("Phone", $fix.phone).keyboardType(.phonePad)
                    field("Website", $fix.website).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    field("Opening hours", $fix.openingHours)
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
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { send() } label: { Image(systemName: "paperplane.fill") }
                        .accessibilityLabel("Send").disabled(!fix.isWorthSending)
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
            CourtPlacePage(model: model, start: court.center, fix: $fix)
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

    // MARK: - Sending

    private var letter: FixMail {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?", build = info?["CFBundleVersion"] as? String ?? "?"
        let manifest = model.pack.manifest
        let name = model.club(for: court)?.name ?? "Padel court"
        let report = fix.report(city: manifest.city, pack: manifest.version, app: "\(version) (\(build))",
                                system: UIDevice.current.systemVersion,
                                language: AppLanguage.current.locale.language.languageCode?.identifier ?? "en")
        let comment = fix.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return FixMail(subject: "Pista Sol fix: \(name)\(court.number.map { ", court \($0)" } ?? "") (\(manifest.name))",
                       body: [comment, fix.summary, report].filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n")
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

    var link: URL? {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = Self.address
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return c.url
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

/// The court on a still map: dragged to its place, turned by its knob.
private struct CourtPlacePage: View {
    let model: AppModel
    /// Where the app has it, the middle of the map.
    let start: GeoPoint
    @Binding var fix: CourtFix
    @State private var map: UIImage?
    @State private var dragFrom: GeoPoint?

    private static let zoom = 18.4
    /// How far the knob is from the court's middle.
    private static let knobAt: CGFloat = 84

    /// Metres to a point of the map.
    private var metres: Double { 78_271.517 * cos(start.lat * .pi / 180) / pow(2, Self.zoom) }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 32, geo.size.height - 130, 460)
            VStack(spacing: 18) {
                picture(side)
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text("Drag the court to its place and turn it by the round handle. North is up.")
                    .font(StyleE.serif(14)).foregroundStyle(Color(StyleE.secondaryText))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(Int(bearing.rounded()))° \(compassName(bearing))").font(StyleE.serif(20, bold: true))
                    .foregroundStyle(Color(StyleE.ink))
            }
            .frame(maxWidth: .infinity).padding(.top, 8).padding(.horizontal, 16)
        }
        .background(Color(StyleE.sheet).ignoresSafeArea())
        .navigationTitle("Direction and place")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var bearing: Double { fix.bearingDeg ?? 0 }

    private func picture(_ side: CGFloat) -> some View {
        let projection = LocalProjection(origin: start)
        let at = projection.project(fix.center)
        let middle = CGPoint(x: side / 2 + at.x / metres, y: side / 2 - at.y / metres)
        let a = bearing * .pi / 180
        let knob = CGPoint(x: middle.x + sin(a) * Self.knobAt, y: middle.y - cos(a) * Self.knobAt)
        return ZStack {
            Color(StyleE.land)
            if let map { Image(uiImage: map).resizable() }
            Path { p in p.move(to: middle); p.addLine(to: knob) }
                .stroke(Color(StyleE.ink), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            courtShape
                .rotationEffect(.degrees(bearing))
                .position(middle)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("picture"))
                    .onChanged { g in
                        let from = dragFrom ?? fix.center
                        dragFrom = from
                        let p = projection.project(from)
                        let reach = side / 2 * metres
                        fix.center = projection.unproject(LocalPoint(
                            x: min(max(p.x + g.translation.width * metres, -reach), reach),
                            y: min(max(p.y - g.translation.height * metres, -reach), reach)))
                    }
                    .onEnded { _ in dragFrom = nil })
            Circle().fill(Color(StyleE.sheet)).overlay(Circle().stroke(Color(StyleE.ink), lineWidth: 2.5))
                .overlay(Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(StyleE.ink)))
                .frame(width: 32, height: 32)
                .contentShape(Circle().inset(by: -12))
                .position(knob)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("picture"))
                    .onChanged { g in
                        let turn = atan2(g.location.x - middle.x, middle.y - g.location.y) * 180 / .pi
                        fix.bearingDeg = turn < 0 ? turn + 360 : turn
                    }
                    // a court and the same one turned right round are one: half a turn says it all
                    .onEnded { _ in fix.bearingDeg = fix.bearingDeg.map { $0.truncatingRemainder(dividingBy: 180) } })
        }
        .coordinateSpace(.named("picture"))
        .task { await draw(side) }
    }

    /// A padel court at the map's scale, its long side up.
    private var courtShape: some View {
        let w = 10 / metres, h = 20 / metres
        return Rectangle().fill(Color(StyleE.courtSun).opacity(0.85))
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
            .contentShape(Rectangle().inset(by: -8))
    }

    private func draw(_ side: CGFloat) async {
        guard map == nil else { return }
        let camera = MLNMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: start.lat, longitude: start.lon),
                                  altitude: 0, pitch: 0, heading: 0)
        let options = MLNMapSnapshotOptions(styleURL: StyleLoader.styleURL(packDirectory: model.packDirectory, version: model.pack.manifest.version),
                                            camera: camera, size: CGSize(width: side, height: side))
        options.zoomLevel = Self.zoom
        options.showsLogo = false
        let snapshotter = MLNMapSnapshotter(options: options)
        map = await withCheckedContinuation { done in
            snapshotter.start { snapshot, _ in
                _ = snapshotter   // it draws only while it is held
                done.resume(returning: snapshot?.image)
            }
        }
    }
}

extension View {
    /// The corrections over the whole screen; on the iPhone Duo (`system`) a system sheet, clear of the fold.
    func fixCover(court: Binding<Court?>, system: Bool, model: AppModel) -> some View {
        sheet(item: Binding(get: { system ? court.wrappedValue : nil }, set: { court.wrappedValue = $0 })) { FixSheet(model: model, court: $0) }
            .fullScreenCover(item: Binding(get: { system ? nil : court.wrappedValue }, set: { court.wrappedValue = $0 })) { FixSheet(model: model, court: $0) }
    }
}
