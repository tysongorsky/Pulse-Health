import Charts
import SwiftUI
import SwiftData

private struct FoodDayTotal: Identifiable {
    let date: Date
    let calories: Int

    var id: Date { date }
}

struct TodayView: View {
    @AppStorage("dailyCalorieGoal") private var dailyCalorieGoal = 0

    let health: HealthKitManager
    let entries: [FoodEntry]
    var onLogFood: () -> Void = {}

    private var todayEntries: [FoodEntry] {
        entries.filter { Calendar.current.isDateInToday($0.loggedAt) }
    }

    private var todayCalories: Int {
        health.displayFoodCalories(
            diaryTotal: todayEntries.reduce(0) { $0 + $1.calories }
        )
    }

    private var weeklyFoodTotals: [FoodDayTotal] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset - 6, to: today) else {
                return nil
            }
            let diaryTotal = entries
                .filter { calendar.isDate($0.loggedAt, inSameDayAs: date) }
                .reduce(0) { $0 + $1.calories }
            let calories = calendar.isDateInToday(date)
                ? health.displayFoodCalories(diaryTotal: diaryTotal, for: date)
                : diaryTotal
            return FoodDayTotal(date: date, calories: calories)
        }
    }

    private var featuredActivityTitles: Set<String> {
        ["Steps", "Active energy", "Exercise", "Walking distance", "Flights climbed"]
    }

    private var featuredActivity: [HealthMetric] {
        health.dailyMetrics.filter {
            $0.group == .activity && featuredActivityTitles.contains($0.title)
        }
    }

    private var stepsMetric: HealthMetric? {
        featuredActivity.first { $0.title == "Steps" }
    }

    private var additionalActivityMetrics: [HealthMetric] {
        health.dailyMetrics.filter {
            $0.group == .activity && !featuredActivityTitles.contains($0.title)
        }
    }

    private var nutritionMetrics: [HealthMetric] {
        health.dailyMetrics.filter { $0.group == .nutrition }
    }

    private var hasHealthData: Bool {
        !health.dailyMetrics.isEmpty
            || !health.recentWorkouts.isEmpty
            || !health.bodyMetrics.isEmpty
            || !health.vitalMetrics.isEmpty
            || health.sleepSummary != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(todayCalories.formatted())
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(PulsePalette.indigo)
                            Text("kcal today")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label("\(todayEntries.count)", systemImage: "fork.knife")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(PulsePalette.violet)
                        }

                        if dailyCalorieGoal > 0 {
                            ProgressView(
                                value: min(Double(todayCalories) / Double(dailyCalorieGoal), 1)
                            ) {
                                Text("Daily target")
                                    .font(.caption.weight(.medium))
                            } currentValueLabel: {
                                Text("\(todayCalories.formatted()) of \(dailyCalorieGoal.formatted()) kcal")
                                    .monospacedDigit()
                                    .font(.caption)
                            }
                            .tint(PulsePalette.mint)
                        }

                        HStack(spacing: 0) {
                            macroSummary("Protein", grams: todayEntries.reduce(0) { $0 + $1.protein })
                            Spacer(minLength: 12)
                            macroSummary("Carbs", grams: todayEntries.reduce(0) { $0 + $1.carbohydrates })
                            Spacer(minLength: 12)
                            macroSummary("Fat", grams: todayEntries.reduce(0) { $0 + $1.fat })
                        }
                        .padding(.top, 4)
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(PulsePalette.indigo.opacity(0.12))
                                .frame(height: 1)
                                .offset(y: -8)
                        }

                        Button(action: onLogFood) {
                            Label("Log food", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                            .buttonStyle(.borderedProminent)
                            .tint(PulsePalette.indigo)
                    }
                    .padding(18)
                    .background(PulsePalette.softGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } header: {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                }

                DisclosureGroup {
                    Chart(weeklyFoodTotals) { day in
                        BarMark(
                            x: .value("Day", day.date, unit: .day),
                            y: .value("Calories logged", day.calories)
                        )
                        .foregroundStyle(PulsePalette.indigo.opacity(
                            Calendar.current.isDateInToday(day.date) ? 1 : 0.35
                        ))
                        .cornerRadius(4)
                    }
                    .chartLegend(.hidden)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.narrow))
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .frame(height: 120)
                    .accessibilityLabel("Calories logged each day over the last seven days")

                    Text("Daily calories from your Pulse diary and Apple Health.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Food · last 7 days", systemImage: "fork.knife")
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

                if !featuredActivity.isEmpty {
                    DisclosureGroup {
                        ForEach(featuredActivity) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        HStack {
                            Label(
                                stepsMetric == nil ? "Activity" : "Steps",
                                systemImage: stepsMetric?.symbol ?? "figure.run"
                            )
                            Spacer()
                            if let stepsMetric {
                                Text(stepsMetric.value)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !nutritionMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(nutritionMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Apple Health nutrition · \(nutritionMetrics.count)", systemImage: "leaf")
                    }
                }

                if !additionalActivityMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(additionalActivityMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("More activity · \(additionalActivityMetrics.count)", systemImage: "chart.bar")
                    }
                }

                if !health.bodyMetrics.isEmpty {
                    DisclosureGroup {
                        ForEach(health.bodyMetrics) { metric in
                            metricRow(metric)
                        }
                    } label: {
                        Label("Body measurements · \(health.bodyMetrics.count)", systemImage: "figure.stand")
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

                if let summary = health.sleepSummary {
                    Section {
                        NavigationLink {
                            SleepDetailView(summary: summary)
                        } label: {
                            HStack {
                                Label("Sleep details", systemImage: "moon.zzz")
                                Spacer()
                                Text(String(format: "%.1f hr", summary.asleepDuration / 3600))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Label("Sleep", systemImage: "moon.zzz")
                    }
                }

                if !health.recentWorkouts.isEmpty {
                    DisclosureGroup {
                        ForEach(health.recentWorkouts) { workout in
                            NavigationLink {
                                HealthWorkoutDetailView(workout: workout)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(workout.activity)
                                        .foregroundStyle(.primary)
                                    Text("\(workout.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(workout.summary)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } label: {
                        Label("Recent workouts · \(health.recentWorkouts.count)", systemImage: "figure.run")
                    }
                }

                if health.didRefresh {
                    Section {
                        Text("Health information is for general wellness and is not medical advice.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        Image(systemName: health.didRefresh ? "heart.fill" : "heart")
                            .foregroundStyle(.teal)
                        Text(health.statusMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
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
                    }
                    .buttonStyle(.bordered)
                    .disabled(health.isLoading || !health.isAvailable)
                } header: {
                    Text("Apple Health")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await health.connectAndRefresh()
            }
        }
        .tint(PulsePalette.indigo)
    }

    private func macroSummary(_ title: String, grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(grams, specifier: "%.1f") g")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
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
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(metric.value)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}
