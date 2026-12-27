import Foundation

enum FoodCategory: String, CaseIterable, Hashable, Identifiable {
    case all = "All"
    case fruits = "Fruit"
    case vegetables = "Vegetables"
    case proteins = "Protein"
    case grains = "Grains"
    case dairy = "Dairy"
    case meals = "Meals"
    case snacks = "Snacks"
    case barbecue = "BBQ & Grill"
    case drinks = "Drinks"
    case other = "Other"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .fruits: "apple.logo"
        case .vegetables: "carrot"
        case .proteins: "fish"
        case .grains: "takeoutbag.and.cup.and.straw"
        case .dairy: "cup.and.saucer"
        case .meals: "fork.knife"
        case .snacks: "birthday.cake"
        case .barbecue: "flame"
        case .drinks: "waterbottle"
        case .other: "ellipsis.circle"
        }
    }
}

struct FoodPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let serving: String
    let calories: Int
    let protein: Double
    let carbohydrates: Double
    let fat: Double
    let category: FoodCategory

    init(_ name: String, _ serving: String, _ calories: Int,
         _ protein: Double, _ carbohydrates: Double, _ fat: Double,
         _ category: FoodCategory, id: String? = nil) {
        self.id = id ?? name
        self.name = name
        self.serving = serving
        self.calories = calories
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
        self.category = category
    }
}

enum FoodCatalog {
    static let presets: [FoodPreset] = [
        .init("Apple", "1 medium", 95, 0.5, 25, 0.3, .fruits),
        .init("Banana", "1 medium", 105, 1.3, 27, 0.4, .fruits),
        .init("Blueberries", "1 cup", 84, 1.1, 21, 0.5, .fruits),
        .init("Strawberries", "1 cup", 49, 1, 12, 0.5, .fruits),
        .init("Orange", "1 medium", 62, 1.2, 15.4, 0.2, .fruits),
        .init("Grapes", "1 cup", 104, 1.1, 27.3, 0.2, .fruits),
        .init("Pear", "1 medium", 101, 0.6, 27, 0.2, .fruits),
        .init("Avocado", "1/2 fruit", 120, 1.5, 6.4, 11, .fruits),
        .init("Mango", "1 cup sliced", 99, 1.4, 25, 0.6, .fruits),
        .init("Pineapple", "1 cup chunks", 82, 0.9, 21.7, 0.2, .fruits),
        .init("Watermelon", "2 cups diced", 91, 1.8, 23, 0.5, .fruits),
        .init("Kiwi", "2 medium", 84, 1.6, 20, 0.7, .fruits),
        .init("Peach", "1 medium", 59, 1.4, 14, 0.4, .fruits),
        .init("Raspberries", "1 cup", 64, 1.5, 15, 0.8, .fruits),
        .init("Clementine", "1 fruit", 35, 0.6, 9, 0.1, .fruits),
        .init("Cherries", "1 cup", 97, 1.6, 25, 0.3, .fruits),
        .init("Papaya", "1 cup cubed", 62, 0.7, 16, 0.4, .fruits),
        .init("Plum", "1 medium", 30, 0.5, 7.5, 0.2, .fruits),
        .init("Pomegranate arils", "1/2 cup", 72, 1.5, 16, 1, .fruits),
        .init("Raisins", "1/4 cup", 123, 1.2, 32, 0.2, .fruits),

        .init("Broccoli", "1 cup", 55, 3.7, 11.2, 0.6, .vegetables),
        .init("Baby carrots", "1 cup", 50, 1.1, 12, 0.3, .vegetables),
        .init("Spinach", "2 cups raw", 14, 1.7, 2.2, 0.2, .vegetables),
        .init("Sweet potato", "1 medium baked", 103, 2.3, 23.6, 0.2, .vegetables),
        .init("Cucumber", "1 cup sliced", 16, 0.7, 3.8, 0.1, .vegetables),
        .init("Cherry tomatoes", "1 cup", 27, 1.3, 5.8, 0.3, .vegetables),
        .init("Mixed salad greens", "2 cups", 20, 2, 3, 0.3, .vegetables),
        .init("Red bell pepper", "1 medium", 37, 1.2, 7.2, 0.4, .vegetables),
        .init("Cauliflower", "1 cup", 27, 2.1, 5.3, 0.3, .vegetables),
        .init("Green beans", "1 cup cooked", 44, 2.4, 10, 0.4, .vegetables),
        .init("Corn", "1/2 cup", 66, 2.3, 15, 1, .vegetables),
        .init("Green peas", "1/2 cup cooked", 67, 4.3, 12, 0.2, .vegetables),
        .init("Mushrooms", "1 cup sliced", 15, 2.2, 2.3, 0.2, .vegetables),
        .init("Zucchini", "1 cup cooked", 27, 2, 4.8, 0.6, .vegetables),
        .init("Asparagus", "1 cup cooked", 40, 4.3, 7.4, 0.4, .vegetables),
        .init("Kale", "1 cup chopped raw", 33, 2.2, 6.7, 0.5, .vegetables),
        .init("Brussels sprouts", "1 cup cooked", 56, 4, 11, 0.8, .vegetables),
        .init("Roasted red pepper", "1/2 cup", 25, 1, 6, 0.3, .vegetables),
        .init("Onion", "1/2 cup chopped", 32, 0.9, 7.5, 0.1, .vegetables),

        .init("Chicken breast", "100 g cooked", 165, 31, 0, 3.6, .proteins),
        .init("Salmon", "100 g cooked", 206, 22, 0, 12, .proteins),
        .init("Tofu", "100 g", 144, 17, 3, 9, .proteins),
        .init("Tuna, canned", "1 can drained", 120, 26, 0, 1, .proteins),
        .init("Boiled egg", "1 large", 78, 6.3, 0.6, 5.3, .proteins),
        .init("Black beans", "1/2 cup cooked", 114, 7.6, 20.4, 0.5, .proteins),
        .init("Lentils", "1/2 cup cooked", 115, 9, 20, 0.4, .proteins),
        .init("Edamame", "1 cup shelled", 188, 18.5, 13.8, 8, .proteins),
        .init("Ground turkey", "100 g cooked", 203, 27, 0, 10, .proteins),
        .init("Lean ground beef", "100 g cooked", 217, 26, 0, 12, .proteins),
        .init("Shrimp", "100 g cooked", 99, 24, 0.2, 0.3, .proteins),
        .init("Cod", "100 g cooked", 105, 23, 0, 0.9, .proteins),
        .init("Pork tenderloin", "100 g cooked", 143, 26, 0, 3.5, .proteins),
        .init("Chickpeas", "1/2 cup cooked", 134, 7.3, 22.5, 2.1, .proteins),
        .init("Kidney beans", "1/2 cup cooked", 112, 7.7, 20, 0.5, .proteins),
        .init("Tempeh", "100 g", 193, 20, 9, 11, .proteins),
        .init("Turkey breast", "100 g cooked", 135, 30, 0, 1.5, .proteins),
        .init("Sardines, canned", "1 can drained", 191, 23, 0, 10.5, .proteins),
        .init("Seitan", "100 g", 141, 25, 7, 2, .proteins),
        .init("Pinto beans", "1/2 cup cooked", 123, 7.7, 22, 0.6, .proteins),

        .init("Oatmeal", "1 cup cooked", 154, 5, 27, 2.6, .grains),
        .init("Brown rice", "1 cup cooked", 216, 5, 45, 1.8, .grains),
        .init("Quinoa", "1 cup cooked", 222, 8.1, 39.4, 3.6, .grains),
        .init("Whole-wheat toast", "1 slice", 80, 4, 12, 1.2, .grains),
        .init("Whole-wheat pasta", "1 cup cooked", 174, 7.5, 37, 0.8, .grains),
        .init("Baked potato", "1 medium", 161, 4.3, 36.6, 0.2, .grains),
        .init("Whole-wheat pita", "1 medium", 170, 6, 35, 1.5, .grains),
        .init("White rice", "1 cup cooked", 205, 4.3, 44.5, 0.4, .grains),
        .init("Couscous", "1 cup cooked", 176, 6, 36, 0.3, .grains),
        .init("Sourdough bread", "1 slice", 96, 3.5, 18, 0.6, .grains),
        .init("Plain bagel", "1 medium", 277, 11, 55, 1.4, .grains),
        .init("Corn tortilla", "1 small", 52, 1.4, 10.7, 0.7, .grains),
        .init("Granola", "1/2 cup", 226, 6, 32, 9, .grains),
        .init("Pancakes", "2 medium", 175, 5, 28, 5, .grains),
        .init("Cornflakes", "1 cup", 101, 2, 24, 0.2, .grains),
        .init("Farro", "1 cup cooked", 200, 7, 40, 1.5, .grains),
        .init("Pearled barley", "1 cup cooked", 193, 3.5, 44, 0.7, .grains),
        .init("Rice noodles", "1 cup cooked", 190, 3, 42, 0.4, .grains),
        .init("English muffin", "1 muffin", 134, 5, 26, 1, .grains),

        .init("Greek yogurt", "170 g", 100, 17, 6, 0.7, .dairy),
        .init("Cottage cheese", "1/2 cup", 110, 12, 5, 5, .dairy),
        .init("Cheddar cheese", "1 slice (28 g)", 113, 7, 0.4, 9.3, .dairy),
        .init("Milk, 2%", "1 cup", 122, 8.1, 12, 4.8, .dairy),
        .init("Unsweetened soy milk", "1 cup", 80, 7, 4, 4, .dairy),
        .init("Plain yogurt", "3/4 cup", 110, 10, 12, 3, .dairy),
        .init("Skyr", "170 g", 110, 19, 7, 0.5, .dairy),
        .init("Mozzarella", "28 g", 85, 6, 1, 6, .dairy),
        .init("Kefir, plain", "1 cup", 140, 10, 12, 5, .dairy),
        .init("Parmesan", "2 tbsp grated", 43, 4, 0.4, 2.9, .dairy),
        .init("Ricotta", "1/2 cup", 174, 14, 7, 10, .dairy),
        .init("Unsweetened almond milk", "1 cup", 30, 1, 1, 2.5, .dairy),

        .init("Grilled chicken salad", "1 bowl", 320, 32, 20, 12, .meals),
        .init("Turkey sandwich", "1 sandwich", 340, 25, 38, 9, .meals),
        .init("Bean and rice bowl", "1 bowl", 410, 16, 68, 9, .meals),
        .init("Veggie omelet", "2 eggs", 220, 16, 4, 15, .meals),
        .init("Salmon and rice", "1 plate", 480, 32, 52, 16, .meals),
        .init("Chicken stir-fry", "1 bowl", 390, 30, 42, 11, .meals),
        .init("Lentil soup", "1 cup", 180, 12, 30, 2, .meals),
        .init("Beef tacos", "2 tacos", 390, 24, 36, 16, .meals),
        .init("Bean burrito", "1 medium", 380, 15, 58, 9, .meals),
        .init("Vegetable curry and rice", "1 bowl", 430, 12, 68, 13, .meals),
        .init("Tomato pasta", "1.5 cups", 350, 12, 62, 7, .meals),
        .init("Vegetable chili", "1.5 cups", 280, 15, 48, 5, .meals),
        .init("Sushi, salmon roll", "6 pieces", 250, 12, 38, 5, .meals),
        .init("Chicken noodle soup", "1.5 cups", 190, 15, 22, 5, .meals),
        .init("Fried rice", "1 cup", 250, 7, 38, 8, .meals),
        .init("Falafel pita", "1 sandwich", 420, 14, 58, 14, .meals),
        .init("Chicken quesadilla", "1 medium", 430, 30, 38, 18, .meals),
        .init("Tofu peanut noodles", "1 bowl", 440, 20, 58, 16, .meals),
        .init("Bibimbap", "1 bowl", 520, 22, 75, 15, .meals),
        .init("Miso soup", "1 cup", 40, 3, 5, 1, .meals),
        .init("Breakfast burrito", "1 medium", 390, 20, 42, 16, .meals),
        .init("Peanut butter", "2 tbsp", 188, 8, 7, 16, .snacks),
        .init("Almonds", "1 oz (about 23)", 164, 6, 6, 14, .snacks),
        .init("Hummus", "1/4 cup", 166, 4, 14, 10, .snacks),
        .init("Air-popped popcorn", "3 cups", 93, 3, 19, 1.1, .snacks),
        .init("Dark chocolate", "20 g", 120, 1.6, 9, 8.5, .snacks),
        .init("Cashews", "1 oz", 157, 5.2, 8.6, 12.4, .snacks),
        .init("Trail mix", "1/4 cup", 175, 5, 17, 11, .snacks),
        .init("Rice cakes", "2 cakes", 70, 1.4, 14.5, 0.6, .snacks),
        .init("Granola bar", "1 bar", 190, 4, 29, 7, .snacks),
        .init("Medjool dates", "2 dates", 133, 0.8, 36, 0.1, .snacks),
        .init("Walnuts", "1 oz", 185, 4.3, 3.9, 18.5, .snacks),
        .init("Pretzels", "1 oz", 108, 2.8, 22, 0.9, .snacks),
        .init("Pumpkin seeds", "1 oz", 158, 8.5, 3, 13.5, .snacks),
        .init("Apple with peanut butter", "1 medium apple + 1 tbsp", 190, 4, 29, 8, .snacks),
        .init("Roasted chickpeas", "1/2 cup", 134, 7, 22, 2, .snacks),

        .init("Water", "1 cup (240 mL)", 0, 0, 0, 0, .drinks),
        .init("Coffee, black", "1 cup", 2, 0.3, 0, 0, .drinks),
        .init("Orange juice", "1 cup", 112, 1.7, 26, 0.5, .drinks),
        .init("Green tea, unsweetened", "1 cup", 2, 0.5, 0, 0, .drinks),
        .init("Latte, 2% milk", "12 oz", 150, 10, 15, 6, .drinks),
        .init("Strawberry smoothie", "1 cup", 180, 7, 34, 2, .drinks),
        .init("Sparkling water", "1 can", 0, 0, 0, 0, .drinks),
        .init("Cola", "12 oz", 140, 0, 39, 0, .drinks),
        .init("Hot chocolate", "1 cup", 190, 8, 30, 5, .drinks),
        .init("Matcha latte", "12 oz", 160, 8, 22, 5, .drinks),
        .init("Coconut water", "1 cup", 46, 1.7, 9, 0.5, .drinks),
        .init("Lemon water", "1 cup", 3, 0.1, 1, 0, .drinks),
        .init("Grapefruit", "1/2 medium", 52, 1, 13, 0.2, .fruits),
        .init("Blackberries", "1 cup", 62, 2, 14, 0.7, .fruits),
        .init("Cantaloupe", "1 cup diced", 53, 1.3, 13, 0.3, .fruits),
        .init("Honeydew melon", "1 cup diced", 64, 1, 16, 0.2, .fruits),
        .init("Apple sauce, unsweetened", "1/2 cup", 51, 0.2, 13.7, 0.1, .fruits),
        .init("Dried apricots", "1/4 cup", 78, 1.1, 20, 0.1, .fruits),
        .init("Celery sticks", "2 large stalks", 20, 0.9, 4, 0.2, .vegetables),
        .init("Roasted cauliflower", "1 cup", 80, 3, 10, 4, .vegetables),
        .init("Butternut squash", "1 cup cooked", 82, 2, 22, 0.2, .vegetables),
        .init("Beets", "1/2 cup cooked", 37, 1.4, 8.5, 0.2, .vegetables),
        .init("Brussels sprouts, roasted", "1 cup", 70, 4, 14, 1, .vegetables),
        .init("Kimchi", "1/2 cup", 15, 1, 3, 0.5, .vegetables),
        .init("Pork chop, grilled", "100 g cooked", 231, 25, 0, 14, .proteins),
        .init("Rotisserie chicken, breast", "100 g", 190, 29, 0, 7, .proteins),
        .init("Canned salmon", "100 g drained", 142, 20, 0, 6, .proteins),
        .init("Baked egg", "1 large", 90, 6, 0.6, 7, .proteins),
        .init("Tempeh, grilled", "100 g", 195, 20, 9, 11, .proteins),
        .init("Pita chips", "1 oz", 130, 3, 19, 5, .snacks),
        .init("String cheese", "1 stick", 80, 7, 1, 6, .snacks),
        .init("Beef jerky", "1 oz", 80, 11, 6, 1, .snacks),
        .init("Guacamole", "1/4 cup", 100, 1.5, 5, 9, .snacks),
        .init("Tortilla chips", "1 oz", 140, 2, 19, 7, .snacks),
        .init("Yogurt-covered raisins", "1 oz", 130, 2, 22, 4, .snacks),
        .init("BBQ potato chips", "1 oz", 150, 2, 15, 10, .barbecue),
        .init("Deviled eggs", "2 halves", 125, 6, 1, 10, .barbecue),
        .init("Spinach dip", "1/4 cup", 120, 3, 5, 10, .barbecue),
        .init("BBQ chicken wings", "4 wings", 320, 25, 8, 21, .barbecue),
        .init("Grilled hamburger", "1 patty (100 g)", 250, 26, 0, 16, .barbecue),
        .init("Cheeseburger", "1 burger", 430, 27, 32, 22, .barbecue),
        .init("Grilled hot dog", "1 hot dog with bun", 310, 11, 27, 17, .barbecue),
        .init("Pulled pork", "4 oz", 280, 25, 8, 16, .barbecue),
        .init("Beef brisket", "4 oz", 300, 28, 0, 21, .barbecue),
        .init("BBQ pork ribs", "3 ribs", 340, 24, 12, 22, .barbecue),
        .init("Grilled sausage", "1 link", 290, 14, 3, 24, .barbecue),
        .init("Chicken kebabs", "1 skewer", 180, 27, 5, 6, .barbecue),
        .init("Grilled corn on the cob", "1 ear with butter", 155, 4, 25, 5, .barbecue),
        .init("Coleslaw", "1/2 cup", 150, 1, 14, 10, .barbecue),
        .init("Potato salad", "1/2 cup", 180, 3, 22, 9, .barbecue),
        .init("BBQ baked beans", "1/2 cup", 160, 7, 30, 1, .barbecue),
        .init("Macaroni and cheese", "1 cup", 310, 12, 36, 13, .barbecue),
        .init("Grilled vegetable skewer", "1 skewer", 90, 3, 12, 4, .barbecue),
        .init("BBQ sauce", "2 tbsp", 60, 0, 14, 0, .barbecue),
        .init("Potato wedges", "1 cup", 220, 4, 35, 8, .barbecue),
        .init("Watermelon slices", "2 cups", 91, 1.8, 23, 0.5, .barbecue),
        .init("Pasta salad", "1 cup", 290, 7, 38, 12, .barbecue),
        .init("Grilled shrimp skewer", "1 skewer (6 shrimp)", 120, 23, 2, 2, .barbecue)
    ]

    static let popularPresets: [FoodPreset] = [
        "Chicken breast", "Banana", "Apple", "Boiled egg",
        "Greek yogurt", "Oatmeal", "Brown rice", "Salmon",
        "Avocado", "Black beans", "Water", "Coffee, black"
    ].compactMap { name in
        presets.first { $0.name == name }
    }
}
