import SwiftUI

extension View {
    /// What scrolls melts into the card before the scroll view's edges, rather than be cut by them.
    func scrollFade(_ axis: Axis, length: CGFloat) -> some View { modifier(ScrollFade(axis: axis, length: length)) }
}

private struct ScrollFade: ViewModifier {
    let axis: Axis
    let length: CGFloat
    /// How far each edge fades out: wholly while there is more that way, not at all at the end.
    @State private var fade = Fade(start: 0, end: 1)

    private struct Fade: Equatable {
        var start: Double, end: Double
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Fade.self) { g in
                let (before, after) = axis == .horizontal
                    ? (g.contentOffset.x + g.contentInsets.leading, g.contentSize.width + g.contentInsets.trailing - g.visibleRect.maxX)
                    : (g.contentOffset.y + g.contentInsets.top, g.contentSize.height + g.contentInsets.bottom - g.visibleRect.maxY)
                // the fade comes in with the scrolling, not at once
                return Fade(start: min(1, max(0, before / 20)), end: min(1, max(0, after / 20)))
            } action: { _, new in fade = new }
            .mask {
                let layout = axis == .horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    edge(fade.start, from: axis == .horizontal ? .leading : .top, to: axis == .horizontal ? .trailing : .bottom)
                    Color.black
                    edge(fade.end, from: axis == .horizontal ? .trailing : .bottom, to: axis == .horizontal ? .leading : .top)
                }
            }
    }

    private func edge(_ fade: Double, from side: UnitPoint, to inner: UnitPoint) -> some View {
        LinearGradient(stops: [.init(color: .black.opacity(1 - fade), location: 0), .init(color: .black.opacity(1 - fade), location: 0.12),
                               .init(color: .black, location: 1)], startPoint: side, endPoint: inner)
            .frame(width: axis == .horizontal ? length : nil, height: axis == .vertical ? length : nil)
    }
}
