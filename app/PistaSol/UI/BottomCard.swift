import SwiftUI

/// The cards' background: the full width of the screen and down under the home indicator, round only at the top,
/// so no map shows beside or below it.
struct CardShape: View {
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
            .fill(Color(StyleE.sheet)).shadow(color: .black.opacity(0.12), radius: 8, y: -2)
            .ignoresSafeArea(edges: .bottom)
    }
}

/// Opens and closes the card on screen; its header drags it.
@MainActor @Observable
final class CardControl {
    fileprivate(set) var shown = false
    /// The card is in a system sheet, which slides and drags it by itself.
    fileprivate let inSheet: Bool
    @ObservationIgnored fileprivate var end: () -> Void = {}
    @ObservationIgnored fileprivate let slide = CardSlide()
    /// How far down the card is out of sight: as far as it is tall. From a whole screen away most of the slide would
    /// pass unseen, and the card would shoot in at the end of it.
    @ObservationIgnored fileprivate var away: CGFloat = 900
    @ObservationIgnored private var pulledDown = false

    fileprivate init(inSheet: Bool) { self.inSheet = inSheet }

    fileprivate func open() {
        guard !shown else { return }
        withAnimation(.snappy) { shown = true }
        slide.spring(from: away, to: 0, duration: 0.45, bounce: 0.08)
    }

    /// Slides the card away, then does `after` (what would rebuild the screen under it).
    func close(after: @escaping () -> Void = {}) {
        if inSheet { end(); after(); return }
        guard shown else { return }
        withAnimation(.snappy(duration: 0.28)) { shown = false }
        slide.spring(to: away, duration: 0.3, bounce: 0) { [self] in
            end()
            after()
        }
    }

    fileprivate func pulled(_ dy: CGFloat) {
        guard !inSheet, shown else { return }
        pulledDown = true
        slide.hold(max(0, dy))
    }

    /// The touch was taken away (an alert, a call): the card goes back to its place.
    fileprivate func letGo() {
        guard shown, pulledDown else { return }
        pulledDown = false
        slide.spring(to: 0, duration: 0.4, bounce: 0.08)
    }

    fileprivate func released(_ dy: CGFloat, predicted: CGFloat) {
        if inSheet { return }
        if max(dy, predicted * 0.5) > 90 {
            pulledDown = false
            Haptics.snap()
            close()
        } else { letGo() }
    }
}

extension View {
    /// A card like the court's over the map: as tall as its content, the full width of the screen and down to its
    /// bottom edge. (The system's sheets float clear of the edges when they are not full height.) With `system`, on
    /// the iPhone Duo, it is a system sheet instead: the system places those clear of the fold.
    ///
    /// The card lies over this screen itself, not in a full-screen cover: a cover is a screen of its own, built and
    /// drawn apart, and on a phone that cost frames as the card slid in and out. What moves it is `CardSlide`.
    func bottomCard<Card: View>(isPresented: Binding<Bool>, system: Bool, @ViewBuilder card: @escaping () -> Card) -> some View {
        sheet(isPresented: Binding(get: { isPresented.wrappedValue && system }, set: { isPresented.wrappedValue = $0 })) {
            CardSheet(end: { isPresented.wrappedValue = false }, content: card())
        }
        .overlay {
            if isPresented.wrappedValue && !system {
                CardStage(end: {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { isPresented.wrappedValue = false }
                }, content: card())
                .environment(\.colorScheme, .light)
                // like a cover: what is under it is out of reach for VoiceOver, and escape closes it
                .accessibilityAddTraits(.isModal)
            }
        }
        // the card slides by itself; the layer that holds it comes and goes at once
        .transaction(value: isPresented.wrappedValue) { if !system { $0.disablesAnimations = true } }
    }
}

private struct CardSheet<Content: View>: View {
    let end: () -> Void
    let content: Content
    @State private var control = CardControl(inSheet: true)

    var body: some View {
        // the navigation stack hosts the title and the buttons: the system puts them in the Duo's vertical bar
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 20).padding(.bottom, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .foregroundStyle(Color(StyleE.sheetText))
                .navigationBarTitleDisplayMode(.inline)
        }
            .environment(control)
            .onAppear { control.end = end }
            .presentationDetents([.fraction(0.8), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(StyleE.sheet))
            .preferredColorScheme(.light)
    }
}

private struct CardStage<Content: View>: View {
    let end: () -> Void
    let content: Content
    @State private var control = CardControl(inSheet: false)

    var body: some View {
        ZStack {
            Color.black.opacity(control.shown ? 0.2 : 0).ignoresSafeArea().accessibilityHidden(true)
            CardHost(slide: control.slide, ready: { control.open() }) { screen }
                .ignoresSafeArea()
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .environment(control)
        .accessibilityAction(.escape) { control.close() }
        .onAppear { control.end = end }
    }

    /// The card at the bottom of a clear screen, which closes it when touched.
    private var screen: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.clear.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { control.close() }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) { content }
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // past the screen's edge, so that nothing shows under the card when it springs a little too high
                    .background { CardShape().padding(.bottom, -(geo.safeAreaInsets.bottom + 60)) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { control.away = $0 + geo.safeAreaInsets.bottom + 12 }
                    .frame(maxHeight: max(0, geo.size.height - 56), alignment: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
    }
}

/// A card's top, in place while the rest scrolls: the handle, the title and the close button. Pulling it down
/// closes the card.
struct CardHeader<Accessory: View>: View {
    let title: LocalizedStringKey
    var back: (() -> Void)?
    @ViewBuilder var accessory: Accessory
    @Environment(CardControl.self) private var control
    /// A finger pulls the card. The system clears it even when it takes the touch away, where a gesture's end never comes.
    @GestureState private var pulling = false

    init(_ title: LocalizedStringKey, back: (() -> Void)? = nil, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.back = back
        self.accessory = accessory()
    }

    var body: some View {
        if control.inSheet {
            Color.clear.frame(height: 0)
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .principal) { Text(title).font(StyleE.serif(18, bold: true)).foregroundStyle(Color(StyleE.sheetText)) }
                    ToolbarItem(placement: .cancellationAction) {
                        if let back {
                            Button("Back", systemImage: "chevron.left", action: back)
                        } else {
                            Button("Close", systemImage: "xmark") { control.close() }
                        }
                    }
                    ToolbarItem(placement: .primaryAction) { accessory }
                }
        } else {
            header
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Capsule().fill(Color(StyleE.secondaryText).opacity(0.4)).frame(width: 40, height: 5)
                .frame(maxWidth: .infinity, minHeight: 22)
                .padding(.top, -14)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                if let back {
                    Button(action: back) { icon("chevron.left") }.accessibilityLabel("Back")
                }
                Text(title).font(StyleE.serif(20, bold: true)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                accessory
                Button { control.close() } label: { icon("xmark") }.accessibilityLabel("Close")
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .updating($pulling) { _, pulling, _ in pulling = true }
                .onChanged { control.pulled($0.translation.height) }
                .onEnded { control.released($0.translation.height, predicted: $0.predictedEndTranslation.height) }
        )
        .onChange(of: pulling) { _, pulling in if !pulling { control.letGo() } }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .bold))
            .frame(width: 32, height: 32).background(Circle().fill(Color(StyleE.land)))
    }
}

/// A card's content under its header: as tall as it is, scrolling when the screen is too short for it.
struct CardScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }
}
