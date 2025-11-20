//
//  ContentView.swift
//  RemindersCounter
//

import SwiftUI
import EventKit
import Combine

// MARK: - Models

struct ReminderItem: Identifiable, Equatable {
    let id: String
    let title: String
    let completionDate: Date
}

struct DayBucket: Identifiable, Equatable {
    let date: Date
    let reminders: [ReminderItem]

    var id: Date { date }
    var count: Int { reminders.count }
}

// MARK: - ViewModel

@MainActor
final class RemindersViewModel: ObservableObject {
    @Published var buckets: [DayBucket] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let store = EKEventStore()

    func requestAccessAndLoad() {
        isLoading = true
        errorMessage = nil

        store.requestAccess(to: .reminder) { [weak self] granted, error in
            DispatchQueue.main.async {
                guard let self = self else { return }

                if let error = error {
                    self.isLoading = false
                    self.errorMessage = "Error requesting access: \(error.localizedDescription)"
                    return
                }

                if !granted {
                    self.isLoading = false
                    self.errorMessage = "Access to Reminders was not granted."
                    return
                }

                self.loadLast7Days()
            }
        }
    }

    private func loadLast7Days() {
        let calendar = Calendar.current

        let todayStart = calendar.startOfDay(for: Date())
        guard let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: todayStart),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayStart) else {
            self.isLoading = false
            self.errorMessage = "Failed to compute date range."
            return
        }

        let predicate = store.predicateForCompletedReminders(
            withCompletionDateStarting: sevenDaysAgo,
            ending: tomorrow,
            calendars: nil
        )

        store.fetchReminders(matching: predicate) { [weak self] reminders in
            DispatchQueue.main.async {
                guard let self = self else { return }

                let calendar = Calendar.current
                let items: [ReminderItem] = (reminders ?? []).compactMap { ek in
                    guard let completionDate = ek.completionDate else { return nil }
                    return ReminderItem(
                        id: ek.calendarItemIdentifier,
                        title: ek.title,
                        completionDate: completionDate
                    )
                }

                self.buckets = self.buildBuckets(from: items, start: sevenDaysAgo, end: todayStart)
                self.isLoading = false
            }
        }
    }

    private func buildBuckets(
        from items: [ReminderItem],
        start: Date,
        end: Date
    ) -> [DayBucket] {
        var result: [DayBucket] = []
        let calendar = Calendar.current

        var current = start
        while current <= end {
            let startOfDay = calendar.startOfDay(for: current)
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { break }

            let dayReminders = items.filter { item in
                item.completionDate >= startOfDay && item.completionDate < nextDay
            }

            result.append(DayBucket(date: startOfDay, reminders: dayReminders))
            current = nextDay
        }

        return result
    }

    // MARK: - Stats

    var totalCount: Int {
        buckets.reduce(0) { $0 + $1.count }
    }

    var meanCount: Double {
        guard !buckets.isEmpty else { return 0 }
        return Double(totalCount) / Double(buckets.count)
    }

    var medianCount: Double {
        let counts = buckets.map { $0.count }.sorted()
        guard !counts.isEmpty else { return 0 }

        let n = counts.count
        if n % 2 == 1 {
            return Double(counts[n / 2])
        } else {
            let lower = counts[(n / 2) - 1]
            let upper = counts[n / 2]
            return Double(lower + upper) / 2.0
        }
    }
}

// MARK: - View

struct ContentView: View {
    @StateObject private var viewModel = RemindersViewModel()
    @State private var selectedBucket: DayBucket?

    private let barMaxHeight: CGFloat = 180

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Reminders – Last 7 Days")
                .font(.title2.bold())

            if viewModel.isLoading {
                ProgressView("Loading Reminders…")
                    .padding(.top, 40)
            } else if let error = viewModel.errorMessage {
                Text(error)
                    .foregroundColor(.red)
            } else {
                barChartSection
                statsSection
                Divider()
                detailsSection
            }

            Spacer(minLength: 0)
        }
        .padding(20)
        .onAppear {
            viewModel.requestAccessAndLoad()
        }
        .frame(minWidth: 500, minHeight: 400)
    }

    // MARK: - Sections

    private var barChartSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Completed per day")
                .font(.headline)

            GeometryReader { geo in
                let maxCount = max(viewModel.buckets.map { $0.count }.max() ?? 1, 1)

                // y-axis ticks (e.g. 0, 3, 6, 9…)
                let steps = min(maxCount, 4)
                let stepSize = max(1, maxCount / steps)
                let ticks = stride(from: maxCount, through: 0, by: -stepSize).map { $0 }

                let barWidth = max(20, (geo.size.width - 40) / CGFloat(max(viewModel.buckets.count, 1)) * 0.6)

                HStack(alignment: .bottom, spacing: 12) {
                    // Y-axis
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(ticks, id: \.self) { value in
                            Text("\(value)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            if value != 0 {
                                Spacer()
                            }
                        }
                    }
                    .frame(width: 30, height: barMaxHeight, alignment: .bottom)

                    // Bars
                    HStack(alignment: .bottom, spacing: 16) {
                        ForEach(viewModel.buckets) { bucket in
                            let ratio = CGFloat(bucket.count) / CGFloat(maxCount)
                            let height = ratio * barMaxHeight

                            VStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selectedBucket == bucket ? Color.accentColor : Color.accentColor.opacity(0.4))
                                    .frame(width: barWidth, height: max(height, 4))
                                    .onTapGesture {
                                        selectedBucket = (selectedBucket?.date == bucket.date) ? nil : bucket
                                    }

                                Text(shortLabel(for: bucket.date))
                                    .font(.caption)
                            }
                            .frame(maxHeight: .infinity, alignment: .bottom)

                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: barMaxHeight, alignment: .bottom)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: barMaxHeight + 40)
        }
    }

    private var statsSection: some View {
        HStack(spacing: 24) {
            statView(title: "TOTAL", value: "\(viewModel.totalCount)")
            statView(title: "MEAN", value: String(format: "%.1f", viewModel.meanCount))
            statView(title: "MEDIAN", value: String(format: "%.1f", viewModel.medianCount))
        }
        .padding(.top, 4)
    }

    private func statView(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.headline)
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bucket = selectedBucket {
                Text("Completed on \(longLabel(for: bucket.date))")
                    .font(.headline)

                if bucket.reminders.isEmpty {
                    Text("No completed reminders on this day.")
                        .foregroundColor(.secondary)
                } else {
                    List(bucket.reminders) { reminder in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                            Text(timeLabel(for: reminder.completionDate))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(minHeight: 120, maxHeight: 200)
                }
            } else {
                Text("Select a bar to see which reminders you completed that day.")
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - Formatting helpers

    private func shortLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E\ndd" // e.g. "Thu\n13"
        return formatter.string(from: date)
    }

    private func longLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        return formatter.string(from: date)
    }

    private func timeLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
