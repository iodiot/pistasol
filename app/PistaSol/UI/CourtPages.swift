import PistaSolKit
import SwiftUI

/// What the court's card shows: the court at the time on the slider, the whole day, or the club.
enum CardTab: CaseIterable {
    case court, day, club

    var title: LocalizedStringKey {
        switch self {
        case .court: "Court"
        case .day: "Day"
        case .club: "Club"
        }
    }
}

/// The card's tabs, by name: there is more than the first of them, and it shows.
struct CardTabs: View {
    @Binding var tab: CardTab
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CardTab.allCases, id: \.self) { one in
                let isPicked = one == tab
                Button { withAnimation(.snappy) { tab = one } } label: {
                    Text(one.title).font(StyleE.serif(13, bold: true)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(Color(isPicked ? StyleE.sheet : StyleE.sheetText))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background { if isPicked { Capsule().fill(Color(StyleE.ink)).matchedGeometryEffect(id: "picked", in: space) } }
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .background(Capsule().fill(Color(StyleE.land)))
        .sensoryFeedback(.selection, trigger: tab)
    }
}

/// The tabs' pages side by side, to be leafed through. They are all as tall as the court's, so the card keeps its
/// height and the map its place; what is longer scrolls inside its page.
struct CourtPages: View {
    @Bindable var model: AppModel
    let court: Court
    let compact: Bool
    /// A page at its top is pulled further down: the card is to close.
    let pulledDown: () -> Void
    @State private var height: CGFloat = 0
    /// A finger is on a page.
    @State private var isHeld = false

    var body: some View {
        ScrollViewReader { pages in
            leaves
                // made anew (the iPhone Duo folded, another language), they start at the first page, whatever the tab
                .onAppear {
                    let tab = model.cardTab
                    guard tab != .court else { return }
                    Task { pages.scrollTo(tab, anchor: .leading) }
                }
        }
        // as wide as the card, so that a page leaves at its edge
        .padding(.horizontal, -20)
    }

    private var leaves: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                CourtSheet(model: model, court: court, showHeader: false, compact: compact, showIcons: false)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .padding(.horizontal, 20)
                    .containerRelativeFrame(.horizontal).id(CardTab.court)
                page { CourtDay(model: model, court: court) }.id(CardTab.day)
                page { CourtClub(model: model, court: court) }.id(CardTab.club)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding(get: { model.cardTab }, set: { if let tab = $0 { model.cardTab = tab } }))
        .scrollIndicators(.hidden)
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.vertical) { content().padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 18) }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                // pulled there by the finger, not flung there
                if y < -70, isHeld { pulledDown() }
            }
            .onScrollPhaseChange { _, phase in isHeld = phase == .interacting }
            .frame(height: height)
            // a line half in sight fades out: there is more below
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                }
            }
            .containerRelativeFrame(.horizontal)
    }
}
