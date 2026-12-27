import StoreKit
import SwiftUI

enum PulsePalette {
    static let indigo = Color(red: 0.34, green: 0.32, blue: 0.91)
    static let violet = Color(red: 0.57, green: 0.34, blue: 0.91)
    static let coral = Color(red: 0.99, green: 0.43, blue: 0.42)
    static let mint = Color(red: 0.23, green: 0.74, blue: 0.65)
    static let gold = Color(red: 0.98, green: 0.71, blue: 0.28)

    static var heroGradient: LinearGradient {
        LinearGradient(colors: [indigo, violet, coral], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var softGradient: LinearGradient {
        LinearGradient(
            colors: [indigo.opacity(0.15), violet.opacity(0.09), coral.opacity(0.08)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct AccountGateView: View {
    let account: SupabaseManager
    @State private var signInError: String?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(uiColor: .systemBackground),
                    PulsePalette.indigo.opacity(0.13),
                    PulsePalette.coral.opacity(0.12)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(PulsePalette.heroGradient)
                        .frame(width: 102, height: 102)
                        .shadow(color: PulsePalette.indigo.opacity(0.28), radius: 24, y: 12)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(spacing: 10) {
                    Text("Pulse")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text("Your health, thoughtfully connected.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 16) {
                    Text("Create an account or sign in to continue.")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Button {
                        Task {
                            do {
                                try await account.signInWithGoogle()
                                signInError = nil
                            } catch {
                                signInError = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if account.isLoading {
                                ProgressView().tint(.primary)
                            } else {
                                Text("G")
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .foregroundStyle(PulsePalette.indigo)
                            }
                            Text(account.isLoading ? "Connecting…" : "Continue with Google")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(PulsePalette.indigo.opacity(0.18), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!account.isConfigured || account.isLoading)

                    if let signInError {
                        Text(signInError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    } else if !account.isConfigured {
                        Text("Account sign-in is temporarily unavailable. Please try again later.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(.white.opacity(0.55), lineWidth: 1)
                }
                .shadow(color: PulsePalette.indigo.opacity(0.08), radius: 30, y: 16)
                .padding(.horizontal, 24)

                Text("Sign in to keep your meal plans synced across your devices.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer()
            }
            .padding(.vertical, 28)
        }
    }
}

struct PulsePaywallView: View {
    let subscriptions: SubscriptionManager
    let account: SupabaseManager

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    ZStack {
                        Circle()
                            .fill(PulsePalette.heroGradient)
                            .frame(width: 78, height: 78)
                        Image(systemName: "sparkles")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: PulsePalette.violet.opacity(0.25), radius: 18, y: 10)

                    VStack(spacing: 8) {
                        Text("Pulse Premium")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                        Text("A clearer picture of your health, every day.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        benefit("Track nutrition, health, and sleep in one place", color: PulsePalette.indigo)
                        benefit("Plan a full week of meals with AI", color: PulsePalette.violet)
                        benefit("Connect your Oura Ring and explore its data", color: PulsePalette.coral)
                        benefit("Sync meal plans securely across devices", color: PulsePalette.mint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
                    .background(PulsePalette.softGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                    if subscriptions.products.isEmpty {
                        VStack(spacing: 12) {
                            if subscriptions.isLoading {
                                ProgressView()
                            }
                            Text("Subscription options are temporarily unavailable.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Try Again") {
                                Task { await subscriptions.retryLoadingProducts() }
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        VStack(spacing: 12) {
                            ForEach(subscriptions.products, id: \.id) { product in
                                Button {
                                    Task { await subscriptions.purchase(product) }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(product.displayName)
                                                .font(.headline)
                                            Text(periodDescription(for: product.id))
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(product.displayPrice)
                                            .font(.headline.monospacedDigit())
                                    }
                                    .padding(18)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(PulsePalette.indigo.opacity(0.18), lineWidth: 1)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(subscriptions.isLoading)
                            }
                        }
                    }

                    if subscriptions.isLoading {
                        ProgressView()
                    }
                    Text(subscriptions.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Restore Purchases") {
                        Task { await subscriptions.restorePurchases() }
                    }
                    .disabled(subscriptions.isLoading)

                    if let manageURL = URL(string: "https://apps.apple.com/account/subscriptions") {
                        Link("Manage subscription", destination: manageURL)
                            .font(.footnote)
                    }

                    Text("Payment is charged to your Apple ID. Subscriptions automatically renew unless canceled at least 24 hours before the current period ends. Manage or cancel in your Apple ID account settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Sign Out", role: .destructive) {
                        Task { await account.signOut() }
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 24)
                .padding(.top, 42)
                .padding(.bottom, 32)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func benefit(_ title: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color.gradient, in: Circle())
            Text(title)
                .font(.subheadline.weight(.medium))
        }
    }

    private func periodDescription(for productID: String) -> String {
        productID == SubscriptionManager.annualProductID ? "Billed yearly" : "Billed monthly"
    }
}
