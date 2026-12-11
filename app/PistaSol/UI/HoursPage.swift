import PistaSolKit
import SwiftUI

/// A club's hours to correct: days with the same hours together, their hours on clocks.
struct HoursPage: View {
    /// The hours as the app has them, and as they are corrected.
    let start: String
    @Binding var hours: String
    @State private var week: OpeningWeek
    @Environment(\.locale) private var locale

    /// Nil for hours this page cannot read.
    init?(start: String, hours: Binding<String>) {
        guard OpeningWeek(start) != nil, let week = OpeningWeek(hours.wrappedValue) else { return nil }
        self.start = start
        _hours = hours
        _week = State(initialValue: week)
    }

    private var words: OpeningHoursWords { hoursWords(locale) }

    var body: some View {
        List {
            ForEach($week.groups) { $group in
                Section {
                    days(group)
                    ForEach(group.ranges.indices, id: \.self) { i in
                        // a range taken away is still asked for once, on its way out
                        if i < group.ranges.count { clocks($group.ranges[i]) }
                    }
                    choices(group)
                }
            }
            Section {
                Button { withAnimation { week.addGroup() } } label: {
                    Label(week.groups.isEmpty ? "Add hours" : "Add other hours", systemImage: "plus")
                }
                Button { reset() } label: { Label("Reset", systemImage: "arrow.counterclockwise") }
                    .disabled(hours == start)
            } footer: {
                if !week.groups.isEmpty, !week.closedDays.isEmpty {
                    let names = week.closedDays.sorted().map { words.days[$0] }.joined(separator: ", ")
                    Text("Closed: \(names)").font(StyleE.serif(13)).foregroundStyle(Color(StyleE.secondaryText))
                }
            }
        }
        .font(StyleE.serif(15))
        .tint(Color(StyleE.ink))
        .scrollContentBackground(.hidden)
        .background(Color(StyleE.sheet).ignoresSafeArea())
        .navigationTitle("Opening hours")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: week) { _, week in
            let same = OpeningWeek(start).map { $0.hasSameHours(as: week) } ?? false
            hours = same ? start : week.text
        }
    }

    private func reset() {
        Haptics.snap()
        withAnimation { if let was = OpeningWeek(start) { week = was } }
    }

    // MARK: - Days

    private func days(_ group: OpeningWeek.Group) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { day($0, words.days[$0], group).frame(maxWidth: .infinity) }
            }
            day(OpeningWeek.holidays, words.holidays, group)
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    private func day(_ day: Int, _ name: String, _ group: OpeningWeek.Group) -> some View {
        let on = group.days.contains(day)
        return Button {
            Haptics.tick(firm: false)
            week.toggle(day, in: group.id)
        } label: {
            Text(name).font(StyleE.serif(13, bold: true)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, day == OpeningWeek.holidays ? 14 : 0)
                .frame(maxWidth: day == OpeningWeek.holidays ? nil : .infinity)
                .frame(height: 38)
                .foregroundStyle(Color(on ? StyleE.sheet : StyleE.sheetText))
                .background(Capsule().fill(Color(on ? StyleE.ink : StyleE.land)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - Hours

    private func clocks(_ range: Binding<OpeningWeek.Range>) -> some View {
        HStack(spacing: 8) {
            Text("Open")
            Spacer(minLength: 0)
            clock("Opens", range.from)
            Text(verbatim: "–")
            clock("Closes", range.to)
        }
    }

    private func clock(_ name: LocalizedStringKey, _ minutes: Binding<Int>) -> some View {
        DatePicker(name, selection: Binding(
            get: { Date(timeIntervalSinceReferenceDate: Double(minutes.wrappedValue) * 60) },
            set: { minutes.wrappedValue = Int($0.timeIntervalSinceReferenceDate / 60) % (24 * 60) }
        ), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .environment(\.timeZone, .gmt)
    }

    private func choices(_ group: OpeningWeek.Group) -> some View {
        HStack {
            Button {
                withAnimation { if group.ranges.count > 1 { week.removeBreak(in: group.id) } else { week.addBreak(in: group.id) } }
            } label: {
                Text(group.ranges.count > 1 ? "Without a break" : "Add a break")
            }
            Spacer()
            Button { withAnimation { week.removeGroup(group.id) } } label: {
                Image(systemName: "trash").font(.system(size: 15)).frame(width: 44, height: 30, alignment: .trailing)
            }
            .accessibilityLabel("Remove")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color(StyleE.ink))
    }
}
