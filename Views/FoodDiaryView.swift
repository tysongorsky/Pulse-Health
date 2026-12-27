import SwiftUI
import SwiftData
import PhotosUI

struct FoodDiaryView: View {
    @Environment(\.modelContext) private var modelContext
    let health: HealthKitManager
    let entries: [FoodEntry]
    @State private var activeFoodSheet: FoodSheet?
    @State private var selectedCategory: FoodCategory = .all
    @State private var saveConfirmation: String?
    @State private var deleteError = ""
    @State private var showingDeleteError = false
    @Binding private var shouldPresentAddFood: Bool
    private let onFoodSaved: () -> Void

    init(
        health: HealthKitManager,
        entries: [FoodEntry] = [],
        shouldPresentAddFood: Binding<Bool> = .constant(false),
        onFoodSaved: @escaping () -> Void = {}
    ) {
        self.health = health
        self.entries = entries
        _shouldPresentAddFood = shouldPresentAddFood
        self.onFoodSaved = onFoodSaved
    }

    private enum FoodSheet: Identifiable {
        case add
        case edit(FoodEntry)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let entry): "edit-\(entry.persistentModelID)"
            }
        }
    }

    private var filteredEntries: [FoodEntry] {
        guard selectedCategory != .all else { return entries }
        return entries.filter { $0.foodCategory == selectedCategory }
    }

    private var todayEntries: [FoodEntry] {
        entries.filter { Calendar.current.isDateInToday($0.loggedAt) }
    }

    private var todayCalories: Int {
        health.displayFoodCalories(
            diaryTotal: todayEntries.reduce(0) { $0 + $1.calories }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(todayCalories.formatted())
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text("kcal")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(todayEntries.count) \(todayEntries.count == 1 ? "food" : "foods")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 0) {
                        macroSummary("Protein", grams: todayEntries.reduce(0) { $0 + $1.protein })
                        Spacer(minLength: 12)
                        macroSummary("Carbs", grams: todayEntries.reduce(0) { $0 + $1.carbohydrates })
                        Spacer(minLength: 12)
                        macroSummary("Fat", grams: todayEntries.reduce(0) { $0 + $1.fat })
                    }
                } header: {
                    Text("Today's intake")
                } footer: {
                    Text("Calories use your Pulse diary total or a higher Apple Health total when available. Foods shared with Apple Health are not counted twice.")
                }

                if let saveConfirmation {
                    Section {
                        Label(saveConfirmation, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(PulsePalette.indigo)
                    }
                    .listRowSeparator(.hidden)
                }

                Section {
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(FoodCategory.allCases) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                } header: {
                    Text("Filter diary")
                } footer: {
                    Text("\(filteredEntries.count) \(filteredEntries.count == 1 ? "entry" : "entries")")
                }

                if filteredEntries.isEmpty {
                    ContentUnavailableView {
                        Label(entries.isEmpty ? "Nothing logged yet" : "No foods in this category",
                              systemImage: "fork.knife")
                    } description: {
                        Text(entries.isEmpty
                             ? "Add your first food to start your diary."
                             : "Choose another category or add a food to this one.")
                    } actions: {
                        Button("Add Food") { activeFoodSheet = .add }
                            .buttonStyle(.borderedProminent)
                            .tint(PulsePalette.indigo)
                    }

                } else {
                    categorySections
                    if !uncategorizedEntries.isEmpty,
                       selectedCategory == .all {
                        Section("Other") {
                            ForEach(uncategorizedEntries) { entry in
                                foodRow(entry)
                            }
                            .onDelete { deleteEntries($0, from: uncategorizedEntries) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Food Diary")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        saveConfirmation = nil
                        activeFoodSheet = .add
                    } label: {
                        Label("Log Food", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $activeFoodSheet) { sheet in
                switch sheet {
                case .add:
                    AddFoodView(onSaved: { entry, sharedToHealth in
                        selectedCategory = .all
                        saveConfirmation = sharedToHealth
                            ? "Logged \(entry.name) · \(entry.calories) kcal and shared with Apple Health."
                            : "Logged \(entry.name) · \(entry.calories) kcal in your diary."
                        onFoodSaved()
                    })
                case .edit(let entry):
                    AddFoodView(entry: entry, onSaved: { updatedEntry, _ in
                        selectedCategory = .all
                        saveConfirmation = "Updated \(updatedEntry.name) · \(updatedEntry.calories) kcal."
                    })
                }
            }
            .onChange(of: shouldPresentAddFood) { _, shouldPresent in
                guard shouldPresent else { return }
                activeFoodSheet = .add
                shouldPresentAddFood = false
            }
            .alert("Couldn't delete food", isPresented: $showingDeleteError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError)
            }
        }
    }

    @ViewBuilder
    private var categorySections: some View {
        ForEach(FoodCategory.allCases.filter { $0 != .all }) { category in
            let categoryEntries = filteredEntries.filter { $0.foodCategory == category }
            if !categoryEntries.isEmpty,
               selectedCategory == .all || selectedCategory == category {
                Section(category.rawValue) {
                    ForEach(categoryEntries) { entry in
                        foodRow(entry)
                    }
                    .onDelete { deleteEntries($0, from: categoryEntries) }
                }
            }
        }
    }

    private var uncategorizedEntries: [FoodEntry] {
        filteredEntries.filter { $0.foodCategory == nil }
    }

    private func foodRow(_ entry: FoodEntry) -> some View {
        NavigationLink {
            FoodEntryDetailView(entry: entry) {
                activeFoodSheet = .edit(entry)
            }
        } label: {
            HStack(spacing: 12) {
                if let data = entry.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(systemName: mealSymbol(entry.meal))
                        .font(.title3)
                        .foregroundStyle(PulsePalette.indigo)
                        .frame(width: 44)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Text(entry.serving)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("P \(entry.protein, specifier: "%.1f")g · C \(entry.carbohydrates, specifier: "%.1f")g · F \(entry.fat, specifier: "%.1f")g")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("\(entry.meal) · \(entry.loggedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(entry.calories.formatted())
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                    Text("kcal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func mealSymbol(_ meal: String) -> String {
        switch meal {
        case "Breakfast": "sunrise.fill"
        case "Lunch": "sun.max.fill"
        case "Dinner": "moon.stars.fill"
        default: "takeoutbag.and.cup.and.straw"
        }
    }

    private func deleteEntries(_ offsets: IndexSet, from source: [FoodEntry]) {
        for index in offsets { modelContext.delete(source[index]) }
        do {
            try modelContext.save()
        } catch {
            deleteError = error.localizedDescription
            showingDeleteError = true
        }
    }

    private func macroSummary(_ title: String, grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(grams, specifier: "%.1f") g")
                .font(.caption.weight(.medium))
                .monospacedDigit()
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AddFoodView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedFood.name, order: .forward) private var savedFoods: [SavedFood]
    @AppStorage("defaultMeal") private var defaultMeal = "Snack"
    @AppStorage("shareFoodNutritionWithAppleHealth") private var shareFoodNutritionWithAppleHealth = true
    @State private var search = ""
    @State private var selectedFood: FoodPreset?
    @State private var selectedCategory: FoodCategory = .all
    @State private var showAllFoods = false
    @State private var meal = "Snack"
    @State private var entryCategory: FoodCategory = .snacks
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var customName = ""
    @State private var customCalories = ""
    @State private var customServing = "1 serving"
    @State private var customProtein = ""
    @State private var customCarbohydrates = ""
    @State private var customFat = ""
    @State private var loggedAt = Date.now
    @State private var didChooseLoggedAt = false
    @State private var saveToMyFoods = true
    @State private var health = HealthKitManager()
    @State private var isSaving = false
    @State private var showingSaveAlert = false
    @State private var alertTitle = "Could not save food"
    @State private var alertMessage = ""
    @State private var dismissAfterAlert = false
    private let entryToEdit: FoodEntry?
    private let onSaved: (FoodEntry, Bool) -> Void

    init(entry: FoodEntry? = nil, onSaved: @escaping (FoodEntry, Bool) -> Void = { _, _ in }) {
        entryToEdit = entry
        self.onSaved = onSaved
        _customName = State(initialValue: entry?.name ?? "")
        _customCalories = State(initialValue: entry.map { String($0.calories) } ?? "")
        _customServing = State(initialValue: entry?.serving ?? "1 serving")
        _customProtein = State(initialValue: entry.map { String($0.protein) } ?? "")
        _customCarbohydrates = State(initialValue: entry.map { String($0.carbohydrates) } ?? "")
        _customFat = State(initialValue: entry.map { String($0.fat) } ?? "")
        _loggedAt = State(initialValue: entry?.loggedAt ?? .now)
        _meal = State(initialValue: entry?.meal ?? "Snack")
        _entryCategory = State(initialValue: entry?.foodCategory ?? .snacks)
        _photoData = State(initialValue: entry?.photoData)
    }

    private var filteredFoods: [FoodPreset] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (FoodCatalog.presets + savedFoods.map(\.preset)).filter { food in
            let matchesCategory = selectedCategory == .all || food.category == selectedCategory
            let matchesSearch = term.isEmpty
                || food.name.localizedCaseInsensitiveContains(term)
                || food.serving.localizedCaseInsensitiveContains(term)
            return matchesCategory && matchesSearch
        }
    }

    private var visibleFoods: [FoodPreset] {
        guard selectedCategory == .all,
              search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !showAllFoods else {
            return filteredFoods
        }
        let quickAddFoods = FoodCatalog.popularPresets + savedFoods.map(\.preset)
        let quickAddIDs = Set(quickAddFoods.map(\.id))
        return quickAddFoods + filteredFoods.filter {
            $0.id.hasPrefix("saved-") && !quickAddIDs.contains($0.id)
        }
    }

    private var shouldOfferAllFoods: Bool {
        selectedCategory == .all
            && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !showAllFoods
            && filteredFoods.count > visibleFoods.count
    }

    private var loggedAtSelection: Binding<Date> {
        Binding(
            get: { loggedAt },
            set: {
                loggedAt = $0
                didChooseLoggedAt = true
            }
        )
    }

    private func selectPreset(_ food: FoodPreset) {
        selectedFood = food
        entryCategory = food.category
        customName = food.name
        customCalories = String(food.calories)
        customServing = food.serving
        customProtein = String(food.protein)
        customCarbohydrates = String(food.carbohydrates)
        customFat = String(food.fat)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Find a food") {
                    TextField("Search foods", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Browse category", selection: $selectedCategory) {
                        ForEach(FoodCategory.allCases.filter {
                            $0 != .other
                        }) { category in
                            Label(category.rawValue, systemImage: category.symbol)
                                .tag(category)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    if filteredFoods.isEmpty {
                        ContentUnavailableView {
                            Label("No matches", systemImage: "magnifyingglass")
                        } description: {
                            Text("Try a different food or category.")
                        }
                    } else {
                        if shouldOfferAllFoods {
                            Text("Common foods")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if entryToEdit == nil {
                            Text("Tap a food to log it, or use the sliders to customize it first.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visibleFoods) { food in
                            HStack(spacing: 10) {
                                Button {
                                    if entryToEdit == nil {
                                        Task { await addPreset(food) }
                                    } else {
                                        selectPreset(food)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(food.name)
                                                .font(.body)
                                                .foregroundStyle(.primary)
                                            Text(food.serving)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if food.id.hasPrefix("saved-") {
                                                Text("My Food")
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(PulsePalette.violet)
                                            }
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text("\(food.calories) kcal")
                                                .font(.subheadline.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                            Text("P \(food.protein, specifier: "%.1f")g · C \(food.carbohydrates, specifier: "%.1f")g · F \(food.fat, specifier: "%.1f")g")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                        }
                                        Spacer(minLength: 2)
                                        Text(entryToEdit == nil ? "Log" : "")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(PulsePalette.indigo)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(isSaving)

                                if entryToEdit == nil {
                                    Button {
                                        selectPreset(food)
                                    } label: {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.body.weight(.semibold))
                                            .frame(width: 34, height: 34)
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Customize \(food.name)")
                                    .disabled(isSaving)
                                }
                            }
                        }
                        if shouldOfferAllFoods {
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    showAllFoods = true
                                }
                            } label: {
                                Label("Show all \(filteredFoods.count) foods", systemImage: "chevron.down")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Entry details") {
                    TextField("Food name", text: $customName)
                    TextField("Serving", text: $customServing)
                    TextField("Calories", text: $customCalories).keyboardType(.numberPad)
                    Picker("Category", selection: $entryCategory) {
                        ForEach(FoodCategory.allCases.filter { $0 != .all }) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                    Picker("Meal", selection: $meal) {
                        ForEach(["Breakfast", "Lunch", "Dinner", "Snack"], id: \.self) { Text($0) }
                    }
                    DatePicker("Logged at", selection: loggedAtSelection, displayedComponents: [.date, .hourAndMinute])
                }
                Section("Nutrition (grams)") {
                    TextField("Protein", text: $customProtein).keyboardType(.decimalPad)
                    TextField("Carbohydrates", text: $customCarbohydrates).keyboardType(.decimalPad)
                    TextField("Fat", text: $customFat).keyboardType(.decimalPad)
                }
                if entryToEdit == nil && selectedFood == nil {
                    Section("My Foods") {
                        Toggle("Save this food for reuse", isOn: $saveToMyFoods)
                        Text("Saved foods appear in the search list with your nutrition and category.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Photo") {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoData == nil ? "Choose food photo" : "Change food photo",
                              systemImage: "photo")
                    }
                    if let selectedPhotoData = photoData,
                       let image = UIImage(data: selectedPhotoData) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160).clipShape(RoundedRectangle(cornerRadius: 12))
                        Button("Remove photo", role: .destructive) {
                            photoData = nil
                            photoItem = nil
                        }
                    }
                }
                if entryToEdit == nil {
                    Section("Apple Health") {
                        Toggle("Share nutrition with Apple Health", isOn: $shareFoodNutritionWithAppleHealth)
                            .disabled(!health.isAvailable)
                        Text(health.isAvailable
                             ? "Enabled by default. After you approve access, calories and entered macros are added to Apple Health so they can appear in Health and on Apple Watch. Your diary total is saved on this device either way. Photos are not shared."
                             : "Apple Health is not available on this device.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Apple Health") {
                        Text("Editing this diary entry won't change nutrition samples already shared with Apple Health.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(entryToEdit == nil ? "Add Food" : "Edit Food")
            .navigationBarTitleDisplayMode(.inline)
            .listStyle(.insetGrouped)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : entryToEdit == nil ? "Save" : "Save Changes") {
                        Task { await saveEntry() }
                    }
                    .disabled(isSaving || customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if entryToEdit == nil {
                    meal = defaultMeal
                    loggedAt = .now
                    didChooseLoggedAt = false
                }
            }
            .task(id: photoItem) {
                guard let photoItem else { return }
                do {
                    if let loadedPhoto = try await photoItem.loadTransferable(type: Data.self) {
                        photoData = loadedPhoto
                    } else {
                        alertTitle = "Could not load photo"
                        alertMessage = "The selected photo could not be read."
                        showingSaveAlert = true
                    }
                } catch {
                    if !(error is CancellationError) {
                        alertTitle = "Could not load photo"
                        alertMessage = error.localizedDescription
                        showingSaveAlert = true
                    }
                }
            }
            .onChange(of: customName) { _, newName in
                if let selectedFood, newName != selectedFood.name {
                    self.selectedFood = nil
                    customCalories = ""
                    customServing = "1 serving"
                    customProtein = ""
                    customCarbohydrates = ""
                    customFat = ""
                }
            }
            .onChange(of: selectedCategory) { _, _ in
                showAllFoods = false
            }
            .alert(alertTitle, isPresented: $showingSaveAlert) {
                Button("OK") {
                    if dismissAfterAlert { dismiss() }
                }
            } message: {
                Text(alertMessage)
            }
        }
    }

    @MainActor
    private func addPreset(_ food: FoodPreset) async {
        guard !isSaving else { return }
        alertTitle = "Could not save food"
        dismissAfterAlert = false
        isSaving = true
        defer { isSaving = false }
        let entry = FoodEntry(
            name: food.name,
            meal: meal,
            serving: food.serving,
            calories: food.calories,
            protein: food.protein,
            carbohydrates: food.carbohydrates,
            fat: food.fat,
            loggedAt: .now,
            categoryName: food.category.rawValue
        )
        modelContext.insert(entry)
        do {
            try modelContext.save()
        } catch {
            modelContext.delete(entry)
            alertMessage = error.localizedDescription
            showingSaveAlert = true
            return
        }
        let didShareToHealth = shareFoodNutritionWithAppleHealth && food.calories > 0
        if didShareToHealth {
            do {
                try await health.saveFoodNutrition(
                    calories: food.calories,
                    protein: food.protein,
                    carbohydrates: food.carbohydrates,
                    fat: food.fat,
                    foodName: food.name,
                    at: entry.loggedAt
                )
            } catch {
                onSaved(entry, false)
                alertTitle = "Saved, but not added to Apple Health"
                alertMessage = error.localizedDescription
                dismissAfterAlert = true
                showingSaveAlert = true
                return
            }
        }
        onSaved(entry, didShareToHealth)
        dismiss()
    }

    @MainActor
    private func saveEntry() async {
        guard !isSaving else { return }
        alertTitle = "Could not save food"
        dismissAfterAlert = false
        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        let calorieText = customCalories.trimmingCharacters(in: .whitespacesAndNewlines)
        let calories: Int
        if calorieText.isEmpty {
            guard let selectedFood else {
                alertMessage = "Enter a calorie amount, or choose a preset food to fill it in."
                showingSaveAlert = true
                return
            }
            calories = selectedFood.calories
        } else if let parsedCalories = Int(calorieText), parsedCalories >= 0 {
            calories = parsedCalories
        } else {
            alertMessage = "Enter a whole-number calorie amount of zero or more."
            showingSaveAlert = true
            return
        }
        guard let protein = nutrientValue(customProtein),
              let carbohydrates = nutrientValue(customCarbohydrates),
              let fat = nutrientValue(customFat) else {
            alertMessage = "Enter valid nutrition amounts of zero or more grams."
            showingSaveAlert = true
            return
        }

        let savedLoggedAt = entryToEdit == nil && !didChooseLoggedAt ? .now : loggedAt
        isSaving = true
        defer { isSaving = false }
        if let entryToEdit {
            let oldName = entryToEdit.name
            let oldMeal = entryToEdit.meal
            let oldServing = entryToEdit.serving
            let oldCalories = entryToEdit.calories
            let oldProtein = entryToEdit.protein
            let oldCarbohydrates = entryToEdit.carbohydrates
            let oldFat = entryToEdit.fat
            let oldLoggedAt = entryToEdit.loggedAt
            let oldCategoryName = entryToEdit.categoryName
            let oldPhotoData = entryToEdit.photoData

            entryToEdit.name = name
            entryToEdit.meal = meal
            entryToEdit.serving = customServing
            entryToEdit.calories = calories
            entryToEdit.protein = protein
            entryToEdit.carbohydrates = carbohydrates
            entryToEdit.fat = fat
            entryToEdit.loggedAt = savedLoggedAt
            entryToEdit.categoryName = entryCategory.rawValue
            entryToEdit.photoData = photoData
            do {
                try modelContext.save()
            } catch {
                entryToEdit.name = oldName
                entryToEdit.meal = oldMeal
                entryToEdit.serving = oldServing
                entryToEdit.calories = oldCalories
                entryToEdit.protein = oldProtein
                entryToEdit.carbohydrates = oldCarbohydrates
                entryToEdit.fat = oldFat
                entryToEdit.loggedAt = oldLoggedAt
                entryToEdit.categoryName = oldCategoryName
                entryToEdit.photoData = oldPhotoData
                alertMessage = error.localizedDescription
                showingSaveAlert = true
                return
            }
            onSaved(entryToEdit, false)
            dismiss()
            return
        }

        let entry = FoodEntry(name: name, meal: meal, serving: customServing,
                              calories: calories, protein: protein,
                              carbohydrates: carbohydrates, fat: fat,
                              loggedAt: savedLoggedAt,
                              categoryName: entryCategory.rawValue,
                              photoData: photoData)
        let reusableFood = reusableFoodToSave(
            name: name,
            serving: customServing,
            calories: calories,
            protein: protein,
            carbohydrates: carbohydrates,
            fat: fat
        )
        modelContext.insert(entry)
        if let reusableFood {
            modelContext.insert(reusableFood)
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.delete(entry)
            if let reusableFood {
                modelContext.delete(reusableFood)
            }
            alertMessage = error.localizedDescription
            showingSaveAlert = true
            return
        }
        let didShareToHealth = shareFoodNutritionWithAppleHealth && calories > 0
        if didShareToHealth {
            do {
                try await health.saveFoodNutrition(
                    calories: calories,
                    protein: protein,
                    carbohydrates: carbohydrates,
                    fat: fat,
                    foodName: name,
                    at: entry.loggedAt
                )
            } catch {
                onSaved(entry, false)
                alertTitle = "Saved, but not added to Apple Health"
                alertMessage = error.localizedDescription
                dismissAfterAlert = true
                showingSaveAlert = true
                return
            }
        }
        onSaved(entry, didShareToHealth)
        dismiss()
    }

    private func reusableFoodToSave(
        name: String,
        serving: String,
        calories: Int,
        protein: Double,
        carbohydrates: Double,
        fat: Double
    ) -> SavedFood? {
        guard saveToMyFoods,
              !FoodCatalog.presets.contains(where: {
                  $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
              }),
              !savedFoods.contains(where: {
                  $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
              }) else {
            return nil
        }
        return SavedFood(
            name: name,
            serving: serving,
            calories: calories,
            protein: protein,
            carbohydrates: carbohydrates,
            fat: fat,
            category: entryCategory
        )
    }

    private func nutrientValue(_ text: String) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return 0 }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = .current
        guard let amount = formatter.number(from: value)?.doubleValue,
              amount.isFinite, amount >= 0 else { return nil }
        return amount
    }
}

private struct FoodEntryDetailView: View {
    let entry: FoodEntry
    let onEdit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.name)
                        .font(.title2.weight(.semibold))
                    Text(entry.serving)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Label(
                        "\(entry.meal) · \(entry.loggedAt.formatted(date: .complete, time: .shortened))",
                        systemImage: "clock"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    nutritionCard("Calories", value: entry.calories.formatted(), unit: "kcal")
                    nutritionCard("Protein", value: entry.protein.formatted(.number.precision(.fractionLength(1))), unit: "g")
                    nutritionCard("Carbohydrates", value: entry.carbohydrates.formatted(.number.precision(.fractionLength(1))), unit: "g")
                    nutritionCard("Fat", value: entry.fat.formatted(.number.precision(.fractionLength(1))), unit: "g")
                }

                if let photoData = entry.photoData,
                   let image = UIImage(data: photoData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Nutrition")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit", action: onEdit)
            }
        }
    }

    private func nutritionCard(_ title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}
