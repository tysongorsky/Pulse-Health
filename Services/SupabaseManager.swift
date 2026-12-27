import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import UIKit

struct SupabaseMealPlan: Codable, Identifiable {
    let id: UUID
    let userID: UUID
    let name: String
    let meal: String
    let serving: String
    let calories: Int
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let plannedFor: Date
    let notes: String

    enum CodingKeys: String, CodingKey {
        case id, name, meal, serving, calories, protein, carbohydrates, fat, notes
        case userID = "user_id"
        case plannedFor = "planned_for"
    }
}

struct AIWeekRequest: Encodable {
    let weekStart: String
    let dietaryPreferences: String
    let allergies: String
    let dailyCalorieTarget: Int?

    enum CodingKeys: String, CodingKey {
        case weekStart = "week_start"
        case dietaryPreferences = "dietary_preferences"
        case allergies
        case dailyCalorieTarget = "daily_calorie_target"
    }
}

struct OuraAccessTokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

private struct OuraCodeExchange: Encodable {
    let code: String
    let codeVerifier: String

    enum CodingKeys: String, CodingKey {
        case code
        case codeVerifier = "code_verifier"
    }
}

struct AIPlannedMeal: Decodable, Identifiable {
    let dayOffset: Int
    let meal: String
    let name: String
    let serving: String
    let calories: Int
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let notes: String

    var id: String { "\(dayOffset)-\(meal)" }

    enum CodingKeys: String, CodingKey {
        case meal, name, serving, calories, protein, carbohydrates, fat, notes
        case dayOffset = "day_offset"
    }
}

private struct AIWeekResponse: Decodable {
    let meals: [AIPlannedMeal]
}

enum SupabaseError: LocalizedError {
    case notConfigured
    case invalidURL
    case invalidResponse
    case http(status: Int, message: String)
    case secureRandom
    case oauth(String)
    case presentationUnavailable
    case invalidAIPlan
    case missingUser

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Account sign-in is temporarily unavailable."
        case .invalidURL: "Account sign-in is temporarily unavailable."
        case .invalidResponse: "The sign-in service returned an unreadable response."
        case .http(let status, let message): "Request failed (\(status)): \(message)"
        case .secureRandom: "A secure OAuth verifier could not be generated."
        case .oauth(let message): "Google sign-in failed: \(message)"
        case .presentationUnavailable: "Google sign-in could not find an active app window."
        case .invalidAIPlan: "The meal planner returned an incomplete plan. Please try again."
        case .missingUser: "The account service did not return an account for this Google sign-in."
        }
    }
}

@MainActor
@Observable
final class SupabaseManager {
    private(set) var userID: UUID?
    private(set) var email: String?
    private(set) var statusMessage = "Create an account or sign in to continue."
    private(set) var isLoading = false
    private(set) var isReady = false

    private var projectURL: URL?
    private var publishableKey: String?
    private var session: SupabaseSession?
    private let oauthPresenter = SupabaseOAuthPresenter()

    var isConfigured: Bool {
        projectURL?.scheme == "https" && projectURL?.host != nil && publishableKey != nil
    }

    init() {
        do {
            session = try SupabaseSessionStore.load()
            userID = session?.userID
        } catch {
            statusMessage = "Could not read the saved account session: \(error.localizedDescription)"
        }
    }

    func configureFromBundle() async {
        let projectURL = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String ?? ""
        let publishableKey = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String ?? ""
        await configure(projectURL: projectURL, publishableKey: publishableKey)
    }

    func configure(projectURL: String, publishableKey: String) async {
        isReady = false
        let trimmedURL = projectURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectURL = URL(string: trimmedURL)
        self.publishableKey = trimmedKey.isEmpty ? nil : trimmedKey

        guard self.projectURL?.scheme == "https",
              self.projectURL?.host != nil,
              self.publishableKey != nil else {
            statusMessage = "Account sign-in is not configured for this app build."
            isReady = true
            return
        }

        guard let session else {
            statusMessage = "Create an account or sign in to continue."
            isReady = true
            return
        }

        do {
            if session.expiresAt <= .now {
                try await refreshSession()
            }
            statusMessage = "Account restored."
        } catch {
            statusMessage = "Could not restore your account session. Sign in again."
        }
        isReady = true
    }

    func signInWithGoogle() async throws {
        isLoading = true
        defer { isLoading = false }

        let verifier = try Self.makeCodeVerifier()
        let callbackURL = try await oauthPresenter.authenticate(
            url: googleAuthorizationURL(codeChallenge: Self.codeChallenge(for: verifier)),
            callbackScheme: "pulsehealth"
        )
        guard
            let callback = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
            callback.scheme == "pulsehealth",
            callback.host == "google-auth"
        else {
            throw SupabaseError.oauth("The app received an unexpected OAuth callback.")
        }
        if let message = callback.queryItems?.first(where: { $0.name == "error_description" })?.value
            ?? callback.queryItems?.first(where: { $0.name == "error" })?.value {
            throw SupabaseError.oauth(message)
        }
        guard let authorizationCode = callback.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw SupabaseError.oauth("No authorization code was returned. Please try again.")
        }
        let response: AuthResponse = try await sendAuthRequest(
            path: "token",
            queryItems: [URLQueryItem(name: "grant_type", value: "pkce")],
            body: PKCEExchange(authCode: authorizationCode, codeVerifier: verifier)
        )
        guard let accountID = response.user?.id else { throw SupabaseError.missingUser }
        let newSession = SupabaseSession(
            userID: accountID,
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expiresAt: Date.now.addingTimeInterval(TimeInterval(response.expiresIn))
        )
        try SupabaseSessionStore.save(newSession)
        session = newSession
        userID = accountID
        email = response.user?.email
        statusMessage = "Signed in."
    }

    func signOut() async {
        let previousSession = session
        session = nil
        userID = nil
        email = nil
        do {
            try SupabaseSessionStore.delete()
        } catch {
            statusMessage = "Could not remove the saved account credentials: \(error.localizedDescription)"
            return
        }
        statusMessage = "Signed out."
        if let previousSession {
            do {
                try await perform(path: "logout", method: "POST", body: Optional<EmptyBody>.none, token: previousSession.accessToken)
            } catch {
                statusMessage = "Signed out on this device, but the account session could not be revoked: \(error.localizedDescription)"
            }
        }
    }

    func fetchMealPlans() async throws -> [SupabaseMealPlan] {
        guard let accountID = userID else { return [] }
        var components = URLComponents(string: try endpoint("rest/v1/meal_plans").absoluteString)
        components?.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(accountID.uuidString)"),
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "planned_for.asc")
        ]
        guard let url = components?.url else { throw SupabaseError.invalidURL }
        return try await perform(url: url, method: "GET", body: Optional<EmptyBody>.none, token: try accessToken())
    }

    func saveMealPlan(_ plan: SupabaseMealPlan) async throws {
        try await saveMealPlans([plan])
    }

    func saveMealPlans(_ plans: [SupabaseMealPlan]) async throws {
        guard let userID, !plans.isEmpty, plans.allSatisfy({ $0.userID == userID }) else {
            throw SupabaseError.missingUser
        }
        var components = URLComponents(string: try endpoint("rest/v1/meal_plans").absoluteString)
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "id")]
        guard let url = components?.url else { throw SupabaseError.invalidURL }
        try await perform(
            url: url,
            method: "POST",
            body: plans,
            token: try accessToken(),
            prefer: "resolution=merge-duplicates,return=minimal"
        )
    }

    func generateWeeklyMealPlan(_ request: AIWeekRequest) async throws -> [AIPlannedMeal] {
        guard userID != nil else { throw SupabaseError.missingUser }
        let response: AIWeekResponse = try await perform(
            url: endpoint("functions/v1/plan-week"),
            method: "POST",
            body: request,
            token: try accessToken()
        )
        let mealsByDay = Dictionary(grouping: response.meals, by: \.dayOffset)
        let mealTypes = ["Breakfast", "Lunch", "Dinner"]
        guard response.meals.count == 21,
              (0..<7).allSatisfy({ dayOffset in
                  let dayMeals = mealsByDay[dayOffset] ?? []
                  return Set(dayMeals.map(\.meal)) == Set(mealTypes)
                      && dayMeals.allSatisfy {
                          !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              && !$0.serving.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              && (1...2_500).contains($0.calories)
                              && (0...250).contains($0.protein)
                              && (0...350).contains($0.carbohydrates)
                              && (0...250).contains($0.fat)
                              && $0.notes.count <= 500
                      }
              }) else {
            throw SupabaseError.invalidAIPlan
        }
        return response.meals.sorted {
            if $0.dayOffset != $1.dayOffset { return $0.dayOffset < $1.dayOffset }
            return (mealTypes.firstIndex(of: $0.meal) ?? 0) < (mealTypes.firstIndex(of: $1.meal) ?? 0)
        }
    }

    func exchangeOuraAuthorizationCode(code: String, codeVerifier: String) async throws -> OuraAccessTokenResponse {
        guard userID != nil else { throw SupabaseError.missingUser }
        return try await perform(
            url: endpoint("functions/v1/oura-token"),
            method: "POST",
            body: OuraCodeExchange(code: code, codeVerifier: codeVerifier),
            token: try accessToken()
        )
    }

    func deleteMealPlan(id: UUID) async throws {
        guard let accountID = userID else { throw SupabaseError.missingUser }
        var components = URLComponents(string: try endpoint("rest/v1/meal_plans").absoluteString)
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id.uuidString)"),
            URLQueryItem(name: "user_id", value: "eq.\(accountID.uuidString)")
        ]
        guard let url = components?.url else { throw SupabaseError.invalidURL }
        try await perform(url: url, method: "DELETE", body: Optional<EmptyBody>.none, token: try accessToken())
    }

    private func accessToken() async throws -> String {
        guard var session else { throw SupabaseError.missingUser }
        if session.expiresAt <= .now {
            try await refreshSession()
            guard let refreshed = self.session else { throw SupabaseError.missingUser }
            session = refreshed
        }
        return session.accessToken
    }

    private func refreshSession() async throws {
        guard let session else { throw SupabaseError.missingUser }
        let response: AuthResponse = try await sendAuthRequest(
            path: "token",
            queryItems: [URLQueryItem(name: "grant_type", value: "refresh_token")],
            body: RefreshToken(refreshToken: session.refreshToken)
        )
        let newSession = SupabaseSession(
            userID: response.user?.id ?? session.userID,
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expiresAt: Date.now.addingTimeInterval(TimeInterval(response.expiresIn))
        )
        try SupabaseSessionStore.save(newSession)
        self.session = newSession
        userID = newSession.userID
        email = response.user?.email
    }

    private func googleAuthorizationURL(codeChallenge: String) throws -> URL {
        var components = URLComponents(
            url: try endpoint("auth/v1/authorize"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "provider", value: "google"),
            URLQueryItem(name: "redirect_to", value: "pulsehealth://google-auth"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
            URLQueryItem(name: "apikey", value: try key())
        ]
        guard let url = components?.url else { throw SupabaseError.invalidURL }
        return url
    }

    private static func makeCodeVerifier() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw SupabaseError.secureRandom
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

    private func sendAuthRequest<Body: Encodable, Response: Decodable>(
        path: String,
        queryItems: [URLQueryItem],
        body: Body
    ) async throws -> Response {
        var components = URLComponents(url: try endpoint("auth/v1/\(path)"), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        guard let url = components?.url else { throw SupabaseError.invalidURL }
        return try await perform(url: url, method: "POST", body: body, token: nil)
    }

    private func perform<Body: Encodable, Response: Decodable>(
        path: String,
        method: String,
        body: Body?,
        token: String?
    ) async throws -> Response {
        try await perform(url: endpoint("auth/v1/\(path)"), method: method, body: body, token: token)
    }

    private func perform<Body: Encodable>(
        path: String,
        method: String,
        body: Body?,
        token: String?
    ) async throws {
        let _: EmptyResponse = try await perform(
            url: endpoint("auth/v1/\(path)"),
            method: method,
            body: body,
            token: token
        )
    }

    private func perform<Body: Encodable>(
        url: URL,
        method: String,
        body: Body?,
        token: String?,
        prefer: String? = nil
    ) async throws {
        let _: EmptyResponse = try await perform(
            url: url,
            method: method,
            body: body,
            token: token,
            prefer: prefer
        )
    }

    private func perform<Body: Encodable, Response: Decodable>(
        url: URL,
        method: String,
        body: Body?,
        token: String?,
        prefer: String? = nil
    ) async throws -> Response {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(try key(), forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue("Bearer \(try key())", forHTTPHeaderField: "Authorization")
        }
        if let prefer {
            request.setValue(prefer, forHTTPHeaderField: "Prefer")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            request.httpBody = try encoder.encode(body)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw SupabaseError.invalidResponse }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let decodedError = try? JSONDecoder().decode(AuthErrorResponse.self, from: data)
            let message = decodedError?.message ?? decodedError?.msg ?? decodedError?.error
                ?? String(data: data, encoding: .utf8)
                ?? "Unknown server error"
            throw SupabaseError.http(status: httpResponse.statusCode, message: message)
        }
        if Response.self == EmptyResponse.self, let empty = EmptyResponse() as? Response {
            return empty
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let container = try decoder.singleValueContainer()
                let value = try container.decode(String.self)
                for options: ISO8601DateFormatter.Options in [
                    [.withInternetDateTime, .withFractionalSeconds],
                    [.withInternetDateTime]
                ] {
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = options
                    if let date = formatter.date(from: value) {
                        return date
                    }
                }
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Supabase returned an invalid ISO 8601 date."
                )
            }
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw SupabaseError.invalidResponse
        }
    }

    private func endpoint(_ path: String) throws -> URL {
        guard let projectURL, var components = URLComponents(url: projectURL, resolvingAgainstBaseURL: false) else {
            throw SupabaseError.notConfigured
        }
        components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + path
        guard let url = components.url else { throw SupabaseError.invalidURL }
        return url
    }

    private func key() throws -> String {
        guard let publishableKey else { throw SupabaseError.notConfigured }
        return publishableKey
    }
}

private struct RefreshToken: Encodable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

private struct PKCEExchange: Encodable {
    let authCode: String
    let codeVerifier: String

    enum CodingKeys: String, CodingKey {
        case authCode = "auth_code"
        case codeVerifier = "code_verifier"
    }
}

private struct AuthResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let user: AuthUser?

    enum CodingKeys: String, CodingKey {
        case user
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private struct AuthUser: Decodable {
    let id: UUID
    let email: String?
}

private struct AuthErrorResponse: Decodable {
    let message: String?
    let msg: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case message, msg, error
    }
}

private struct EmptyBody: Encodable {}
private struct EmptyResponse: Decodable {}

private struct SupabaseSession: Codable {
    let userID: UUID
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
}

private enum SupabaseSessionStore {
    private static let service = "PulseHealth.Supabase"
    private static let account = "auth-session"

    static func load() throws -> SupabaseSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError(status: status)
        }

        return try JSONDecoder().decode(SupabaseSession.self, from: data)
    }

    static func save(_ session: SupabaseSession) throws {
        let data = try JSONEncoder().encode(session)
        let status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            query[kSecValueData as String] = data
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "Keychain operation failed (\(status))." }
    }
}

@MainActor
private final class SupabaseOAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var presentationWindow: ASPresentationAnchor?

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            throw SupabaseError.presentationUnavailable
        }
        presentationWindow = scene.windows.first(where: \.isKeyWindow) ?? ASPresentationAnchor(windowScene: scene)

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
                self?.session = nil
                self?.presentationWindow = nil
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: SupabaseError.invalidResponse)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            guard session.start() else {
                self.session = nil
                presentationWindow = nil
                continuation.resume(throwing: SupabaseError.invalidResponse)
                return
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let presentationWindow else {
            preconditionFailure("OAuth presentation anchor must be set before starting authentication.")
        }
        return presentationWindow
    }
}
