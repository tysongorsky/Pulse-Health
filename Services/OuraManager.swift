import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import UIKit

enum OuraMetricGroup: String, CaseIterable, Identifiable {
    case readiness = "Readiness"
    case sleep = "Sleep"
    case activity = "Activity"
    case heart = "Heart rate"
    case workouts = "Workouts"
    case sessions = "Sessions"
    case other = "Other health"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .readiness: "waveform.path.ecg"
        case .sleep: "moon.zzz"
        case .activity: "figure.run"
        case .heart: "heart"
        case .workouts: "dumbbell"
        case .sessions: "figure.mind.and.body"
        case .other: "lungs"
        }
    }
}

struct OuraMetric: Identifiable {
    let group: OuraMetricGroup
    let title: String
    let value: String
    let day: String

    var id: String { "\(group.id)-\(day)-\(title)" }
}

@MainActor
@Observable
final class OuraManager {
    private(set) var isConnected = false
    private(set) var isLoading = false
    private(set) var statusMessage = "Connect your Oura account to view ring data."
    private(set) var metrics: [OuraMetric] = []
    private(set) var lastUpdated: Date?

    private let authorizer = OuraAuthorizer()
    private let clientID = Bundle.main.object(forInfoDictionaryKey: "OURA_CLIENT_ID") as? String ?? ""
    private var credential: OuraCredential?

    init() {
        do {
            credential = try OuraCredentialStore.load()
            if let credential, credential.expiresAt > .now {
                isConnected = true
                statusMessage = "Oura is connected."
            } else if credential != nil {
                try OuraCredentialStore.delete()
                credential = nil
                statusMessage = "Oura access expired. Reconnect to continue syncing."
            }
        } catch {
            statusMessage = "Could not read the saved Oura connection: \(error.localizedDescription)"
        }
    }

    func connect(account: SupabaseManager) async {
        let clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            statusMessage = "Oura sign-in is temporarily unavailable."
            return
        }

        isLoading = true
        statusMessage = "Waiting for Oura authorization…"
        defer { isLoading = false }

        do {
            let grant = try await authorizer.authorize(clientID: clientID)
            let token = try await account.exchangeOuraAuthorizationCode(
                code: grant.code,
                codeVerifier: grant.codeVerifier
            )
            let newCredential = OuraCredential(
                accessToken: token.accessToken,
                expiresAt: .now.addingTimeInterval(TimeInterval(token.expiresIn))
            )
            try OuraCredentialStore.save(newCredential)
            credential = newCredential
            isConnected = true
            isLoading = false
            await refresh()
        } catch {
            statusMessage = "Oura connection failed: \(error.localizedDescription)"
        }
    }

    func refresh() async {
        guard let credential, credential.expiresAt > .now else {
            isConnected = false
            statusMessage = "Oura access expired. Reconnect to continue syncing."
            return
        }
        guard !isLoading else { return }

        isLoading = true
        statusMessage = "Loading Oura data…"
        defer { isLoading = false }

        let dates = OuraDateWindow()
        do {
            let activity = try await fetchSafely(OuraActivity.self, endpoint: "daily_activity", dates: dates.daily)
            let readiness = try await fetchSafely(OuraReadiness.self, endpoint: "daily_readiness", dates: dates.daily)
            let dailySleep = try await fetchSafely(OuraDailySleep.self, endpoint: "daily_sleep", dates: dates.daily)
            let sleep = try await fetchSafely(OuraSleep.self, endpoint: "sleep", dates: dates.daily)
            let stress = try await fetchSafely(OuraStress.self, endpoint: "daily_stress", dates: dates.daily)
            let spo2 = try await fetchSafely(OuraSpO2.self, endpoint: "daily_spo2", dates: dates.daily)
            let resilience = try await fetchSafely(OuraResilience.self, endpoint: "daily_resilience", dates: dates.daily)
            let cardiovascularAge = try await fetchSafely(
                OuraCardiovascularAge.self,
                endpoint: "daily_cardiovascular_age",
                dates: dates.daily
            )
            let vo2Max = try await fetchSafely(OuraVO2Max.self, endpoint: "vO2_max", dates: dates.daily)
            let workouts = try await fetchSafely(OuraWorkout.self, endpoint: "workout", dates: dates.daily)
            let sessions = try await fetchSafely(OuraSession.self, endpoint: "session", dates: dates.daily)
            let heartRate = try await fetchHeartRate(since: dates.heartRateStart)

            metrics = makeMetrics(
                activity: activity.records,
                readiness: readiness.records,
                dailySleep: dailySleep.records,
                sleep: sleep.records,
                stress: stress.records,
                spo2: spo2.records,
                resilience: resilience.records,
                cardiovascularAge: cardiovascularAge.records,
                vo2Max: vo2Max.records,
                workouts: workouts.records,
                sessions: sessions.records,
                heartRate: heartRate.records
            )
            lastUpdated = .now

            let failures = [
                activity.failure, readiness.failure, dailySleep.failure, sleep.failure,
                stress.failure, spo2.failure, resilience.failure, cardiovascularAge.failure,
                vo2Max.failure, workouts.failure, sessions.failure, heartRate.failure
            ].compactMap { $0 }
            if failures.isEmpty, let lastUpdated {
                statusMessage = "Oura data updated \(lastUpdated.formatted(date: .omitted, time: .shortened))."
            } else {
                statusMessage = "Some Oura data could not be loaded: \(failures.joined(separator: ", ")). Check the approved data permissions, your Oura subscription, and try again."
            }
        } catch OuraAPIError.unauthorized {
            self.credential = nil
            isConnected = false
            metrics = []
            do {
                try OuraCredentialStore.delete()
                statusMessage = "Oura access expired or was revoked. Reconnect your account."
            } catch {
                statusMessage = "Oura access expired or was revoked, and its saved token could not be removed: \(error.localizedDescription)"
            }
        } catch {
            statusMessage = "Could not refresh Oura data: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        do {
            try OuraCredentialStore.delete()
            credential = nil
            isConnected = false
            metrics = []
            lastUpdated = nil
            statusMessage = "Oura disconnected. Its access token was removed from this device."
        } catch {
            statusMessage = "Could not remove the saved Oura access token: \(error.localizedDescription)"
        }
    }

    private func fetchSafely<Record: Decodable>(
        _ type: Record.Type,
        endpoint: String,
        dates: [URLQueryItem]
    ) async throws -> OuraEndpointResult<Record> {
        do {
            return OuraEndpointResult(records: try await fetch(type, endpoint: endpoint, queryItems: dates), failure: nil)
        } catch OuraAPIError.unauthorized {
            throw OuraAPIError.unauthorized
        } catch {
            return OuraEndpointResult(records: [], failure: "\(endpoint) (\(error.localizedDescription))")
        }
    }

    private func fetchHeartRate(since startDate: Date) async throws -> OuraEndpointResult<OuraHeartRate> {
        let formatter = ISO8601DateFormatter()
        let queryItems = [
            URLQueryItem(name: "start_datetime", value: formatter.string(from: startDate)),
            URLQueryItem(name: "end_datetime", value: formatter.string(from: .now))
        ]
        return try await fetchSafely(OuraHeartRate.self, endpoint: "heartrate", dates: queryItems)
    }

    private func fetch<Record: Decodable>(
        _ type: Record.Type,
        endpoint: String,
        queryItems: [URLQueryItem]
    ) async throws -> [Record] {
        guard let credential else { throw OuraAPIError.unauthorized }
        var records: [Record] = []
        var nextToken: String?
        var seenTokens = Set<String>()

        repeat {
            guard var components = URLComponents(string: "https://api.ouraring.com/v2/usercollection/\(endpoint)") else {
                throw OuraAPIError.invalidURL
            }
            var items = queryItems
            if let nextToken {
                guard seenTokens.insert(nextToken).inserted else { throw OuraAPIError.repeatedPage }
                items.append(URLQueryItem(name: "next_token", value: nextToken))
            }
            components.queryItems = items
            guard let url = components.url else { throw OuraAPIError.invalidURL }

            var request = URLRequest(url: url)
            request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("PulseHealth/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw OuraAPIError.invalidResponse }
            guard response.statusCode != 401 else { throw OuraAPIError.unauthorized }
            guard (200..<300).contains(response.statusCode) else {
                throw OuraAPIError.httpStatus(response.statusCode)
            }

            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let page = try decoder.decode(OuraPage<Record>.self, from: data)
            records.append(contentsOf: page.data)
            nextToken = page.nextToken
        } while nextToken != nil

        return records
    }

    private func makeMetrics(
        activity: [OuraActivity],
        readiness: [OuraReadiness],
        dailySleep: [OuraDailySleep],
        sleep: [OuraSleep],
        stress: [OuraStress],
        spo2: [OuraSpO2],
        resilience: [OuraResilience],
        cardiovascularAge: [OuraCardiovascularAge],
        vo2Max: [OuraVO2Max],
        workouts: [OuraWorkout],
        sessions: [OuraSession],
        heartRate: [OuraHeartRate]
    ) -> [OuraMetric] {
        var result: [OuraMetric] = []
        func add(_ group: OuraMetricGroup, _ title: String, _ value: String?, _ day: String?) {
            guard let value, let day else { return }
            result.append(OuraMetric(group: group, title: title, value: value, day: day))
        }

        for item in readiness {
            add(.readiness, "Readiness score", item.score.map { "\($0) / 100" }, item.day)
            add(.readiness, "Temperature deviation", item.temperatureDeviation.map { String(format: "%+.1f °C", $0) }, item.day)
            add(.readiness, "Temperature trend", item.temperatureTrendDeviation.map { String(format: "%+.1f °C", $0) }, item.day)
            if let contributors = item.contributors {
                add(.readiness, "HRV balance contribution", contributors.hrvBalance.map(String.init), item.day)
                add(.readiness, "Resting heart-rate contribution", contributors.restingHeartRate.map(String.init), item.day)
                add(.readiness, "Recovery index contribution", contributors.recoveryIndex.map(String.init), item.day)
                add(.readiness, "Previous-night contribution", contributors.previousNight.map(String.init), item.day)
                add(.readiness, "Sleep balance contribution", contributors.sleepBalance.map(String.init), item.day)
                add(.readiness, "Sleep regularity contribution", contributors.sleepRegularity.map(String.init), item.day)
                add(.readiness, "Activity balance contribution", contributors.activityBalance.map(String.init), item.day)
                add(.readiness, "Previous-day activity contribution", contributors.previousDayActivity.map(String.init), item.day)
                add(.readiness, "Body temperature contribution", contributors.bodyTemperature.map(String.init), item.day)
            }
        }
        for item in dailySleep {
            add(.sleep, "Sleep score", item.score.map { "\($0) / 100" }, item.day)
            if let contributors = item.contributors {
                add(.sleep, "Deep-sleep contribution", contributors.deepSleep.map(String.init), item.day)
                add(.sleep, "REM-sleep contribution", contributors.remSleep.map(String.init), item.day)
                add(.sleep, "Efficiency contribution", contributors.efficiency.map(String.init), item.day)
                add(.sleep, "Latency contribution", contributors.latency.map(String.init), item.day)
                add(.sleep, "Restfulness contribution", contributors.restfulness.map(String.init), item.day)
                add(.sleep, "Timing contribution", contributors.timing.map(String.init), item.day)
                add(.sleep, "Total-sleep contribution", contributors.totalSleep.map(String.init), item.day)
            }
        }
        for item in sleep {
            let day = item.day ?? item.bedtimeStart ?? "Unknown date"
            add(.sleep, "Total sleep", item.totalSleepDuration.map(Self.formatHours), day)
            add(.sleep, "Deep sleep", item.deepSleepDuration.map(Self.formatHours), day)
            add(.sleep, "REM sleep", item.remSleepDuration.map(Self.formatHours), day)
            add(.sleep, "Light sleep", item.lightSleepDuration.map(Self.formatHours), day)
            add(.sleep, "Awake", item.awakeTime.map(Self.formatHours), day)
            add(.sleep, "Sleep efficiency", item.efficiency.map { "\($0)%" }, day)
            add(.sleep, "Average heart rate", item.averageHeartRate.map { "\(Int($0.rounded())) bpm" }, day)
            add(.sleep, "Lowest heart rate", item.lowestHeartRate.map { "\($0) bpm" }, day)
            add(.sleep, "Average HRV", item.averageHrv.map { "\($0) ms" }, day)
            add(.sleep, "Average breathing rate", item.averageBreath.map { String(format: "%.1f / min", $0) }, day)
            add(.sleep, "Restless periods", item.restlessPeriods.map(String.init), day)
        }
        for item in activity {
            add(.activity, "Activity score", item.score.map { "\($0) / 100" }, item.day)
            add(.activity, "Steps", item.steps.map { $0.formatted() }, item.day)
            add(.activity, "Active calories", item.activeCalories.map { "\($0) kcal" }, item.day)
            add(.activity, "Total calories", item.totalCalories.map { "\($0) kcal" }, item.day)
            add(.activity, "Walking distance", item.equivalentWalkingDistance.map { String(format: "%.2f km", Double($0) / 1_000) }, item.day)
            add(.activity, "High activity", item.highActivityTime.map(Self.formatMinutes), item.day)
            add(.activity, "Medium activity", item.mediumActivityTime.map(Self.formatMinutes), item.day)
            add(.activity, "Low activity", item.lowActivityTime.map(Self.formatMinutes), item.day)
            add(.activity, "Sedentary time", item.sedentaryTime.map(Self.formatHours), item.day)
            if let contributors = item.contributors {
                add(.activity, "Daily-target contribution", contributors.meetDailyTargets.map(String.init), item.day)
                add(.activity, "Hourly-movement contribution", contributors.moveEveryHour.map(String.init), item.day)
                add(.activity, "Recovery-time contribution", contributors.recoveryTime.map(String.init), item.day)
                add(.activity, "Active-time contribution", contributors.stayActive.map(String.init), item.day)
                add(.activity, "Training-frequency contribution", contributors.trainingFrequency.map(String.init), item.day)
                add(.activity, "Training-volume contribution", contributors.trainingVolume.map(String.init), item.day)
            }
        }
        for item in stress {
            add(.other, "Stress high", item.stressHigh.map(Self.formatHours), item.day)
            add(.other, "Recovery high", item.recoveryHigh.map(Self.formatHours), item.day)
        }
        for item in spo2 {
            add(.other, "Average SpO₂", item.spo2Percentage?.average.map { String(format: "%.1f%%", $0) }, item.day)
            add(.other, "Breathing disturbance index", item.breathingDisturbanceIndex.map(String.init), item.day)
        }
        for item in resilience {
            add(.readiness, "Resilience", item.level, item.day)
            if let contributors = item.contributors {
                add(.readiness, "Sleep recovery contribution", contributors.sleepRecovery.map(String.init), item.day)
                add(.readiness, "Daytime recovery contribution", contributors.daytimeRecovery.map(String.init), item.day)
                add(.readiness, "Stress contribution", contributors.stress.map(String.init), item.day)
            }
        }
        for item in cardiovascularAge {
            add(.other, "Vascular age", item.vascularAge.map { "\($0) years" }, item.day)
            add(.other, "Pulse wave velocity", item.pulseWaveVelocity.map { String(format: "%.2f m/s", $0) }, item.day)
        }
        for item in vo2Max {
            add(.other, "VO₂ max", item.vo2Max.map { "\($0) mL/kg/min" }, item.day)
        }
        for item in workouts {
            var details: [String] = []
            if let minutes = durationMinutes(start: item.startDateTime, end: item.endDateTime) {
                details.append("\(minutes) min")
            }
            if let calories = item.calories { details.append("\(Int(calories.rounded())) kcal") }
            if let distance = item.distance { details.append(String(format: "%.2f km", distance / 1_000)) }
            if let intensity = item.intensity { details.append(intensity.capitalized) }
            add(.workouts, item.activity.capitalized, details.isEmpty ? item.source : details.joined(separator: " · "), item.day)
        }
        for item in sessions {
            var details: [String] = []
            if let minutes = durationMinutes(start: item.startDateTime, end: item.endDateTime) {
                details.append("\(minutes) min")
            }
            if let mood = item.mood { details.append("Mood: \(mood)") }
            add(.sessions, item.type.capitalized, details.isEmpty ? nil : details.joined(separator: " · "), item.day)
        }
        if !heartRate.isEmpty {
            let values = heartRate.map(\.bpm)
            let day = heartRate.compactMap(\.timestamp).max() ?? "Last 24 hours"
            let latestReading = heartRate.max { ($0.timestamp ?? "") < ($1.timestamp ?? "") }
            add(.heart, "Most recent heart rate", latestReading.map { "\($0.bpm) bpm" }, day)
            add(.heart, "24-hour average", String(format: "%.0f bpm", Double(values.reduce(0, +)) / Double(values.count)), "Last 24 hours")
            add(.heart, "24-hour range", "\(values.min() ?? 0)–\(values.max() ?? 0) bpm", "Last 24 hours")
            add(.heart, "Heart-rate samples", values.count.formatted(), "Last 24 hours")
        }
        return result.sorted {
            if $0.group != $1.group { return $0.group.rawValue < $1.group.rawValue }
            if $0.day != $1.day { return $0.day > $1.day }
            return $0.title < $1.title
        }
    }

    private static func formatHours(_ seconds: Int) -> String {
        String(format: "%.1f hr", Double(seconds) / 3_600)
    }

    private static func formatMinutes(_ seconds: Int) -> String {
        "\(seconds / 60) min"
    }

    private func durationMinutes(start: String?, end: String?) -> Int? {
        guard let start, let end else { return nil }
        let formatter = ISO8601DateFormatter()
        guard let startDate = formatter.date(from: start), let endDate = formatter.date(from: end) else { return nil }
        return max(0, Int(endDate.timeIntervalSince(startDate) / 60))
    }
}

private struct OuraDateWindow {
    let daily: [URLQueryItem]
    let heartRateStart: Date

    init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date.now
        let startDate = calendar.date(byAdding: .day, value: -29, to: now) ?? now
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        daily = [
            URLQueryItem(name: "start_date", value: formatter.string(from: startDate)),
            URLQueryItem(name: "end_date", value: formatter.string(from: now))
        ]
        heartRateStart = calendar.date(byAdding: .hour, value: -24, to: now) ?? now
    }
}

private struct OuraEndpointResult<Record> {
    let records: [Record]
    let failure: String?
}

private struct OuraPage<Record: Decodable>: Decodable {
    let data: [Record]
    let nextToken: String?
}

private struct OuraActivity: Decodable {
    let day: String?
    let score: Int?
    let steps: Int?
    let activeCalories: Int?
    let totalCalories: Int?
    let equivalentWalkingDistance: Int?
    let highActivityTime: Int?
    let mediumActivityTime: Int?
    let lowActivityTime: Int?
    let sedentaryTime: Int?
    let contributors: OuraActivityContributors?
}

private struct OuraReadiness: Decodable {
    let day: String?
    let score: Int?
    let temperatureDeviation: Double?
    let temperatureTrendDeviation: Double?
    let contributors: OuraReadinessContributors?
}

private struct OuraDailySleep: Decodable {
    let day: String?
    let score: Int?
    let contributors: OuraSleepContributors?
}

private struct OuraSleep: Decodable {
    let day: String?
    let bedtimeStart: String?
    let totalSleepDuration: Int?
    let awakeTime: Int?
    let deepSleepDuration: Int?
    let lightSleepDuration: Int?
    let remSleepDuration: Int?
    let efficiency: Int?
    let averageHeartRate: Double?
    let lowestHeartRate: Int?
    let averageHrv: Int?
    let averageBreath: Double?
    let restlessPeriods: Int?
}

private struct OuraStress: Decodable {
    let day: String?
    let stressHigh: Int?
    let recoveryHigh: Int?
}

private struct OuraSpO2: Decodable {
    let day: String?
    let spo2Percentage: OuraSpO2Average?
    let breathingDisturbanceIndex: Int?
}

private struct OuraSpO2Average: Decodable {
    let average: Double?
}

private struct OuraResilience: Decodable {
    let day: String?
    let level: String?
    let contributors: OuraResilienceContributors?
}

private struct OuraCardiovascularAge: Decodable {
    let day: String?
    let vascularAge: Int?
    let pulseWaveVelocity: Double?
}

private struct OuraVO2Max: Decodable {
    let day: String?
    let vo2Max: Int?
}

private struct OuraWorkout: Decodable {
    let day: String?
    let activity: String
    let calories: Double?
    let distance: Double?
    let startDateTime: String?
    let endDateTime: String?
    let intensity: String?
    let source: String?
}

private struct OuraSession: Decodable {
    let day: String
    let endDateTime: String
    let mood: String?
    let startDateTime: String
    let type: String
}

private struct OuraReadinessContributors: Decodable {
    let activityBalance: Int?
    let bodyTemperature: Int?
    let hrvBalance: Int?
    let previousDayActivity: Int?
    let previousNight: Int?
    let recoveryIndex: Int?
    let restingHeartRate: Int?
    let sleepBalance: Int?
    let sleepRegularity: Int?
}

private struct OuraSleepContributors: Decodable {
    let deepSleep: Int?
    let efficiency: Int?
    let latency: Int?
    let remSleep: Int?
    let restfulness: Int?
    let timing: Int?
    let totalSleep: Int?
}

private struct OuraActivityContributors: Decodable {
    let meetDailyTargets: Int?
    let moveEveryHour: Int?
    let recoveryTime: Int?
    let stayActive: Int?
    let trainingFrequency: Int?
    let trainingVolume: Int?
}

private struct OuraResilienceContributors: Decodable {
    let daytimeRecovery: Int?
    let sleepRecovery: Int?
    let stress: Int?
}

private struct OuraHeartRate: Decodable {
    let timestamp: String?
    let bpm: Int
}

private struct OuraAuthorizationGrant {
    let code: String
    let codeVerifier: String
}

private struct OuraCredential: Codable {
    let accessToken: String
    let expiresAt: Date
}

private enum OuraCredentialStore {
    private static let service = "ca.pulsehealth.app.oura"
    private static let account = "oauth-credential"

    static func load() throws -> OuraCredential? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query(returning: true) as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw OuraAPIError.keychain(status)
        }
        return try JSONDecoder().decode(OuraCredential.self, from: data)
    }

    static func save(_ credential: OuraCredential) throws {
        let data = try JSONEncoder().encode(credential)
        let key = query(returning: false)
        let updateStatus = SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = key
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw OuraAPIError.keychain(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw OuraAPIError.keychain(updateStatus)
        }
    }

    static func delete() throws {
        let status = SecItemDelete(query(returning: false) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OuraAPIError.keychain(status)
        }
    }

    private static func query(returning: Bool) -> [String: Any] {
        var value: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if returning {
            value[kSecReturnData as String] = true
            value[kSecMatchLimit as String] = kSecMatchLimitOne
        }
        return value
    }
}

@MainActor
private final class OuraAuthorizer: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func authorize(clientID: String) async throws -> OuraAuthorizationGrant {
        let state = UUID().uuidString
        let codeVerifier = try Self.makeCodeVerifier()
        let codeChallenge = Self.codeChallenge(for: codeVerifier)
        guard var components = URLComponents(string: "https://cloud.ouraring.com/oauth/authorize") else {
            throw OuraAPIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: "pulsehealth://oura-auth"),
            URLQueryItem(name: "scope", value: "daily heartrate workout spo2 session"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        guard let url = components.url else { throw OuraAPIError.invalidURL }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let authenticationSession = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: "pulsehealth"
            ) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: error ?? OuraAPIError.authorizationCancelled)
                }
            }
            authenticationSession.presentationContextProvider = self
            authenticationSession.prefersEphemeralWebBrowserSession = true
            session = authenticationSession
            if !authenticationSession.start() {
                session = nil
                continuation.resume(throwing: OuraAPIError.authorizationUnavailable)
            }
        }
        session = nil

        let values = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard values.first(where: { $0.name == "state" })?.value == state else {
            throw OuraAPIError.authorizationStateMismatch
        }
        if let error = values.first(where: { $0.name == "error" })?.value {
            throw OuraAPIError.authorizationDenied(error)
        }
        guard let code = values.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw OuraAPIError.missingAuthorizationCode
        }
        return OuraAuthorizationGrant(code: code, codeVerifier: codeVerifier)
    }

    private static func makeCodeVerifier() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw OuraAPIError.secureRandom
        }
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func codeChallenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8)))
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else {
            preconditionFailure("Oura authorization requires an active window scene.")
        }
        return scene.windows.first(where: \.isKeyWindow) ?? UIWindow(windowScene: scene)
    }
}

private enum OuraAPIError: LocalizedError {
    case authorizationCancelled
    case authorizationUnavailable
    case authorizationStateMismatch
    case authorizationDenied(String)
    case missingAuthorizationCode
    case secureRandom
    case invalidURL
    case invalidResponse
    case repeatedPage
    case unauthorized
    case httpStatus(Int)
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .authorizationCancelled: "Authorization was cancelled."
        case .authorizationUnavailable: "The sign-in page could not be opened."
        case .authorizationStateMismatch: "Oura authorization could not be verified. Please try again."
        case .authorizationDenied(let reason): "Oura did not authorize access (\(reason))."
        case .missingAuthorizationCode: "Oura did not return an authorization code."
        case .secureRandom: "A secure Oura sign-in verifier could not be generated."
        case .invalidURL: "The Oura request URL was invalid."
        case .invalidResponse: "Oura returned an invalid response."
        case .repeatedPage: "Oura returned a repeated page token."
        case .unauthorized: "Oura authorization is no longer valid."
        case .httpStatus(403): "permission denied (403)"
        case .httpStatus(429): "rate limited (429)"
        case .httpStatus(let status): "HTTP \(status)"
        case .keychain(let status): "Keychain error \(status)"
        }
    }
}
