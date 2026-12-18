import FloridaKit
import SwiftUI

struct AgendaMonthCarousel<Page: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.layoutDirection) private var layoutDirection
    @Binding var settledDay: Date?
    @ViewBuilder let page: (Date) -> Page
    @State private var position = ScrollPosition(idType: Date.self)
    @State private var destination: Date?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let day = settledDay ?? model.selectedDay
            let months = MonthLayout.pages(around: day, including: destination, calendar: model.calendar)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(months, id: \.self) { month in
                        page(month)
                            .frame(width: width, height: geometry.size.height)
                            .accessibilityHidden(month != months[1])
                            .allowsHitTesting(month == months[1])
                            .environment(\.layoutDirection, layoutDirection)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .scrollIndicators(.hidden, axes: .horizontal)
            .defaultScrollAnchor(.center, for: .initialOffset)
            .scrollPosition($position)
            .scrollTargetBehavior(.paging)
            .onScrollPhaseChange { _, phase, context in
                guard phase == .idle, width > 0 else { return }
                let index = DayPaging.settledIndex(
                    offset: Double(context.geometry.contentOffset.x), pageWidth: Double(width), pageCount: months.count)
                guard index != 1 || destination != nil else { return }
                let selectedMonth = MonthLayout.start(of: model.selectedDay, calendar: model.calendar)
                let selection = months[index] == selectedMonth ? model.selectedDay
                    : MonthLayout.shifting(day, by: index - 1, calendar: model.calendar)
                recenter(on: selection, width: width)
                model.select(day: selection)
            }
            .onChange(of: model.selectedDay) { _, selected in
                let month = MonthLayout.start(of: selected, calendar: model.calendar)
                let pages = MonthLayout.pages(around: day, including: month, calendar: model.calendar)
                guard let index = pages.firstIndex(of: month) else { return }
                if index == 1 {
                    settledDay = selected
                    guard destination != nil else { return }
                }
                destination = month
                withAnimation(.snappy(duration: 0.3)) {
                    position.scrollTo(x: CGFloat(index) * width)
                }
            }
            .onChange(of: width) { _, width in
                recenter(on: model.selectedDay, width: width)
            }
        }
        .onAppear { settledDay = model.selectedDay }
        .onDisappear { settledDay = nil }
    }

    private func recenter(on day: Date, width: CGFloat) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            settledDay = day
            destination = nil
            position.scrollTo(x: width)
        }
    }
}
