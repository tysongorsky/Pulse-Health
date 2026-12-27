import SwiftData
import SwiftUI

struct MealPlanningView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MealPlan.plannedFor, order: .forward) private var allPlans: [MealPlan]
    @AppStorage("dailyCalorieGoal") private var dailyCalorieGoal = 0
    let supabase: SupabaseManager
    @State private var activeSheet: PlanSheet?
    @State private var syncMessage = ""
    @State private var errorMessage: String?

    private enum PlanSheet: Identifiable {
        case add
        case ai
        case edit(MealPlan)

        var id: String {
            switch self {
            case .add: "add"
            case .ai: "ai"
            case .edit(let plan): "edit-\(plan.id.uuidString)"
            }
        }
    }

    private var plans: [MealPlan] {
        guard let userID = supabase.userID?.uuidString else {
            return allPlans.filter { $0.userID == nil }
        }
        return allPlans.filter { $0.userID == userID }
    }

    private var groupedPlans: [(date: Date, plans: [MealPlan])] {
        let grouped = Dictionary(grouping: plans) { Calendar.current.startOfDay(for: $0.plannedFor) }
        return grouped.keys.sorted().map { date in
            (date, (grouped[date] ?? []).sorted { $0.plannedFor < $1.plannedFor })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.title2)
                                .foregroundStyle(PulsePalette.indigo)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Make room for good food")
                                    .font(.headline)
                                Text("Plan your week, one meal at a time.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            activeSheet = .ai
                        } label: {
                            Label("Build my week with AI", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PulsePalette.indigo)
                        if !syncMessage.isEmpty {
                            Text(syncMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(18)
                    .background(PulsePalette.softGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if plans.isEmpty {
                    ContentUnavailableView {
                        Label("No meals planned", systemImage: "calendar")
                    } description: {
                        Text("Add meals for upcoming days to organize your week.")
                    } actions: {
                        Button("Plan a Meal") { activeSheet = .add }
                            .buttonStyle(.borderedProminent)
                            .tint(PulsePalette.indigo)
                    }
                } else {
                    ForEach(groupedPlans, id: \.date) { group in
                        Section(group.date.formatted(date: .complete, time: .omitted)) {
                            ForEach(group.plans) { plan in
                                Button {
                                    activeSheet = .edit(plan)
                                } label: {
                                    planRow(plan)
                                }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        Task { await delete(plan) }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable {
                await syncPlans()
            }
            .navigationTitle("Meal Plan")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        activeSheet = .ai
                    } label: {
                        Label("AI Week", systemImage: "sparkles")
                    }
                    .tint(PulsePalette.violet)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        activeSheet = .add
                    } label: {
                        Label("Plan Meal", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .add:
                    MealPlanEditor { draft in
                        await add(draft)
                    }
                case .ai:
                    AIWeekPlannerView(
                        account: supabase,
                        dailyCalorieTarget: dailyCalorieGoal,
                        onSave: { meals, weekStart in
                            await saveGeneratedWeek(meals, starting: weekStart)
                        }
                    )
                case .edit(let plan):
                    MealPlanEditor(plan: plan) { draft in
                        await update(plan, with: draft)
                    }
                }
            }
            .alert("Meal plan error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .task(id: "\(supabase.isReady)-\(supabase.userID?.uuidString ?? "guest")") {
                guard supabase.isReady else { return }
                await syncPlans()
            }
        }
    }

    private func planRow(_ plan: MealPlan) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(for: plan.meal))
                .font(.title3)
                .foregroundStyle(mealColor(plan.meal))
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(plan.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(plan.plannedFor.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                HStack(spacing: 8) {
                    Text(plan.meal)
                    Text(plan.serving)
                    Text("\(plan.calories) kcal")
                        .fontWeight(.medium)
                    if !plan.isSynced && supabase.userID != nil {
                        Image(systemName: "icloud.and.arrow.up")
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Not synced")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }

    private func add(_ draft: MealPlanDraft) async {
        let plan = MealPlan(
            userID: supabase.userID?.uuidString,
            name: draft.name,
            meal: draft.meal,
            serving: draft.serving,
            calories: draft.calories,
            protein: draft.protein,
            carbohydrates: draft.carbohydrates,
            fat: draft.fat,
            plannedFor: draft.plannedFor,
            notes: draft.notes
        )
        modelContext.insert(plan)
        do {
            try modelContext.save()
            await sync(plan)
        } catch {
            errorMessage = "Could not save the meal plan on this device: \(error.localizedDescription)"
        }
    }

    private func update(_ plan: MealPlan, with draft: MealPlanDraft) async {
        plan.name = draft.name
        plan.meal = draft.meal
        plan.serving = draft.serving
        plan.calories = draft.calories
        plan.protein = draft.protein
        plan.carbohydrates = draft.carbohydrates
        plan.fat = draft.fat
        plan.plannedFor = draft.plannedFor
        plan.notes = draft.notes
        plan.isSynced = false
        do {
            try modelContext.save()
            await sync(plan)
        } catch {
            errorMessage = "Could not update the meal plan on this device: \(error.localizedDescription)"
        }
    }

    private func saveGeneratedWeek(_ meals: [AIPlannedMeal], starting weekStart: Date) async {
        guard let userID = supabase.userID else {
            errorMessage = "Sign in to save your meal plan."
            return
        }
        let calendar = Calendar.current
        let plans = meals.compactMap { meal -> MealPlan? in
            guard let day = calendar.date(byAdding: .day, value: meal.dayOffset, to: weekStart) else {
                return nil
            }
            var date = calendar.dateComponents([.year, .month, .day], from: day)
            date.hour = meal.meal == "Breakfast" ? 8 : (meal.meal == "Lunch" ? 12 : 18)
            let plannedFor = calendar.date(from: date) ?? day
            return MealPlan(
                userID: userID.uuidString,
                name: meal.name,
                meal: meal.meal,
                serving: meal.serving,
                calories: meal.calories,
                protein: meal.protein,
                carbohydrates: meal.carbohydrates,
                fat: meal.fat,
                plannedFor: plannedFor,
                notes: meal.notes
            )
        }
        guard plans.count == meals.count else {
            errorMessage = "The week couldn't be placed on your calendar. Try generating it again."
            return
        }

        plans.forEach(modelContext.insert)
        do {
            try modelContext.save()
        } catch {
            errorMessage = "The meal plan couldn't be saved on this device: \(error.localizedDescription)"
            return
        }

        guard supabase.isConfigured else {
            syncMessage = "Your AI meal plan is saved on this device."
            return
        }
        do {
            try await supabase.saveMealPlans(plans.map { payload(for: $0, userID: userID) })
            plans.forEach { $0.isSynced = true }
            try modelContext.save()
            syncMessage = "Your AI meal plan is saved and synced."
        } catch {
            syncMessage = "Your AI meal plan is saved on this device; account sync will retry later."
            errorMessage = "The week was saved locally, but couldn't sync: \(error.localizedDescription)"
            do {
                try modelContext.save()
            } catch {
                errorMessage = "The week was saved locally, but its sync status couldn't be saved: \(error.localizedDescription)"
            }
        }
    }

    private func sync(_ plan: MealPlan) async {
        guard let userID = supabase.userID else {
            syncMessage = "Saved on this device. Sign in to sync meal plans."
            return
        }
        guard supabase.isConfigured else {
            syncMessage = "Saved on this device. Account sync is unavailable right now."
            return
        }
        plan.userID = userID.uuidString
        do {
            try await supabase.saveMealPlan(payload(for: plan, userID: userID))
            plan.isSynced = true
            try modelContext.save()
            syncMessage = "Meal plan saved and synced."
        } catch let syncError {
            plan.isSynced = false
            syncMessage = "Saved on this device, but cloud sync failed."
            do {
                try modelContext.save()
                errorMessage = "The meal plan is saved locally and will retry when you sync again. \(syncError.localizedDescription)"
            } catch let localError {
                errorMessage = "Cloud sync failed (\(syncError.localizedDescription)), and the local retry state could not be saved: \(localError.localizedDescription)"
            }
        }
    }

    private func syncPlans() async {
        guard let userID = supabase.userID else {
            syncMessage = "Plans are saved on this device. Sign in to sync them."
            return
        }
        guard supabase.isConfigured else {
            syncMessage = "Plans are saved on this device. Account sync is unavailable right now."
            return
        }
        do {
            for plan in plans where !plan.isSynced {
                try await supabase.saveMealPlan(payload(for: plan, userID: userID))
                plan.isSynced = true
            }
            try modelContext.save()
            let remotePlans = try await supabase.fetchMealPlans()
            for remote in remotePlans {
                if let local = allPlans.first(where: { $0.id == remote.id }) {
                    local.userID = userID.uuidString
                    local.name = remote.name
                    local.meal = remote.meal
                    local.serving = remote.serving
                    local.calories = remote.calories
                    local.protein = remote.protein
                    local.carbohydrates = remote.carbohydrates
                    local.fat = remote.fat
                    local.plannedFor = remote.plannedFor
                    local.notes = remote.notes
                    local.isSynced = true
                } else {
                    modelContext.insert(MealPlan(
                        id: remote.id,
                        userID: userID.uuidString,
                        name: remote.name,
                        meal: remote.meal,
                        serving: remote.serving,
                        calories: remote.calories,
                        protein: remote.protein,
                        carbohydrates: remote.carbohydrates,
                        fat: remote.fat,
                        plannedFor: remote.plannedFor,
                        notes: remote.notes,
                        isSynced: true
                    ))
                }
            }
            try modelContext.save()
            syncMessage = "Meal plans are up to date."
        } catch {
            syncMessage = "Could not sync meal plans. Your saved plans are still available on this device."
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ plan: MealPlan) async {
        if plan.userID == supabase.userID?.uuidString
            && (plan.isSynced || supabase.isConfigured) {
            do {
                try await supabase.deleteMealPlan(id: plan.id)
            } catch {
                errorMessage = "Could not delete this meal plan from your account: \(error.localizedDescription)"
                return
            }
        }
        modelContext.delete(plan)
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Could not delete the meal plan on this device: \(error.localizedDescription)"
        }
    }

    private func payload(for plan: MealPlan, userID: UUID) -> SupabaseMealPlan {
        SupabaseMealPlan(
            id: plan.id,
            userID: userID,
            name: plan.name,
            meal: plan.meal,
            serving: plan.serving,
            calories: plan.calories,
            protein: plan.protein,
            carbohydrates: plan.carbohydrates,
            fat: plan.fat,
            plannedFor: plan.plannedFor,
            notes: plan.notes
        )
    }

    private func symbol(for meal: String) -> String {
        switch meal {
        case "Breakfast": "sunrise"
        case "Lunch": "sun.max"
        case "Dinner": "moon.stars"
        default: "takeoutbag.and.cup.and.straw"
        }
    }

    private func mealColor(_ meal: String) -> Color {
        switch meal {
        case "Breakfast": PulsePalette.gold
        case "Lunch": PulsePalette.mint
        default: PulsePalette.violet
        }
    }
}

private struct MealPlanDraft {
    let name: String
    let meal: String
    let serving: String
    let calories: Int
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let plannedFor: Date
    let notes: String
}

private struct MealPlanEditor: View {
    @Environment(\.dismiss) private var dismiss
    let plan: MealPlan?
    let onSave: (MealPlanDraft) async -> Void
    @State private var name: String
    @State private var meal: String
    @State private var serving: String
    @State private var calories: Int
    @State private var protein: Double
    @State private var carbohydrates: Double
    @State private var fat: Double
    @State private var plannedFor: Date
    @State private var notes: String
    @State private var isSaving = false

    init(plan: MealPlan? = nil, onSave: @escaping (MealPlanDraft) async -> Void) {
        self.plan = plan
        self.onSave = onSave
        _name = State(initialValue: plan?.name ?? "")
        _meal = State(initialValue: plan?.meal ?? "Dinner")
        _serving = State(initialValue: plan?.serving ?? "1 serving")
        _calories = State(initialValue: plan?.calories ?? 0)
        _protein = State(initialValue: plan?.protein ?? 0)
        _carbohydrates = State(initialValue: plan?.carbohydrates ?? 0)
        _fat = State(initialValue: plan?.fat ?? 0)
        _plannedFor = State(initialValue: plan?.plannedFor ?? .now)
        _notes = State(initialValue: plan?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Meal") {
                    TextField("Meal name", text: $name)
                    Picker("Meal", selection: $meal) {
                        ForEach(["Breakfast", "Lunch", "Dinner", "Snack"], id: \.self) {
                            Text($0)
                        }
                    }
                    TextField("Serving size", text: $serving)
                    DatePicker("Date and time", selection: $plannedFor)
                }

                Section("Nutrition (optional)") {
                    TextField("Calories (kcal)", value: $calories, format: .number)
                        .keyboardType(.numberPad)
                    TextField("Protein (g)", value: $protein, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("Carbohydrates (g)", value: $carbohydrates, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("Fat (g)", value: $fat, format: .number)
                        .keyboardType(.decimalPad)
                }

                Section("Notes") {
                    TextField("Ingredients, prep, or reminders", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(plan == nil ? "Plan a Meal" : "Edit Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        isSaving = true
                        Task {
                            await onSave(MealPlanDraft(
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                meal: meal,
                                serving: serving,
                                calories: max(0, calories),
                                protein: max(0, protein),
                                carbohydrates: max(0, carbohydrates),
                                fat: max(0, fat),
                                plannedFor: plannedFor,
                                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
                            ))
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
        }
    }
}
