import SwiftUI

@main
struct PulseHealthWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchHealthView()
        }
    }
}

struct WatchHealthView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var health = HealthKitManager()
    @State private var showingHealthAccessHelp = false

    private var stepMetric: HealthMetric? {
        health.dailyMetrics.first { $0.title == "Steps" }
    }

    private var otherDailyMetrics: [HealthMetric] {
        health.dailyMetrics.filter { $0.title != "Steps" }
    }

    private func dailyMetricValue(_ title: String) -> String {
        health.dailyMetrics.first { $0.title == title }?.value
            ?? (health.didRefresh ? "No data" : "Loading")
    }

    private var vitalsAndSleepMetrics: [HealthMetric] {
        var metrics = health.vitalMetrics
        if health.didRefresh {
            metrics.append(HealthMetric(
                title: "Sleep",
                value: health.sleepHours.map { String(format: "%.1f hr", $0) } ?? "No data",
                symbol: "moon",
                isDailyTotal: false,
                group: .vitals
            ))
        }
        return metrics
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    metricRow(title: "Steps", value: stepMetric?.value ?? dailyMetricValue("Steps"), symbol: "figure.walk")
                    metricRow(title: "Active calories", value: dailyMetricValue("Active energy"), symbol: "flame")
                    metricRow(title: "Food calories", value: dailyMetricValue("Dietary energy"), symbol: "fork.knife")
                } header: {
                    Label("Today", systemImage: "calendar")
                } footer: {
                    Text("New food calories are shared from iPhone after you approve Apple Health write access. Older diary entries are not backfilled.")
                }

                if !otherDailyMetrics.isEmpty {
                    Section {
                        menuLink(title: "More today", count: otherDailyMetrics.count, symbol: "chart.bar") {
                            WatchMetricListView(title: "Today", metrics: otherDailyMetrics)
                        }
                    } header: {
                        Label("Health details", systemImage: "chart.bar")
                    }
                }
                if !health.recentWorkouts.isEmpty {
                    Section {
                        menuLink(title: "Recent workouts", count: health.recentWorkouts.count, symbol: "figure.run") {
                            WatchWorkoutListView(workouts: health.recentWorkouts)
                        }
                    } header: {
                        Label("Workouts", systemImage: "figure.run")
                    }
                }
                if !health.bodyMetrics.isEmpty {
                    Section {
                        menuLink(title: "Measurements", count: health.bodyMetrics.count, symbol: "figure.stand") {
                            WatchMetricListView(title: "Body", metrics: health.bodyMetrics)
                        }
                    } header: {
                        Label("Body", systemImage: "figure.stand")
                    }
                }
                if !health.vitalMetrics.isEmpty || health.didRefresh {
                    Section {
                        menuLink(title: "Measurements", count: vitalsAndSleepMetrics.count, symbol: "heart") {
                            WatchMetricListView(title: "Vitals & sleep", metrics: vitalsAndSleepMetrics)
                        }
                    } header: {
                        Label("Vitals & sleep", systemImage: "heart")
                    }
                }
                if health.didRefresh
                    && health.dailyMetrics.isEmpty
                    && health.recentWorkouts.isEmpty
                    && health.bodyMetrics.isEmpty
                    && health.vitalMetrics.isEmpty
                    && health.sleepHours == nil {
                    Section {
                        Label("No Health data found", systemImage: "heart.text.square")
                            .font(.footnote.weight(.medium))
                        Text("Check read access in Health on your iPhone, then refresh.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        Task { await health.connectAndRefresh() }
                    } label: {
                        if health.isLoading {
                            ProgressView()
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(health.isLoading || !health.isAvailable)
                    if !health.isAvailable {
                        Label("Health isn't available here", systemImage: "heart.slash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(health.statusMessage)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Button("Fix Health access") {
                        showingHealthAccessHelp = true
                    }
                    .font(.caption2)
                    .buttonStyle(.plain)
                }
            }
            .alert("Restore Health access", isPresented: $showingHealthAccessHelp) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("On your paired iPhone, open Health, tap your profile picture, then Apps & Services > Pulse Health. Turn on the data types you want, then return here and tap Refresh. Apple Health won't show the read-access prompt again after you deny it.")
            }
            .tint(.teal)
            .navigationTitle("Pulse Health")
            .task {
                await health.connectAndRefresh()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await health.connectAndRefresh() }
            }
        }
    }

    private func metricRow(title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 7) {
        Image(systemName: symbol)
            .font(.caption)
            .foregroundStyle(.teal)
            .frame(width: 16)
        Text(title)
            .font(.caption)
        Spacer(minLength: 3)
        Text(value)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private func menuLink<Destination: View>(
        title: String,
        count: Int,
        symbol: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(.teal)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.medium))
                    Text("\(count) items")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
            }
        }
    }

    private struct WatchMetricListView: View {
        let title: String
        let metrics: [HealthMetric]

        var body: some View {
            List {
                ForEach(metrics) { metric in
                    HStack(spacing: 5) {
                        Image(systemName: metric.symbol)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(metric.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(metric.value)
                                .font(.footnote.weight(.medium))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            }
            .navigationTitle(title)
        }
    }

    private struct WatchWorkoutListView: View {
        let workouts: [HealthWorkout]

        var body: some View {
            List {
                ForEach(workouts) { workout in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workout.activity)
                            .font(.footnote.weight(.medium))
                        Text(workout.summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Workouts")
        }
    }
}
