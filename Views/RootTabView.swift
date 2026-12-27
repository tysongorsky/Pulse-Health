import SwiftUI
import SwiftData

struct RootTabView: View {
    @Query(sort: \FoodEntry.loggedAt, order: .reverse) private var foodEntries: [FoodEntry]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var shouldPresentAddFood = false
    @State private var isShowingLaunch = true
    @State private var hasStartedLaunch = false
    @State private var health = HealthKitManager()
    @State private var oura = OuraManager()
    @State private var supabase = SupabaseManager()
    @State private var subscriptions = SubscriptionManager()
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        Group {
            if !supabase.isReady {
                AccessLoadingView(message: "Preparing your account")
            } else if supabase.userID == nil {
                AccountGateView(account: supabase)
            } else if !subscriptions.isReady {
                AccessLoadingView(message: "Checking your membership")
            } else if !subscriptions.hasPremiumAccess {
                PulsePaywallView(subscriptions: subscriptions, account: supabase)
            } else {
                authenticatedTabs
            }
        }
        .task {
            await supabase.configureFromBundle()
            if supabase.userID != nil {
                await subscriptions.prepare()
            }
        }
        .onChange(of: supabase.userID) { _, userID in
            guard userID != nil else { return }
            Task { await subscriptions.prepare() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active,
                  supabase.userID != nil,
                  subscriptions.hasPremiumAccess else { return }
            Task {
                await subscriptions.refreshEntitlements()
                await health.connectAndRefresh()
                if oura.isConnected {
                    await oura.refresh()
                }
            }
        }
    }

    private var authenticatedTabs: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                TodayView(health: health, entries: foodEntries, onLogFood: {
                    selectedTab = 1
                    shouldPresentAddFood = true
                })
                    .tabItem { Label("Today", systemImage: "sun.max") }
                    .tag(0)
                FoodDiaryView(
                    health: health,
                    entries: foodEntries,
                    shouldPresentAddFood: $shouldPresentAddFood,
                    onFoodSaved: {
                        Task { await health.connectAndRefresh() }
                    }
                )
                    .tabItem { Label("Food", systemImage: "fork.knife") }
                    .tag(1)
                MealPlanningView(supabase: supabase)
                    .tabItem { Label("Plan", systemImage: "calendar") }
                    .tag(2)
                HealthView(health: health, oura: oura, account: supabase, foodEntries: foodEntries)
                    .tabItem { Label("Health", systemImage: "heart") }
                    .tag(3)
                SettingsView(oura: oura, supabase: supabase, subscriptions: subscriptions)
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(4)
            }

            if isShowingLaunch {
                PulseLaunchView(reduceMotion: reduceMotion)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .tint(PulsePalette.indigo)
        .toolbarBackground(.hidden, for: .tabBar)
        .preferredColorScheme(colorScheme)
        .task {
            guard !hasStartedLaunch else { return }
            hasStartedLaunch = true
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 350 : 1_250))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.35)) {
                isShowingLaunch = false
            }
            await health.connectAndRefresh()
            if oura.isConnected {
                await oura.refresh()
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}

private struct AccessLoadingView: View {
    let message: String

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(uiColor: .systemBackground), PulsePalette.indigo.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(PulsePalette.heroGradient)
                ProgressView()
                    .tint(PulsePalette.indigo)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PulseLaunchView: View {
    let reduceMotion: Bool
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(PulsePalette.indigo.opacity(isPulsing ? 0.12 : 0.28), lineWidth: 2)
                        .frame(width: 86, height: 86)
                        .scaleEffect(isPulsing ? 1.18 : 0.92)
                    Circle()
                        .fill(PulsePalette.violet.opacity(0.12))
                        .frame(width: 62, height: 62)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(PulsePalette.indigo)
                        .scaleEffect(isPulsing ? 1.08 : 0.94)
                }
                Text("Pulse")
                    .font(.title2.weight(.semibold))
                Text("Your health, in one place")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatCount(2, autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}
