import SwiftUI
import SwiftData

struct SettingsView: View {
    let oura: OuraManager
    let supabase: SupabaseManager
    let subscriptions: SubscriptionManager
    @Query(sort: \SavedFood.name, order: .forward) private var savedFoods: [SavedFood]
    @AppStorage("defaultMeal") private var defaultMeal = "Snack"
    @AppStorage("dailyCalorieGoal") private var dailyCalorieGoal = 0
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    Label("Signed in with Google", systemImage: "person.crop.circle.badge.checkmark")
                        .foregroundStyle(PulsePalette.indigo)
                    if let email = supabase.email {
                        LabeledContent("Email", value: email)
                    }
                    Button("Sign Out", role: .destructive) {
                        Task { await supabase.signOut() }
                    }
                }

                Section("Pulse Premium") {
                    Label("Subscription active", systemImage: "sparkles")
                        .foregroundStyle(PulsePalette.violet)
                    if let manageURL = URL(string: "https://apps.apple.com/account/subscriptions") {
                        Link("Manage subscription", destination: manageURL)
                    }
                    Button("Restore Purchases") {
                        Task { await subscriptions.restorePurchases() }
                    }
                    .disabled(subscriptions.isLoading)
                    Text(subscriptions.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Food diary") {
                    Picker("Default meal", selection: $defaultMeal) {
                        ForEach(["Breakfast", "Lunch", "Dinner", "Snack"], id: \.self) {
                            Text($0)
                        }
                    }

                    Stepper(value: $dailyCalorieGoal, in: 0...6_000, step: 100) {
                        LabeledContent("Daily calorie target") {
                            Text(dailyCalorieGoal == 0
                                 ? "Off"
                                 : "\(dailyCalorieGoal.formatted()) kcal")
                                .monospacedDigit()
                        }
                    }
                    Text("The target is optional and only appears in your diary. It is not a medical recommendation.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Appearance") {
                    Picker("Color scheme", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                }

                Section("Apple Health") {
                    Text("Choose which health categories Pulse can read in the Health app under Data Access & Devices. Food nutrition is shared by default after you approve write access, and can be turned off when logging.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Oura Ring") {
                    Text("Connect your ring account to load available sleep, readiness, activity, heart-rate, workout, and blood-oxygen data.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(oura.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if oura.isConnected {
                        Button("Disconnect Oura", role: .destructive) {
                            oura.disconnect()
                        }
                        Text("Disconnect removes the saved token from this device. To revoke authorization for the API app, also remove it from your Oura account.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task { await oura.connect(account: supabase) }
                        } label: {
                            HStack {
                                if oura.isLoading {
                                    ProgressView()
                                }
                                Text(oura.isLoading ? "Connecting…" : "Connect Oura")
                            }
                        }
                        .disabled(oura.isLoading)
                    }
                }

                Section("Privacy") {
                    Text("Food diary entries and photos stay on this device. Meal plans sync with your account. Account and ring access tokens are stored in the iOS Keychain. Ring data is fetched only after you connect and approve access. Nutrition is shared with Apple Health only after its permission prompt is approved; you can turn sharing off when logging food.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    LabeledContent("App", value: "Pulse Health")
                    LabeledContent("Starter foods", value: "\(FoodCatalog.presets.count)")
                    LabeledContent("My Foods", value: "\(savedFoods.count)")
                    Text("Nutrition values for catalog foods are estimates and may vary by brand and serving.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
