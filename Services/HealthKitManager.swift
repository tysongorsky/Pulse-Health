import Foundation
import HealthKit
import Observation

struct HealthMetric: Identifiable {
    let title: String
    let value: String
    let symbol: String
    let isDailyTotal: Bool
    let group: HealthMetricGroup

    var id: String { title }
}

enum HealthMetricGroup {
    case activity
    case nutrition
    case body
    case vitals
}

struct HealthHistoryPoint: Identifiable {
    let id = UUID()
    let date: Date
    let value: Double
    let formattedValue: String
}

enum SleepStage: String, CaseIterable, Identifiable {
    case core = "Core"
    case deep = "Deep"
    case rem = "REM"
    case awake = "Awake"
    case unspecified = "Asleep"
    case inBed = "In Bed"

    var id: String { rawValue }

    var countsAsSleep: Bool {
        self != .awake && self != .inBed
    }

    var priority: Int {
        switch self {
        case .awake: 0
        case .deep: 1
        case .rem: 2
        case .core: 3
        case .unspecified: 4
        case .inBed: 5
        }
    }
}

struct SleepSegment: Identifiable {
    let id = UUID()
    let stage: SleepStage
    let startDate: Date
    let endDate: Date

    var duration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }
}

struct SleepSummary {
    let startDate: Date
    let endDate: Date
    let asleepDuration: TimeInterval
    let inBedDuration: TimeInterval?
    let stageDurations: [SleepStage: TimeInterval]
    let segments: [SleepSegment]

    var sessionDuration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }

    var awakeDuration: TimeInterval {
        stageDurations[.awake, default: 0]
    }

    func duration(for stage: SleepStage) -> TimeInterval {
        stageDurations[stage, default: 0]
    }
}

struct HealthWorkout: Identifiable {
    let id: UUID
    let activity: String
    let startedAt: Date
    let duration: TimeInterval
    let energyKilocalories: Double?
    let distanceMeters: Double?

    var summary: String {
        var details = ["\(Int(duration / 60)) min"]
        if let energyKilocalories {
            details.append("\(Int(energyKilocalories)) kcal")
        }
        if let distanceMeters {
            details.append(String(format: "%.1f km", distanceMeters / 1_000))
        }
        return details.joined(separator: " · ")
    }
}

@MainActor
@Observable
final class HealthKitManager {
    private let store = HKHealthStore()
    private(set) var isAvailable = HKHealthStore.isHealthDataAvailable()
    private(set) var statusMessage = "Connect to Apple Health to load available data."
    private(set) var dailyMetrics: [HealthMetric] = []
    private(set) var appleHealthFoodCalories: Int?
    private(set) var appleHealthFoodCaloriesDate: Date?
    private(set) var bodyMetrics: [HealthMetric] = []
    private(set) var vitalMetrics: [HealthMetric] = []
    private(set) var recentWorkouts: [HealthWorkout] = []
    private(set) var sleepHours: Double?
    private(set) var sleepSummary: SleepSummary?
    private(set) var isLoading = false
    private(set) var didRefresh = false
    private var refreshRequestedWhileLoading = false

    private enum Aggregation: Equatable {
        case latest
        case today
    }

    func displayFoodCalories(diaryTotal: Int, for date: Date = .now) -> Int {
        guard let appleHealthFoodCalories,
              let appleHealthFoodCaloriesDate,
              Calendar.current.isDate(appleHealthFoodCaloriesDate, inSameDayAs: date) else {
            return diaryTotal
        }
        return max(diaryTotal, appleHealthFoodCalories)
    }

    private struct MetricSpec {
        let title: String
        let identifier: HKQuantityTypeIdentifier
        let unit: HKUnit
        let symbol: String
        let aggregation: Aggregation
        let format: (Double) -> String

        var group: HealthMetricGroup {
            if Self.nutritionIdentifiers.contains(identifier) { return .nutrition }
            if Self.bodyIdentifiers.contains(identifier) { return .body }
            return aggregation == .today ? .activity : .vitals
        }

        private static let nutritionIdentifiers: Set<HKQuantityTypeIdentifier> = [
            .dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal,
            .dietaryFiber, .dietarySugar, .dietarySodium, .dietaryCaffeine, .dietaryCholesterol,
            .dietaryPotassium, .dietaryCalcium, .dietaryIron, .dietaryVitaminC, .dietaryVitaminA,
            .dietaryVitaminD, .dietaryVitaminE, .dietaryVitaminK, .dietaryVitaminB6, .dietaryVitaminB12,
            .dietaryFolate, .dietaryMagnesium, .dietaryPhosphorus, .dietaryZinc, .dietarySelenium,
            .dietaryWater
        ]

        private static let bodyIdentifiers: Set<HKQuantityTypeIdentifier> = [
            .bodyMass, .height, .bodyMassIndex, .bodyFatPercentage, .leanBodyMass, .waistCircumference
        ]
    }

    private static let dailySpecs: [MetricSpec] = [
        .init(title: "Steps", identifier: .stepCount, unit: .count(), symbol: "figure.walk", aggregation: .today) {
            String(format: "%.0f", $0)
        },
        .init(title: "Active energy", identifier: .activeEnergyBurned, unit: .kilocalorie(), symbol: "flame", aggregation: .today) {
            String(format: "%.0f kcal", $0)
        },
        .init(title: "Resting energy", identifier: .basalEnergyBurned, unit: .kilocalorie(), symbol: "bed.double", aggregation: .today) {
            String(format: "%.0f kcal", $0)
        },
        .init(title: "Exercise", identifier: .appleExerciseTime, unit: .minute(), symbol: "figure.run", aggregation: .today) {
            String(format: "%.0f min", $0)
        },
        .init(title: "Move time", identifier: .appleMoveTime, unit: .minute(), symbol: "figure.mixed.cardio", aggregation: .today) {
            String(format: "%.0f min", $0)
        },
        .init(title: "Stand time", identifier: .appleStandTime, unit: .minute(), symbol: "figure.stand", aggregation: .today) {
            String(format: "%.0f min", $0)
        },
        .init(title: "Time in daylight", identifier: .timeInDaylight, unit: .minute(), symbol: "sun.max", aggregation: .today) {
            String(format: "%.0f min", $0)
        },
        .init(title: "Walking distance", identifier: .distanceWalkingRunning, unit: .meter(), symbol: "figure.walk.motion", aggregation: .today) {
            String(format: "%.2f km", $0 / 1_000)
        },
        .init(title: "Cycling distance", identifier: .distanceCycling, unit: .meter(), symbol: "bicycle", aggregation: .today) {
            String(format: "%.2f km", $0 / 1_000)
        },
        .init(title: "Flights climbed", identifier: .flightsClimbed, unit: .count(), symbol: "stairs", aggregation: .today) {
            String(format: "%.0f", $0)
        },
        .init(title: "Push count", identifier: .pushCount, unit: .count(), symbol: "figure.push", aggregation: .today) {
            String(format: "%.0f", $0)
        },
        .init(title: "Swimming distance", identifier: .distanceSwimming, unit: .meter(), symbol: "figure.pool.swim", aggregation: .today) {
            String(format: "%.2f km", $0 / 1_000)
        },
        .init(title: "Swimming strokes", identifier: .swimmingStrokeCount, unit: .count(), symbol: "figure.pool.swim", aggregation: .today) {
            String(format: "%.0f", $0)
        },
        .init(title: "Falls", identifier: .numberOfTimesFallen, unit: .count(), symbol: "figure.fall", aggregation: .today) {
            String(format: "%.0f", $0)
        },
        .init(title: "Dietary energy", identifier: .dietaryEnergyConsumed, unit: .kilocalorie(), symbol: "fork.knife", aggregation: .today) {
            String(format: "%.0f kcal", $0)
        },
        .init(title: "Protein", identifier: .dietaryProtein, unit: .gram(), symbol: "p.circle", aggregation: .today) {
            String(format: "%.1f g", $0)
        },
        .init(title: "Carbohydrates", identifier: .dietaryCarbohydrates, unit: .gram(), symbol: "c.circle", aggregation: .today) {
            String(format: "%.1f g", $0)
        },
        .init(title: "Fat", identifier: .dietaryFatTotal, unit: .gram(), symbol: "f.circle", aggregation: .today) {
            String(format: "%.1f g", $0)
        },
        .init(title: "Fiber", identifier: .dietaryFiber, unit: .gram(), symbol: "leaf", aggregation: .today) {
            String(format: "%.1f g", $0)
        },
        .init(title: "Sugar", identifier: .dietarySugar, unit: .gram(), symbol: "cube", aggregation: .today) {
            String(format: "%.1f g", $0)
        },
        .init(title: "Sodium", identifier: .dietarySodium, unit: .gramUnit(with: .milli), symbol: "takeoutbag.and.cup.and.straw", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Caffeine", identifier: .dietaryCaffeine, unit: .gramUnit(with: .milli), symbol: "cup.and.saucer", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Cholesterol", identifier: .dietaryCholesterol, unit: .gramUnit(with: .milli), symbol: "drop", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Potassium", identifier: .dietaryPotassium, unit: .gramUnit(with: .milli), symbol: "p.circle", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Calcium", identifier: .dietaryCalcium, unit: .gramUnit(with: .milli), symbol: "c.circle", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Iron", identifier: .dietaryIron, unit: .gramUnit(with: .milli), symbol: "i.circle", aggregation: .today) {
            String(format: "%.1f mg", $0)
        },
        .init(title: "Vitamin C", identifier: .dietaryVitaminC, unit: .gramUnit(with: .milli), symbol: "citrus", aggregation: .today) {
            String(format: "%.1f mg", $0)
        },
        .init(title: "Vitamin A", identifier: .dietaryVitaminA, unit: .gramUnit(with: .micro), symbol: "a.circle", aggregation: .today) {
            String(format: "%.0f mcg", $0)
        },
        .init(title: "Vitamin D", identifier: .dietaryVitaminD, unit: .gramUnit(with: .micro), symbol: "sun.max", aggregation: .today) {
            String(format: "%.1f mcg", $0)
        },
        .init(title: "Vitamin E", identifier: .dietaryVitaminE, unit: .gramUnit(with: .milli), symbol: "e.circle", aggregation: .today) {
            String(format: "%.1f mg", $0)
        },
        .init(title: "Vitamin K", identifier: .dietaryVitaminK, unit: .gramUnit(with: .micro), symbol: "k.circle", aggregation: .today) {
            String(format: "%.0f mcg", $0)
        },
        .init(title: "Vitamin B6", identifier: .dietaryVitaminB6, unit: .gramUnit(with: .milli), symbol: "b.circle", aggregation: .today) {
            String(format: "%.1f mg", $0)
        },
        .init(title: "Vitamin B12", identifier: .dietaryVitaminB12, unit: .gramUnit(with: .micro), symbol: "b.circle", aggregation: .today) {
            String(format: "%.1f mcg", $0)
        },
        .init(title: "Folate", identifier: .dietaryFolate, unit: .gramUnit(with: .micro), symbol: "leaf", aggregation: .today) {
            String(format: "%.0f mcg", $0)
        },
        .init(title: "Magnesium", identifier: .dietaryMagnesium, unit: .gramUnit(with: .milli), symbol: "m.circle", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Phosphorus", identifier: .dietaryPhosphorus, unit: .gramUnit(with: .milli), symbol: "p.circle", aggregation: .today) {
            String(format: "%.0f mg", $0)
        },
        .init(title: "Zinc", identifier: .dietaryZinc, unit: .gramUnit(with: .milli), symbol: "z.circle", aggregation: .today) {
            String(format: "%.1f mg", $0)
        },
        .init(title: "Selenium", identifier: .dietarySelenium, unit: .gramUnit(with: .micro), symbol: "s.circle", aggregation: .today) {
            String(format: "%.0f mcg", $0)
        },
        .init(title: "Water", identifier: .dietaryWater, unit: .literUnit(with: .milli), symbol: "drop", aggregation: .today) {
            String(format: "%.0f mL", $0)
        }
    ]

    private static let bodySpecs: [MetricSpec] = [
        .init(title: "Weight", identifier: .bodyMass, unit: .gramUnit(with: .kilo), symbol: "scalemass", aggregation: .latest) {
            String(format: "%.1f kg", $0)
        },
        .init(title: "Height", identifier: .height, unit: .meterUnit(with: .centi), symbol: "ruler", aggregation: .latest) {
            String(format: "%.1f cm", $0)
        },
        .init(title: "Body mass index", identifier: .bodyMassIndex, unit: .count(), symbol: "figure.stand", aggregation: .latest) {
            String(format: "%.1f", $0)
        },
        .init(title: "Body fat", identifier: .bodyFatPercentage, unit: .percent(), symbol: "percent", aggregation: .latest) {
            String(format: "%.1f%%", $0 * 100)
        },
        .init(title: "Lean body mass", identifier: .leanBodyMass, unit: .gramUnit(with: .kilo), symbol: "figure.arms.open", aggregation: .latest) {
            String(format: "%.1f kg", $0)
        },
        .init(title: "Waist circumference", identifier: .waistCircumference, unit: .meterUnit(with: .centi), symbol: "ruler", aggregation: .latest) {
            String(format: "%.1f cm", $0)
        }
    ]

    private static let vitalSpecs: [MetricSpec] = [
        .init(title: "Heart rate", identifier: .heartRate, unit: HKUnit.count().unitDivided(by: .minute()), symbol: "heart", aggregation: .latest) {
            String(format: "%.0f bpm", $0)
        },
        .init(title: "Resting heart rate", identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), symbol: "heart.text.square", aggregation: .latest) {
            String(format: "%.0f bpm", $0)
        },
        .init(title: "Walking heart rate average", identifier: .walkingHeartRateAverage, unit: HKUnit.count().unitDivided(by: .minute()), symbol: "heart", aggregation: .latest) {
            String(format: "%.0f bpm", $0)
        },
        .init(title: "Heart rate variability", identifier: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), symbol: "waveform.path.ecg", aggregation: .latest) {
            String(format: "%.0f ms", $0)
        },
        .init(title: "Respiratory rate", identifier: .respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), symbol: "lungs", aggregation: .latest) {
            String(format: "%.1f /min", $0)
        },
        .init(title: "Blood oxygen", identifier: .oxygenSaturation, unit: .percent(), symbol: "drop.fill", aggregation: .latest) {
            String(format: "%.0f%%", $0 * 100)
        },
        .init(title: "Body temperature", identifier: .bodyTemperature, unit: .degreeCelsius(), symbol: "thermometer.medium", aggregation: .latest) {
            String(format: "%.1f °C", $0)
        },
        .init(title: "Systolic pressure", identifier: .bloodPressureSystolic, unit: .millimeterOfMercury(), symbol: "waveform.path", aggregation: .latest) {
            String(format: "%.0f mmHg", $0)
        },
        .init(title: "Diastolic pressure", identifier: .bloodPressureDiastolic, unit: .millimeterOfMercury(), symbol: "waveform.path", aggregation: .latest) {
            String(format: "%.0f mmHg", $0)
        },
        .init(title: "Blood glucose", identifier: .bloodGlucose, unit: HKUnit(from: "mg/dL"), symbol: "drop", aggregation: .latest) {
            String(format: "%.0f mg/dL", $0)
        },
        .init(title: "Walking speed", identifier: .walkingSpeed, unit: .meter().unitDivided(by: .second()), symbol: "figure.walk.motion", aggregation: .latest) {
            String(format: "%.2f m/s", $0)
        },
        .init(title: "Step length", identifier: .walkingStepLength, unit: .meterUnit(with: .centi), symbol: "figure.walk", aggregation: .latest) {
            String(format: "%.1f cm", $0)
        },
        .init(title: "Walking asymmetry", identifier: .walkingAsymmetryPercentage, unit: .percent(), symbol: "figure.walk", aggregation: .latest) {
            String(format: "%.1f%%", $0 * 100)
        },
        .init(title: "Double support time", identifier: .walkingDoubleSupportPercentage, unit: .percent(), symbol: "figure.walk", aggregation: .latest) {
            String(format: "%.1f%%", $0 * 100)
        },
        .init(title: "Stair ascent speed", identifier: .stairAscentSpeed, unit: .meter().unitDivided(by: .second()), symbol: "stairs", aggregation: .latest) {
            String(format: "%.2f m/s", $0)
        },
        .init(title: "Stair descent speed", identifier: .stairDescentSpeed, unit: .meter().unitDivided(by: .second()), symbol: "stairs", aggregation: .latest) {
            String(format: "%.2f m/s", $0)
        },
        .init(
            title: "VO₂ max",
            identifier: .vo2Max,
            unit: .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .minute()),
            symbol: "lungs",
            aggregation: .latest
        ) {
            String(format: "%.1f mL/kg/min", $0)
        },
        .init(title: "Six-minute walk distance", identifier: .sixMinuteWalkTestDistance, unit: .meter(), symbol: "figure.walk", aggregation: .latest) {
            String(format: "%.0f m", $0)
        },
        .init(title: "Wrist temperature change", identifier: .appleSleepingWristTemperature, unit: .degreeCelsius(), symbol: "thermometer.medium", aggregation: .latest) {
            String(format: "%.1f °C", $0)
        }
    ]

    func connectAndRefresh() async {
        guard isAvailable else {
            statusMessage = "Apple Health is not available on this device."
            return
        }
        guard !isLoading else {
            refreshRequestedWhileLoading = true
            return
        }

        isLoading = true
        defer {
            isLoading = false
            if refreshRequestedWhileLoading {
                refreshRequestedWhileLoading = false
                Task { await connectAndRefresh() }
            }
        }
        do {
            var readTypes = Set<HKObjectType>(
                (Self.dailySpecs + Self.bodySpecs + Self.vitalSpecs).compactMap {
                    HKObjectType.quantityType(forIdentifier: $0.identifier)
                }
            )
            let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
            if let sleepType { readTypes.insert(sleepType) }
            readTypes.insert(HKObjectType.workoutType())
            try await store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            statusMessage = "Could not request Apple Health access: \(error.localizedDescription)"
            return
        }

        appleHealthFoodCalories = nil
        appleHealthFoodCaloriesDate = nil
        let dailyResult = await readMetrics(Self.dailySpecs)
        let bodyResult = await readMetrics(Self.bodySpecs)
        let vitalResult = await readMetrics(Self.vitalSpecs)
        dailyMetrics = dailyResult.metrics
        bodyMetrics = bodyResult.metrics
        vitalMetrics = vitalResult.metrics

        var errors = dailyResult.errors + bodyResult.errors + vitalResult.errors
        do {
            recentWorkouts = try await latestWorkouts()
        } catch {
            recentWorkouts = []
            errors.append("Workouts: \(error.localizedDescription)")
        }
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            do {
                sleepSummary = try await latestSleepSummary(for: sleepType)
                sleepHours = sleepSummary.map { $0.asleepDuration / 3600 }
            } catch {
                sleepSummary = nil
                sleepHours = nil
                errors.append("Sleep: \(error.localizedDescription)")
            }
        } else {
            sleepSummary = nil
            sleepHours = nil
        }

        if errors.isEmpty {
            statusMessage = "Health refreshed. Daily totals show today or the latest recorded day in the past 30 days."
        } else {
            statusMessage = "Some Health data could not be loaded: \(errors[0])"
        }
        didRefresh = true
    }

    private func readMetrics(_ specs: [MetricSpec]) async -> (metrics: [HealthMetric], errors: [String]) {
        var metrics: [HealthMetric] = []
        var errors: [String] = []
        for spec in specs {
            guard let type = HKObjectType.quantityType(forIdentifier: spec.identifier) else {
                continue
            }
            do {
                let formattedValue: String?
                switch spec.aggregation {
                case .latest:
                    formattedValue = try await latestQuantity(for: type, unit: spec.unit).map(spec.format)
                case .today:
                    if let total = try await latestDailyTotal(for: type, unit: spec.unit) {
                        if spec.identifier == .dietaryEnergyConsumed {
                            appleHealthFoodCalories = Int(total.value.rounded())
                            appleHealthFoodCaloriesDate = total.date
                        }
                        let dateSuffix = Calendar.current.isDateInToday(total.date)
                            ? ""
                            : " · \(total.date.formatted(date: .abbreviated, time: .omitted))"
                        formattedValue = spec.format(total.value) + dateSuffix
                    } else {
                        formattedValue = nil
                    }
                }
                if let formattedValue {
                    metrics.append(HealthMetric(
                        title: spec.title,
                        value: formattedValue,
                        symbol: spec.symbol,
                        isDailyTotal: spec.aggregation == .today,
                        group: spec.group
                    ))
                }
            } catch {
                metrics.append(HealthMetric(
                    title: spec.title,
                    value: "Unavailable",
                    symbol: spec.symbol,
                    isDailyTotal: spec.aggregation == .today,
                    group: spec.group
                ))
                errors.append("\(spec.title): \(error.localizedDescription)")
            }
        }
        return (metrics, errors)
    }

    func history(for metric: HealthMetric, days: Int) async throws -> [HealthHistoryPoint] {
        guard let spec = (Self.dailySpecs + Self.bodySpecs + Self.vitalSpecs)
            .first(where: { $0.title == metric.title }),
              let type = HKObjectType.quantityType(forIdentifier: spec.identifier) else {
            throw HealthDataError.unsupportedMetric
        }

        let now = Date.now
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let start = calendar.date(
            byAdding: .day,
            value: -max(1, days - 1),
            to: startOfToday
        ) ?? startOfToday
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return try await dailyHistory(for: type, spec: spec, predicate: predicate, start: start, end: now)
    }

    private func dailyHistory(
        for type: HKQuantityType,
        spec: MetricSpec,
        predicate: NSPredicate,
        start: Date,
        end: Date
    ) async throws -> [HealthHistoryPoint] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HealthHistoryPoint], Error>) in
            let options: HKStatisticsOptions = spec.aggregation == .today
                ? .cumulativeSum
                : .discreteAverage
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: options,
                anchorDate: Calendar.current.startOfDay(for: end),
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var points: [HealthHistoryPoint] = []
                collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                    let quantity = spec.aggregation == .today
                        ? statistics.sumQuantity()
                        : statistics.averageQuantity()
                    guard let quantity else { return }
                    let value = quantity.doubleValue(for: spec.unit)
                    points.append(HealthHistoryPoint(
                        date: statistics.startDate,
                        value: value,
                        formattedValue: spec.format(value)
                    ))
                }
                continuation.resume(returning: points)
            }
            store.execute(query)
        }
    }

    private func latestDailyTotal(for type: HKQuantityType, unit: HKUnit) async throws -> (value: Double, date: Date)? {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(value: Double, date: Date)?, Error>) in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: today,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var latestTotal: (value: Double, date: Date)?
                collection?.enumerateStatistics(from: start, to: now) { statistics, _ in
                    guard let quantity = statistics.sumQuantity() else { return }
                    latestTotal = (
                        quantity.doubleValue(for: unit),
                        statistics.startDate
                    )
                }
                continuation.resume(returning: latestTotal)
            }
            store.execute(query)
        }
    }

    private func latestQuantity(for type: HKQuantityType, unit: HKUnit) async throws -> Double? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, Error>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let sample = samples?.first as? HKQuantitySample
                continuation.resume(returning: sample?.quantity.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private func latestSleepSummary(for type: HKCategoryType) async throws -> SleepSummary? {
        let now = Date.now
        let start = now.addingTimeInterval(-36 * 60 * 60)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: [])
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<SleepSummary?, Error>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                let asleepValues: Set<Int> = [
                    HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                    HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue
                ]
                let validSamples = (samples as? [HKCategorySample] ?? [])
                    .filter { $0.endDate > $0.startDate }
                let sleepSamples = validSamples
                    .filter { asleepValues.contains($0.value) || $0.value == HKCategoryValueSleepAnalysis.awake.rawValue }
                    .sorted { $0.startDate < $1.startDate }

                var sessions: [[HKCategorySample]] = []
                var currentSession: [HKCategorySample] = []
                var sessionEnd: Date?
                for sample in sleepSamples {
                    if let sessionEnd, sample.startDate.timeIntervalSince(sessionEnd) > 90 * 60 {
                        sessions.append(currentSession)
                        currentSession.removeAll(keepingCapacity: true)
                    }
                    currentSession.append(sample)
                    sessionEnd = max(sessionEnd ?? sample.endDate, sample.endDate)
                }
                if !currentSession.isEmpty { sessions.append(currentSession) }
                guard let latestSession = sessions.last,
                      let sessionStart = latestSession.map(\.startDate).min(),
                      let latestEnd = latestSession.map(\.endDate).max(),
                      latestEnd > sessionStart else {
                    continuation.resume(returning: nil)
                    return
                }

                let clippedSamples = validSamples.compactMap { sample -> (stage: SleepStage, start: Date, end: Date)? in
                    guard let stage = Self.sleepStage(for: sample.value) else { return nil }
                    let clippedStart = max(sessionStart, sample.startDate)
                    let clippedEnd = min(latestEnd, sample.endDate)
                    guard clippedEnd > clippedStart else { return nil }
                    return (stage, clippedStart, clippedEnd)
                }
                let inBedIntervals = validSamples
                    .filter { $0.value == HKCategoryValueSleepAnalysis.inBed.rawValue }
                    .compactMap { sample -> DateInterval? in
                        let clippedStart = max(sessionStart, sample.startDate)
                        let clippedEnd = min(latestEnd, sample.endDate)
                        return clippedEnd > clippedStart
                            ? DateInterval(start: clippedStart, end: clippedEnd)
                            : nil
                    }
                    .sorted { $0.start < $1.start }
                var inBedDuration: TimeInterval = 0
                var inBedEnd: Date?
                for interval in inBedIntervals {
                    if let previousEnd = inBedEnd {
                        if interval.end > previousEnd {
                            inBedDuration += interval.end.timeIntervalSince(max(interval.start, previousEnd))
                            inBedEnd = interval.end
                        }
                    } else {
                        inBedDuration += interval.duration
                        inBedEnd = interval.end
                    }
                }
                let boundaries = Set([sessionStart, latestEnd] + clippedSamples.flatMap { [$0.start, $0.end] })
                    .sorted()
                var segments: [SleepSegment] = []
                for (intervalStart, intervalEnd) in zip(boundaries, boundaries.dropFirst()) {
                    guard intervalEnd > intervalStart,
                          let sample = clippedSamples
                            .filter({ $0.start < intervalEnd && $0.end > intervalStart })
                            .min(by: { $0.stage.priority < $1.stage.priority }) else {
                        continue
                    }
                    if let last = segments.last,
                       last.stage == sample.stage,
                       last.endDate == intervalStart {
                        segments[segments.count - 1] = SleepSegment(
                            stage: sample.stage,
                            startDate: last.startDate,
                            endDate: intervalEnd
                        )
                    } else {
                        segments.append(SleepSegment(
                            stage: sample.stage,
                            startDate: intervalStart,
                            endDate: intervalEnd
                        ))
                    }
                }
                var stageDurations: [SleepStage: TimeInterval] = [:]
                for segment in segments {
                    stageDurations[segment.stage, default: 0] += segment.duration
                }
                let asleepDuration = SleepStage.allCases
                    .filter(\.countsAsSleep)
                    .reduce(0) { $0 + stageDurations[$1, default: 0] }
                guard asleepDuration > 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: SleepSummary(
                    startDate: sessionStart,
                    endDate: latestEnd,
                    asleepDuration: asleepDuration,
                    inBedDuration: inBedDuration > 0 ? inBedDuration : nil,
                    stageDurations: stageDurations,
                    segments: segments
                ))
            }
            store.execute(query)
        }
    }

    nonisolated private static func sleepStage(for value: Int) -> SleepStage? {
        if value == HKCategoryValueSleepAnalysis.inBed.rawValue { return .inBed }
        if value == HKCategoryValueSleepAnalysis.awake.rawValue { return .awake }
        if value == HKCategoryValueSleepAnalysis.asleepCore.rawValue { return .core }
        if value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue { return .deep }
        if value == HKCategoryValueSleepAnalysis.asleepREM.rawValue { return .rem }
        if value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue { return .unspecified }
        return nil
    }

    private func latestWorkouts() async throws -> [HealthWorkout] {
        let now = Date.now
        let start = now.addingTimeInterval(-30 * 24 * 60 * 60)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HealthWorkout], Error>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 5,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let workouts = (samples as? [HKWorkout] ?? []).map { workout in
                    HealthWorkout(
                        id: workout.uuid,
                        activity: Self.activityName(for: workout.workoutActivityType),
                        startedAt: workout.startDate,
                        duration: workout.duration,
                        energyKilocalories: energyType.flatMap {
                            workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .kilocalorie())
                        },
                        distanceMeters: workout.totalDistance?.doubleValue(for: .meter())
                    )
                }
                continuation.resume(returning: workouts)
            }
            store.execute(query)
        }
    }

    nonisolated private static func activityName(for type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .hiking: "Hiking"
        case .yoga: "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .dance: "Dance"
        case .soccer: "Soccer"
        case .tennis: "Tennis"
        default: "Workout"
        }
    }

    func saveFoodNutrition(
        calories: Int,
        protein: Double,
        carbohydrates: Double,
        fat: Double,
        foodName: String,
        at date: Date = .now
    ) async throws {
        guard isAvailable else { throw HealthKitWriteError.unavailable }
        guard calories > 0,
              protein.isFinite, protein >= 0,
              carbohydrates.isFinite, carbohydrates >= 0,
              fat.isFinite, fat >= 0 else {
            throw HealthKitWriteError.invalidNutrition
        }
        guard let energy = HKObjectType.quantityType(forIdentifier: .dietaryEnergyConsumed),
              let proteinType = HKObjectType.quantityType(forIdentifier: .dietaryProtein),
              let carbohydratesType = HKObjectType.quantityType(forIdentifier: .dietaryCarbohydrates),
              let fatType = HKObjectType.quantityType(forIdentifier: .dietaryFatTotal) else {
            throw HealthKitWriteError.unsupportedDataTypes
        }

        let metadata = [HKMetadataKeyFoodType: foodName]
        var samples: [HKObject] = [
            HKQuantitySample(
                type: energy,
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(calories)),
                start: date,
                end: date,
                metadata: metadata
            )
        ]
        for (type, amount) in [(proteinType, protein), (carbohydratesType, carbohydrates), (fatType, fat)] where amount > 0 {
            samples.append(HKQuantitySample(
                type: type,
                quantity: HKQuantity(unit: .gram(), doubleValue: amount),
                start: date,
                end: date,
                metadata: metadata
            ))
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            store.requestAuthorization(toShare: [energy, proteinType, carbohydratesType, fatType], read: []) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: HealthKitWriteError.authorizationFailed)
                } else {
                    continuation.resume()
                }
            }
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            store.save(samples) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: HealthKitWriteError.saveFailed)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private enum HealthKitWriteError: LocalizedError {
        case unavailable
        case invalidNutrition
        case unsupportedDataTypes
        case authorizationFailed
        case saveFailed

        var errorDescription: String? {
            switch self {
            case .unavailable:
                "Apple Health is not available on this device."
            case .invalidNutrition:
                "Enter valid nutrition values and a calorie amount greater than zero to save it to Apple Health."
            case .unsupportedDataTypes:
                "This device does not support the requested nutrition data types."
            case .authorizationFailed:
                "Apple Health authorization could not be completed."
            case .saveFailed:
                "Apple Health did not save this food entry."
            }
        }
    }

    private enum HealthDataError: LocalizedError {
        case unsupportedMetric

        var errorDescription: String? {
            "History is not available for this Health metric."
        }
    }
}
