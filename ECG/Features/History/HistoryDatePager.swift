import SwiftUI

/// Calendar arithmetic uses whole dates, so DST and year boundaries never become pixel offsets.
nonisolated enum HistoryPeriod {
    case week, month

    func start(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: self == .week ? .weekOfYear : .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    func adding(_ value: Int, to date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: self == .week ? .weekOfYear : .month, value: value, to: date) ?? date
    }

    func pages(around date: Date, calendar: Calendar) -> [Date] {
        let anchor = start(of: date, calendar: calendar)
        return (-24...24).map { adding($0, to: anchor, calendar: calendar) }
    }
}

/// Native paging for both week and month views. Only a settled page changes the selected date.
/// Page identities stay stable during dragging; extending the range happens after scrolling ends.
struct HistoryDatePager<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selection: Date
    let period: HistoryPeriod
    let calendar: Calendar
    let height: CGFloat
    let identifier: String
    @ViewBuilder let content: (Date) -> Content
    @State private var pages: [Date]
    @State private var visiblePage: Date?
    @State private var pagingByTouch = false

    init(selection: Binding<Date>, period: HistoryPeriod, calendar: Calendar, height: CGFloat,
         identifier: String, @ViewBuilder content: @escaping (Date) -> Content) {
        _selection = selection
        self.period = period
        self.calendar = calendar
        self.height = height
        self.identifier = identifier
        self.content = content
        let start = period.start(of: selection.wrappedValue, calendar: calendar)
        _pages = State(initialValue: period.pages(around: start, calendar: calendar))
        _visiblePage = State(initialValue: start)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages, id: \.self) { date in
                    content(date)
                        .frame(height: height, alignment: .top)
                        .containerRelativeFrame(.horizontal)
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(date != period.start(of: selection, calendar: calendar))
                }
            }.scrollTargetLayout()
        }
        .frame(height: height)
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visiblePage, anchor: .center)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { pagingByTouch = true }
            guard phase == .idle, let visiblePage else { return }
            defer { pagingByTouch = false }
            // Only a swipe selects a day. An earlier scroll animation can settle after another arrow tap.
            guard pagingByTouch else { return }
            if period.start(of: selection, calendar: calendar) != visiblePage {
                selection = visiblePage
            }
            extendPages(around: visiblePage)
        }
        .onChange(of: selection) { _, date in
            let target = period.start(of: date, calendar: calendar)
            guard target != visiblePage else { return }
            pagingByTouch = false
            if !pages.contains(target) {
                // A calendar jump can be years away. Avoid scrolling through every intervening week.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    pages = period.pages(around: target, calendar: calendar)
                    visiblePage = target
                }
            } else {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { visiblePage = target }
                extendPages(around: target)
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityScrollAction { edge in
            if edge == .leading { selection = period.adding(-1, to: selection, calendar: calendar) }
            if edge == .trailing { selection = period.adding(1, to: selection, calendar: calendar) }
        }
    }

    private func extendPages(around date: Date) {
        guard let index = pages.firstIndex(of: date), index < 4 || index > pages.count - 5 else { return }
        let expanded = Array(Set(pages + period.pages(around: date, calendar: calendar))).sorted()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { pages = expanded }
    }
}

extension Color {
    static let calendarWeekdayBackground = Color(light: 0xEFEFEF, dark: 0x27353B)
}
