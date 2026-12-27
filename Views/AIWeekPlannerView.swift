import SwiftUI

struct AIWeekPlannerView: View {
    @Environment(\.dismiss) private var dismiss
    let account: SupabaseManager
    let dailyCalorieTarget: Int
    let onSave: ([AIPlannedMeal], Date) async -> Void

    @State private var weekStart = Calendar.current.startOfDay(for: .now)
    @State private var preferences = ""
    @State private var allergies = ""
    @State private var generatedMeals: [AIPlannedMeal]?
    @State private var isGenerating = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let generatedMeals {
                    reviewSection(generatedMeals)
                } else {
                    Section {
                        DatePicker("First day", selection: $weekStart, displayedComponents: .date)
                    } header: {
                        Text("Your week")
                    }

                    Section {
                        TextField("Examples: vegetarian, quick lunches", text: $preferences, axis: .vertical)
                            .lineLimit(2...4)
                        TextField("Ingredients to avoid or allergies", text: $allergies, axis: .vertical)
                            .lineLimit(2...4)
                    } header: {
                        Text("Food preferences")
                    } footer: {
                        Text("Your preferences, allergy list, and optional calorie target are sent to our AI provider through a secure service. Avoid sensitive medical details. Check ingredient labels for allergens.")
                    }

                    Section {
                        Label("7 days · breakfast, lunch, and dinner", systemImage: "sparkles")
                            .foregroundStyle(PulsePalette.violet)
                        Text("Up to 5 AI meal plans every 7 days.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if dailyCalorieTarget > 0 {
                            Label("Your optional \(dailyCalorieTarget.formatted()) kcal daily target will guide suggestions.", systemImage: "scope")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text("Nutrition is an estimate for general meal planning, not medical advice.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        Button {
                            Task { await generate() }
                        } label: {
                            HStack {
                                Spacer()
                                if isGenerating {
                                    ProgressView()
                                        .padding(.trailing, 6)
                                } else {
                                    Image(systemName: "sparkles")
                                        .padding(.trailing, 4)
                                }
                                Text(isGenerating ? "Building your week…" : "Generate 7-day plan")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                        .disabled(isGenerating)
                        .listRowBackground(PulsePalette.softGradient)
                    }
                }
            }
            .navigationTitle(generatedMeals == nil ? "AI Meal Planner" : "Review Your Week")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isSaving)
                }
                if generatedMeals != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save Week") {
                            guard let generatedMeals else { return }
                            isSaving = true
                            Task {
                                await onSave(generatedMeals, weekStart)
                                isSaving = false
                                dismiss()
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .overlay {
                if isSaving {
                    ProgressView("Saving your meal plan…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
            }
        }
    }

    @ViewBuilder
    private func reviewSection(_ meals: [AIPlannedMeal]) -> some View {
        ForEach(0..<7, id: \.self) { dayOffset in
            let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: weekStart)
                ?? weekStart
            let dayMeals = meals.filter { $0.dayOffset == dayOffset }
            Section(day.formatted(date: .complete, time: .omitted)) {
                ForEach(dayMeals) { meal in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(meal.meal)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(mealColor(meal.meal))
                            Spacer()
                            Text("\(meal.calories.formatted()) kcal")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Text(meal.name)
                            .font(.headline)
                        Text(meal.serving)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            macro("P", value: meal.protein)
                            macro("C", value: meal.carbohydrates)
                            macro("F", value: meal.fat)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        if !meal.notes.isEmpty {
                            Text(meal.notes)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        Section {
            Button("Generate a Different Week") {
                generatedMeals = nil
                errorMessage = nil
            }
            .foregroundStyle(PulsePalette.indigo)
        }
    }

    private func macro(_ label: String, value: Double) -> some View {
        Text("\(label) \(value, specifier: "%.0f")g")
    }

    private func mealColor(_ meal: String) -> Color {
        switch meal {
        case "Breakfast": PulsePalette.gold
        case "Lunch": PulsePalette.mint
        default: PulsePalette.violet
        }
    }

    private func generate() async {
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }

        do {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "yyyy-MM-dd"
            generatedMeals = try await account.generateWeeklyMealPlan(
                AIWeekRequest(
                    weekStart: formatter.string(from: weekStart),
                    dietaryPreferences: String(preferences.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500)),
                    allergies: String(allergies.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500)),
                    dailyCalorieTarget: dailyCalorieTarget > 0 ? dailyCalorieTarget : nil
                )
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
