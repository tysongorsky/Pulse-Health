import Charts
import SwiftUI

struct HealthMetricDetailView: View {
    let metric: HealthMetric
    let health: HealthKitManager

    @State private var selectedDays = 7
    @State private var points: [HealthHistoryPoint] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Picker("History", selection: $selectedDays) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.segmented)

                chartOrStatus
            } header: {
                Text("Latest: \(metric.value)")
            }

            if !points.isEmpty {
                Section("Readings") {
                    ForEach(Array(points.reversed().prefix(20))) { point in
                        LabeledContent {
                            Text(point.formattedValue)
                                .monospacedDigit()
                        } label: {
                            Text(point.date.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
            }

            Section {
                Text("Health data may be incomplete depending on the devices, apps, and access you allow. This information is not medical advice.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: selectedDays) {
            await loadHistory()
        }
    }

    @ViewBuilder
    private var chartOrStatus: some View {
        if isLoading {
            ProgressView("Loading history")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if let errorMessage {
            ContentUnavailableView(
                "Couldn't load history",
                systemImage: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90",
                description: Text(errorMessage)
            )
            .frame(minHeight: 160)
        } else if points.isEmpty {
            ContentUnavailableView(
                "No history available",
                systemImage: metric.symbol,
                description: Text("Apple Health has no readable samples for this period.")
            )
            .frame(minHeight: 160)
        } else {
            historyChart
        }
    }

    private var historyChart: some View {
        Chart(points) { point in
            historyMark(for: point)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .frame(height: 220)
        .accessibilityLabel("\(metric.title) history")
    }

    @ChartContentBuilder
    private func historyMark(for point: HealthHistoryPoint) -> some ChartContent {
        if metric.isDailyTotal {
            BarMark(
                x: .value("Date", point.date, unit: .day),
                y: .value(metric.title, point.value)
            )
            .foregroundStyle(PulsePalette.indigo.gradient)
        } else {
            LineMark(
                x: .value("Date", point.date),
                y: .value(metric.title, point.value)
            )
            .foregroundStyle(PulsePalette.indigo)
            .interpolationMethod(.linear)
            PointMark(
                x: .value("Date", point.date),
                y: .value(metric.title, point.value)
            )
            .foregroundStyle(PulsePalette.violet)
        }
    }

    @MainActor
    private func loadHistory() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let loadedPoints = try await health.history(for: metric, days: selectedDays)
            guard !Task.isCancelled else { return }
            points = loadedPoints
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

struct HealthWorkoutDetailView: View {
    let workout: HealthWorkout

    var body: some View {
        List {
            Section("Workout") {
                LabeledContent("Activity", value: workout.activity)
                LabeledContent(
                    "Date",
                    value: workout.startedAt.formatted(date: .complete, time: .shortened)
                )
                LabeledContent("Duration", value: formattedDuration(workout.duration))
                if let energy = workout.energyKilocalories {
                    LabeledContent("Active energy", value: "\(Int(energy)) kcal")
                }
                if let distance = workout.distanceMeters {
                    LabeledContent("Distance", value: String(format: "%.2f km", distance / 1_000))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Workout details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours == 0 { return "\(remainingMinutes) min" }
        return remainingMinutes == 0 ? "\(hours) hr" : "\(hours) hr \(remainingMinutes) min"
    }
}
