import SwiftUI
import SwiftData

@main
struct PulseHealthApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(for: [FoodEntry.self, SavedFood.self, MealPlan.self])
    }
}
