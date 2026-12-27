import Foundation
import SwiftData

@Model
final class SavedFood {
    var id: UUID
    var name: String
    var serving: String
    var calories: Int
    var protein: Double
    var carbohydrates: Double
    var fat: Double
    var categoryName: String

    init(
        id: UUID = UUID(),
        name: String,
        serving: String,
        calories: Int,
        protein: Double,
        carbohydrates: Double,
        fat: Double,
        category: FoodCategory
    ) {
        self.id = id
        self.name = name
        self.serving = serving
        self.calories = calories
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
        categoryName = category.rawValue
    }

    var preset: FoodPreset {
        FoodPreset(
            name,
            serving,
            calories,
            protein,
            carbohydrates,
            fat,
            FoodCategory(rawValue: categoryName) ?? .other,
            id: "saved-\(id.uuidString)"
        )
    }
}
