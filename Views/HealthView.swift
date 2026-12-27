import SwiftUI

struct HealthView: View {
    let health: HealthKitManager
    let oura: OuraManager
    let account: SupabaseManager
    let foodEntries: [FoodEntry]
    private var todayFoodEntries: [FoodEntry] {
        foodEntries.filter { Calendar.current.isDateInToday($0.loggedAt) }
    }

    private var todayFoodCalories: Int {
        health.displayFoodCalories(
            diaryTotal: todayFoodEntries.reduce(0) { $0 + $1.calories }
        )
    }

    private var hasHealthData: Bool {
        !health.dailyMetrics.isEmpty
            || !health.recentWorkouts.isEmpty
            || !health.bodyMetrics.isEmpty
            || !health.vitalMetrics.isEmpty
            || health.sleepHours != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(oura.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if oura.isConnected {
                        ForEach(OuraMetricGroup.allCases) { group in
                            let groupMetrics = oura.metrics.filter { $0.group == group }
                            if !groupMetrics.isEmpty {
                                DisclosureGroup {
                                    ForEach(groupMetrics) { metric in
                                        HStack(spacing: 12) {
                                            Image(systemName: group.symbol)
                                                .foregroundStyle(.secondary)
                                                .frame(width: 24)
                                                .accessibilityHidden(true)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(metric.title)
                                                Text(metric.day)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer(minLength: 8)
                                            Text(metric.value)
                                                .font(.subheadline.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                                .multilineTextAlignment(.trailing)
                                        }
                                    }
                                } label: {
                                    Label("\(group.rawValue) · \(groupMetrics.count)", systemImage: group.symbol)
                                }
                            }
                        }

                        Button {
                            Task { await oura.refresh() }
                        } label: {
                            HStack {
                                if oura.isLoading {
                                    ProgressView()
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text(oura.isLoading ? "Refreshing…" : "Refresh Oura data")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .disabled(oura.isLoading)
                    } else {
                        Text("Connect your ring account to view readiness, sleep stages, activity, heart rate, workouts, blood oxygen, and other available Oura metrics.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button {
                            Task { await oura.connect(account: account) }
                        } label: {
                            HStack {
                                if oura.isLoading {
                                    ProgressView()
                                } else {
                                    Image(systemName: "circle.hexagongrid")
                                }
                                Text(oura.isLoading ? "Connecting…" : "Connect Oura Ring")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(oura.isLoading)
                    }
                } header: {
                    Label("Oura Ring", systemImage: "circle.hexagongrid")
                } footer: {
                    Text("Oura data is read directly from Oura with your permission and stays on this device. Some metrics depend on your ring, subscription, sync status, and the permissions you approve.")
                }

                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(todayFoodCalories.formatted())
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text("kcal")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(todayFoodEntries.count) \(todayFoodEntries.count == 1 ? "food" : "foods")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 0) {
                        foodMacroSummary("Protein", grams: todayFoodEntries.reduce(0) { $0 + $1.protein })
                        Spacer(minLength: 12)
                        foodMacroSummary("Carbs", grams: todayFoodEntries.reduce(0) { $0 + $1.carbohydrates })
                        Spacer(minLength: 12)
                        foodMacroSummary("Fat", grams: todayFoodEntries.reduce(0) { $0 + $1.fat })
                    }
                } header: {
                    Label("Food diary · today", systemImage: "fork.knife")
                } footer: {
                    Text("Calories use your Pulse diary total or a higher Apple Health total when available. Foods shared with Apple Health are not counted twice.")
                }

                if health.didRefresh && !hasHealthData {
                    ContentUnavailableView(
                        "No Health data found",
                        systemImage: "heart",
                        description: Text("No readable samples were found today or in the past 30 days. If you expected data, check Pulse Health's read access in Health > profile > Apps & Services.")
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                let activityMetrics = health.dailyMetrics.filter { $0.group == .activity }
                if !activityMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(activityMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Activity · \(activityMetrics.count)", systemImage: "figure.run")
                    }
                }

                let nutritionMetrics = health.dailyMetrics.filter { $0.group == .nutrition }
                if !nutritionMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(nutritionMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Nutrition · \(nutritionMetrics.count)", systemImage: "leaf")
                    }
                }

                if !health.recentWorkouts.isEmpty {
                    DisclosureGroup {
                        ForEach(health.recentWorkouts) { workout in
                            NavigationLink {
                                HealthWorkoutDetailView(workout: workout)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "figure.run")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(workout.activity)
                                        Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Text(workout.summary)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                        }
                    } label: {
                        Label("Recent workouts · \(health.recentWorkouts.count)", systemImage: "figure.run")
                    }
                }

                if !health.bodyMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(health.bodyMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Body · \(health.bodyMetrics.count)", systemImage: "figure.stand")
                    }
                }

                if !health.vitalMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(health.vitalMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Vitals · \(health.vitalMetrics.count)", systemImage: "heart")
                    }
                }

                if let sleepSummary = health.sleepSummary {
                    DisclosureGroup {
                        NavigationLink {
                            SleepDetailView(summary: sleepSummary)
                        } label: {
                            HStack {
                                Label("Sleep details", systemImage: "moon.zzz")
                                Spacer()
                                Text(String(format: "%.1f hr", sleepSummary.asleepDuration / 3600))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } label: {
                        Label(
                            "Sleep · \(String(format: "%.1f hr", sleepSummary.asleepDuration / 3600))",
                            systemImage: "moon.zzz"
                        )
                    }
                }

                if health.didRefresh {
                    DisclosureGroup {
                        Text("New food nutrition is shared with Apple Health by default after you approve write access. You can turn sharing off while logging food; existing diary entries are not backfilled.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Health information is for general wellness and is not medical advice.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("About Health data", systemImage: "info.circle")
                    }
                }

                Section {
                    Text(health.statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !health.isAvailable {
                        Label("Apple Health is not available on this device.", systemImage: "heart.slash")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await health.connectAndRefresh() }
                    } label: {
                        HStack {
                            if health.isLoading {
                                ProgressView()
                            } else {
                                Image(systemName: health.didRefresh ? "arrow.clockwise" : "heart")
                            }
                            Text(health.isLoading
                                 ? "Refreshing…"
                                 : health.didRefresh ? "Refresh Health data" : "Connect Apple Health")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(health.isLoading || !health.isAvailable)
                } header: {
                    Text("Apple Health")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Health")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await health.connectAndRefresh()
            }
        }
        .tint(PulsePalette.indigo)
    }

    private func metricRow(_ metric: HealthMetric) -> some View {
        NavigationLink {
            HealthMetricDetailView(metric: metric, health: health)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: metric.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(metric.title)
                Spacer(minLength: 8)
                Text(metric.value)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func foodMacroSummary(_ title: String, grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(grams, specifier: "%.1f") g")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
            Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
