import Foundation
import SwiftData

@Model
final class FoodEntry {
    var name: String
    var meal: String
    var serving: String
    var calories: Int
    var protein: Double
    var carbohydrates: Double
    var fat: Double
    var loggedAt: Date
    var categoryName: String?
    @Attribute(.externalStorage) var photoData: Data?

    init(name: String, meal: String, serving: String, calories: Int,
         protein: Double, carbohydrates: Double, fat: Double,
         loggedAt: Date = .now, categoryName: String? = nil,
         photoData: Data? = nil) {
        self.name = name
        self.meal = meal
        self.serving = serving
        self.calories = calories
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
        self.loggedAt = loggedAt
        self.categoryName = categoryName
        self.photoData = photoData
    }

    var foodCategory: FoodCategory? {
        if let categoryName, let category = FoodCategory(rawValue: categoryName), category != .all {
            return category
        }
        return FoodCatalog.presets.first { $0.name == name }?.category ?? .other
    }
}
