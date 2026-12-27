import Foundation
import SwiftData

@Model
final class MealPlan {
    var id: UUID
    var userID: String?
    var name: String
    var meal: String
    var serving: String
    var calories: Int
    var protein: Double
    var carbohydrates: Double
    var fat: Double
    var plannedFor: Date
    var notes: String
    var isSynced: Bool

    init(
        id: UUID = UUID(),
        userID: String? = nil,
        name: String,
        meal: String,
        serving: String,
        calories: Int,
        protein: Double,
        carbohydrates: Double,
        fat: Double,
        plannedFor: Date,
        notes: String = "",
        isSynced: Bool = false
    ) {
        self.id = id
        self.userID = userID
        self.name = name
        self.meal = meal
        self.serving = serving
        self.calories = calories
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
        self.plannedFor = plannedFor
        self.notes = notes
        self.isSynced = isSynced
    }
}
