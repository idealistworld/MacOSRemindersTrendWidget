import WidgetKit
import SwiftUI
import EventKit

// MARK: - Shared mini model

struct WidgetDayBucket: Identifiable {
    let date: Date
    let count: Int
    var id: Date { date }
}

// MARK: - Timeline Entry

struct RemindersSummaryEntry: TimelineEntry {
    let date: Date
    let buckets: [WidgetDayBucket]
}

// MARK: - Provider

struct Provider: TimelineProvider {

    func placeholder(in context: Context) -> RemindersSummaryEntry {
        placeholderEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (RemindersSummaryEntry) -> Void) {
        completion(placeholderEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RemindersSummaryEntry>) -> Void) {
        loadLast7Days { buckets in
            let entry = RemindersSummaryEntry(date: Date(), buckets: buckets)
            let next = Calendar.current.date(byAdding: .hour, value: 1, to: Date())!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private func placeholderEntry() -> RemindersSummaryEntry {
        let today = Calendar.current.startOfDay(for: Date())
        let sample = (0..<7).map { offset -> WidgetDayBucket in
            let d = Calendar.current.date(byAdding: .day, value: -6 + offset, to: today)!
            return WidgetDayBucket(date: d, count: [5, 8, 2, 8, 12, 12, 1][offset])
        }
        return RemindersSummaryEntry(date: Date(), buckets: sample)
    }

    // MARK: - Widget-safe fetch

    private func loadLast7Days(completion: @escaping ([WidgetDayBucket]) -> Void) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            completion([])
            return
        }

        let store = EKEventStore()
        let calendar = Calendar.current

        let todayStart = calendar.startOfDay(for: Date())
        guard let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: todayStart),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) else {
            completion([])
            return
        }

        let predicate = store.predicateForCompletedReminders(
            withCompletionDateStarting: sevenDaysAgo,
            ending: tomorrow,
            calendars: nil
        )

        store.fetchReminders(matching: predicate) { reminders in
            guard let reminders = reminders else {
                completion([])
                return
            }

            var buckets: [WidgetDayBucket] = []
            var current = sevenDaysAgo

            while current <= todayStart {
                let start = calendar.startOfDay(for: current)
                let next = calendar.date(byAdding: .day, value: 1, to: start)!

                let count = reminders.filter {
                    guard let d = $0.completionDate else { return false }
                    return d >= start && d < next
                }.count

                buckets.append(WidgetDayBucket(date: start, count: count))
                current = next
            }

            completion(buckets)
        }
    }
}

// MARK: - Widget View

struct RemindersCounterWidgetView: View {
    let entry: RemindersSummaryEntry

    private let barMaxHeight: CGFloat = 60

    var body: some View {
        VStack(spacing: 6) {

            HStack(spacing: 12) {

                // LEFT — DATE RANGE + BAR CHART
                VStack(alignment: .leading, spacing: 10) {

                    // Date range header (above chart)
                    Text(dateRangeString(entry.buckets))
                          .font(.system(size: 14, weight: .semibold))
                          .foregroundStyle(.primary)
                    barChart
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Vertical divider
                Divider()
                    .frame(width: 1)
                    .background(Color.secondary.opacity(0.25))

                // RIGHT — Stats panel
                summaryView
                    .frame(width: 80)
            }

            // Updated time
            HStack {
                Spacer()
                Text("Updated \(timeString(entry.date))")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) {
            Color(.windowBackgroundColor)
        }
    }

    // MARK: - Date range

    private func dateRangeString(_ buckets: [WidgetDayBucket]) -> String {
        guard let first = buckets.first?.date,
              let last = buckets.last?.date else { return "" }

        let f = DateFormatter()
        f.dateFormat = "MMM d"

        return "\(f.string(from: first)) – \(f.string(from: last))"
    }

    // MARK: - Time formatter

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        return f.string(from: date)
    }

    // MARK: - Summary panel

    private var summaryView: some View {
        let counts = entry.buckets.map { $0.count }
        let total = counts.reduce(0, +)
        let mean = counts.isEmpty ? 0 : Double(total) / Double(counts.count)
        let median = counts.sorted()[counts.count / 2]

        return VStack(alignment: .leading, spacing: 10) {

            summaryRow(title: "TOTAL", value: "\(total)")
            summaryRow(title: "MEAN", value: String(format: "%.1f", mean))
            summaryRow(title: "MEDIAN", value: "\(median)")

            Spacer()
        }
    }

    private func summaryRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
        }
    }

    // MARK: - Bar chart

    private var barChart: some View {
        GeometryReader { geo in
            let maxCount = max(entry.buckets.map(\.count).max() ?? 1, 1)
            let spacing = geo.size.width * 0.04
            let barWidth = (geo.size.width / CGFloat(entry.buckets.count)) * 0.35

            ZStack {

                // Grid lines
                VStack {
                    Divider().opacity(0.25)
                    Spacer()
                    Divider().opacity(0.20)
                    Spacer()
                    Divider().opacity(0.12)
                }

                // Bars
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(entry.buckets) { bucket in
                        let heightRatio = CGFloat(bucket.count) / CGFloat(maxCount)
                        let barHeight = max(heightRatio * barMaxHeight, 4)

                        VStack(spacing: 4) {
                            Text(bucket.count > 0 ? "\(bucket.count)" : "")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(height: 12)

                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.primary.opacity(0.25))
                                .frame(width: barWidth, height: barHeight)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.primary.opacity(0.12))
                                )

                            Text(shortLabel(for: bucket.date))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .padding(.top, 6)
            }
        }
        .frame(height: barMaxHeight + 36)
    }

    private func shortLabel(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "E"
        return f.string(from: date)
    }
}

// MARK: - Widget Definition

struct RemindersCounterWidget: Widget {
    let kind: String = "RemindersCounterWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            RemindersCounterWidgetView(entry: entry)
        }
        .configurationDisplayName("Reminders Counter")
        .description("Shows how many reminders you completed in the last 7 days.")
        .supportedFamilies([.systemMedium])
    }
}
