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
    fileprivate(set) var drag: CGFloat = 0
    /// The card is in a system sheet, which slides and drags it by itself.
    fileprivate let inSheet: Bool
    @ObservationIgnored fileprivate var end: () -> Void = {}

    fileprivate init(inSheet: Bool) { self.inSheet = inSheet }

    fileprivate func open() { withAnimation(.snappy) { shown = true } }

    /// Slides the card away, then does `after` (what would rebuild the screen under it).
    func close(after: @escaping () -> Void = {}) {
        if inSheet { end(); after(); return }
        guard shown else { return }
        withAnimation(.snappy(duration: 0.28)) {
            shown = false
        } completion: { [self] in
            end()
            after()
        }
    }

    fileprivate func pulled(_ dy: CGFloat) { if !inSheet { drag = max(0, dy) } }

    /// The touch was taken away (an alert, a call): the card goes back to its place.
    fileprivate func letGo() { if shown, drag != 0 { withAnimation(.snappy) { drag = 0 } } }

    fileprivate func released(_ dy: CGFloat, predicted: CGFloat) {
        if inSheet { return }
        if max(dy, predicted * 0.5) > 90 {
            Haptics.snap()
            close()
        } else { withAnimation(.snappy) { drag = 0 } }
    }
}

extension View {
    /// A card like the court's over the map: as tall as its content, the full width of the screen and down to its
    /// bottom edge. (The system's sheets float clear of the edges when they are not full height.) With `system`, on
    /// the iPhone Duo, it is a system sheet instead: the system places those clear of the fold.
    func bottomCard<Card: View>(isPresented: Binding<Bool>, system: Bool, @ViewBuilder card: @escaping () -> Card) -> some View {
        sheet(isPresented: Binding(get: { isPresented.wrappedValue && system }, set: { isPresented.wrappedValue = $0 })) {
            CardSheet(end: { isPresented.wrappedValue = false }, content: card())
        }
        .fullScreenCover(isPresented: Binding(get: { isPresented.wrappedValue && !system }, set: { isPresented.wrappedValue = $0 })) {
            CardStage(end: {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { isPresented.wrappedValue = false }
            }, content: card())
            .presentationBackground(.clear)
            .preferredColorScheme(.light)
        }
        // the card slides by itself; the cover that holds it does not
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
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(control.shown ? 0.2 : 0).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { control.close() }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) { content }
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { CardShape() }
                    .frame(maxHeight: max(0, geo.size.height - 56), alignment: .bottom)
                    .offset(y: control.shown ? control.drag : geo.size.height + 120)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .foregroundStyle(Color(StyleE.sheetText))
        .environment(control)
        .accessibilityAction(.escape) { control.close() }
        .onAppear {
            control.end = end
            control.open()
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
