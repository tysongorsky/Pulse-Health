import Observation
import StoreKit

@MainActor
@Observable
final class SubscriptionManager {
    static let monthlyProductID = "ca.pulsehealth.app.premium.monthly"
    static let annualProductID = "ca.pulsehealth.app.premium.annual"
    private static let productIDs = [monthlyProductID, annualProductID]

    private(set) var products: [Product] = []
    private(set) var hasPremiumAccess = false
    private(set) var isReady = false
    private(set) var isLoading = false
    private(set) var statusMessage = "Checking your subscription…"

    @ObservationIgnored private var hasLoadedProducts = false
    @ObservationIgnored private var transactionUpdates: Task<Void, Never>?

    func prepare() async {
        if isLoading { return }
        isLoading = true
        await refreshEntitlements()
        if !hasLoadedProducts {
            do {
                products = try await Product.products(for: Self.productIDs)
                    .sorted { $0.price < $1.price }
                hasLoadedProducts = true
            } catch {
                statusMessage = "Subscriptions couldn't be loaded. Check your connection and try again."
            }
        }
        startListeningForTransactions()
        isReady = true
        if hasPremiumAccess {
            statusMessage = "Your Pulse Premium subscription is active."
        } else if products.isEmpty {
            statusMessage = "Subscriptions aren't available right now. Please try again later."
        } else {
            statusMessage = "Choose a plan to continue."
        }
        isLoading = false
    }

    func refreshEntitlements() async {
        var isEntitled = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard
                Self.productIDs.contains(transaction.productID),
                transaction.revocationDate == nil,
                transaction.expirationDate.map({ $0 > .now }) ?? true,
                !transaction.isUpgraded
            else {
                continue
            }
            isEntitled = true
        }
        hasPremiumAccess = isEntitled
    }

    func purchase(_ product: Product) async {
        guard Self.productIDs.contains(product.id) else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    statusMessage = "The purchase couldn't be verified. You haven't been charged."
                    return
                }
                await transaction.finish()
                await refreshEntitlements()
                statusMessage = hasPremiumAccess
                    ? "Your Pulse Premium subscription is active."
                    : "The purchase completed. Your access is updating."
            case .userCancelled:
                statusMessage = "Purchase canceled."
            case .pending:
                statusMessage = "Your purchase is awaiting approval."
            @unknown default:
                statusMessage = "The purchase couldn't be completed. Please try again."
            }
        } catch {
            statusMessage = "The purchase couldn't be completed. Please try again."
        }
    }

    func restorePurchases() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = hasPremiumAccess
                ? "Your Pulse Premium subscription has been restored."
                : "No active Pulse Premium subscription was found."
        } catch {
            statusMessage = "Purchases couldn't be restored. Please try again."
        }
    }

    func retryLoadingProducts() async {
        hasLoadedProducts = false
        products = []
        isReady = false
        await prepare()
    }

    private func startListeningForTransactions() {
        guard transactionUpdates == nil else { return }
        transactionUpdates = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self.refreshEntitlements()
            }
        }
    }
}
