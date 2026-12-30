import 'package:drift/drift.dart';
import 'package:remah/data/db/app_database.dart';

/// Starter local foods so offline autocomplete, vague-food variants,
/// and portion shortcuts work immediately in Phase 2.
///
/// Labeled `source: 'starter'` (never labeled `tkpi`) and fully editable by the user.
Future<void> seedStarterFoodsIfEmpty(AppDatabase db) async {
  final existing = await (db.select(db.foods)..limit(1)).get();
  if (existing.isNotEmpty) return;

  final seeds = <_FoodSeed>[
    // Vague group: nasi goreng
    _FoodSeed(
      name: 'Nasi goreng (biasa)',
      genericGroup: 'nasi goreng',
      isGeneric: true,
      kcal: 175,
      protein: 5.5,
      carbs: 26.0,
      fat: 5.5,
      fiber: 1.2,
      sugar: 2.0,
      benefitNote: 'Quick energy from carbs; add egg or veggies for balance.',
      aliases: ['nasgor', 'fried rice'],
      portions: [('1 piring', 250, true), ('1/2 piring', 125, false)],
    ),
    _FoodSeed(
      name: 'Nasi goreng spesial',
      genericGroup: 'nasi goreng',
      kcal: 195,
      protein: 8.0,
      carbs: 25.0,
      fat: 7.0,
      fiber: 1.4,
      sugar: 2.5,
      benefitNote: 'Higher protein from egg and chicken toppings.',
      aliases: ['nasgor spesial'],
      portions: [('1 piring', 280, true)],
    ),
    _FoodSeed(
      name: 'Nasi goreng sosis',
      genericGroup: 'nasi goreng',
      kcal: 200,
      protein: 7.0,
      carbs: 24.5,
      fat: 8.0,
      fiber: 1.0,
      sugar: 2.2,
      benefitNote: 'Filling meal; moderate sodium from sausage.',
      aliases: ['nasgor sosis'],
      portions: [('1 piring', 260, true)],
    ),
    _FoodSeed(
      name: 'Nasi goreng mawut',
      genericGroup: 'nasi goreng',
      kcal: 190,
      protein: 6.5,
      carbs: 28.0,
      fat: 6.0,
      fiber: 1.5,
      sugar: 2.5,
      benefitNote: 'Carb-rich rice and noodle combo; high energy.',
      aliases: ['nasgor mawut', 'magelangan'],
      portions: [('1 piring', 300, true)],
    ),

    // Vague group: mie goreng
    _FoodSeed(
      name: 'Mie goreng (biasa)',
      genericGroup: 'mie goreng',
      isGeneric: true,
      kcal: 190,
      protein: 5.5,
      carbs: 29.0,
      fat: 6.0,
      fiber: 1.5,
      sugar: 3.0,
      benefitNote: 'Fast carbs; pair with protein like egg or tempe.',
      aliases: ['mi goreng', 'fried noodles'],
      portions: [('1 piring', 220, true), ('1 bungkus', 85, false)],
    ),
    _FoodSeed(
      name: 'Mie goreng telur',
      genericGroup: 'mie goreng',
      kcal: 205,
      protein: 8.2,
      carbs: 26.0,
      fat: 7.5,
      fiber: 1.5,
      sugar: 3.0,
      benefitNote: 'Added egg boosts protein and vitamin B12.',
      aliases: ['mi goreng telur', 'indomie telur'],
      portions: [('1 piring', 260, true)],
    ),

    // Vague group: bakso
    _FoodSeed(
      name: 'Bakso sapi (kuah)',
      genericGroup: 'bakso',
      isGeneric: true,
      kcal: 120,
      protein: 8.5,
      carbs: 11.0,
      fat: 4.5,
      fiber: 0.8,
      sugar: 1.0,
      benefitNote: 'Good protein and iron from beef meatballs.',
      aliases: ['bakso', 'meatball soup'],
      portions: [('1 mangkuk', 300, true), ('1 butir', 25, false)],
    ),
    _FoodSeed(
      name: 'Bakso urat',
      genericGroup: 'bakso',
      kcal: 135,
      protein: 10.0,
      carbs: 10.0,
      fat: 6.0,
      fiber: 0.8,
      sugar: 1.0,
      benefitNote: 'Rich in protein and collagen.',
      aliases: ['bakso urat'],
      portions: [('1 mangkuk', 320, true)],
    ),

    // Everyday Indonesian & common staples
    _FoodSeed(
      name: 'Nasi putih',
      kcal: 130,
      protein: 2.7,
      carbs: 28.2,
      fat: 0.3,
      fiber: 0.4,
      sugar: 0.1,
      benefitNote: 'Clean, easily digested energy source.',
      aliases: ['white rice', 'rice', 'nasi'],
      portions: [('1 piring', 150, true), ('1 centong', 100, false)],
    ),
    _FoodSeed(
      name: 'Tempe goreng',
      kcal: 225,
      protein: 18.0,
      carbs: 10.5,
      fat: 13.0,
      fiber: 4.0,
      sugar: 0.5,
      vitaminsJson: '{"Vitamin B2": "0.3 mg", "Vitamin B6": "0.2 mg"}',
      mineralsJson: '{"Iron": "2.7 mg", "Calcium": "110 mg"}',
      benefitNote: 'High plant protein, fiber, and gut-friendly fermented soy.',
      aliases: ['tempe', 'tempeh'],
      portions: [('1 potong', 50, true)],
    ),
    _FoodSeed(
      name: 'Tahu goreng',
      kcal: 150,
      protein: 10.5,
      carbs: 3.5,
      fat: 10.5,
      fiber: 1.0,
      sugar: 0.4,
      mineralsJson: '{"Calcium": "180 mg", "Iron": "1.8 mg"}',
      benefitNote: 'Light plant protein and calcium source.',
      aliases: ['tahu', 'tofu'],
      portions: [('1 potong', 50, true)],
    ),
    _FoodSeed(
      name: 'Telur rebus',
      kcal: 155,
      protein: 12.6,
      carbs: 1.1,
      fat: 10.6,
      fiber: 0.0,
      sugar: 1.1,
      vitaminsJson: '{"Vitamin B12": "1.1 mcg", "Vitamin D": "2.2 mcg"}',
      mineralsJson: '{"Iron": "1.2 mg", "Selenium": "30 mcg"}',
      benefitNote: 'Complete protein with choline and vitamin B12.',
      aliases: ['boiled egg', 'egg', 'telur'],
      portions: [('1 butir', 50, true)],
    ),
    _FoodSeed(
      name: 'Dada ayam panggang',
      kcal: 165,
      protein: 31.0,
      carbs: 0.0,
      fat: 3.6,
      fiber: 0.0,
      sugar: 0.0,
      vitaminsJson: '{"Vitamin B3": "13.7 mg", "Vitamin B6": "0.6 mg"}',
      mineralsJson: '{"Phosphorus": "228 mg", "Selenium": "27 mcg"}',
      benefitNote: 'Very lean, high-protein staple for muscle recovery.',
      aliases: ['chicken breast', 'dada ayam', 'ayam'],
      portions: [('1 potong', 120, true)],
    ),
    _FoodSeed(
      name: 'Greek yogurt',
      kcal: 73,
      protein: 10.0,
      carbs: 3.9,
      fat: 1.9,
      fiber: 0.0,
      sugar: 3.6,
      mineralsJson: '{"Calcium": "115 mg"}',
      benefitNote: 'High protein with probiotics and calcium.',
      aliases: ['yogurt', 'yoghurt'],
      portions: [('1 mangkuk', 150, true), ('1 sdm', 15, false)],
    ),
    _FoodSeed(
      name: 'Granola',
      kcal: 470,
      protein: 10.0,
      carbs: 64.0,
      fat: 20.0,
      fiber: 7.0,
      sugar: 20.0,
      benefitNote: 'Whole-grain fiber and sustained energy.',
      aliases: ['oats'],
      portions: [('1 sdm', 15, false), ('1 porsi', 45, true)],
    ),
    _FoodSeed(
      name: 'Blueberries',
      kcal: 57,
      protein: 0.7,
      carbs: 14.5,
      fat: 0.3,
      fiber: 2.4,
      sugar: 10.0,
      vitaminsJson: '{"Vitamin C": "9.7 mg", "Vitamin K": "19.3 mcg"}',
      benefitNote: 'Low-calorie antioxidants and vitamin C.',
      aliases: ['blueberry', 'beri'],
      portions: [('1 genggam', 50, true)],
    ),
    _FoodSeed(
      name: 'Madu',
      kcal: 304,
      protein: 0.3,
      carbs: 82.4,
      fat: 0.0,
      fiber: 0.2,
      sugar: 82.1,
      benefitNote: 'Natural quick-energy sweetener.',
      aliases: ['honey'],
      portions: [('1 sdm', 21, true), ('1 sdt', 7, false)],
    ),
    _FoodSeed(
      name: 'Kopi susu',
      kcal: 58,
      protein: 1.6,
      carbs: 8.5,
      fat: 1.8,
      fiber: 0.0,
      sugar: 7.5,
      benefitNote: 'Light caffeine boost; watch added sugar.',
      aliases: ['es kopi susu', 'iced latte', 'coffee'],
      portions: [('1 gelas', 250, true)],
    ),
  ];

  await db.transaction(() async {
    for (final seed in seeds) {
      final foodId = await db.into(db.foods).insert(
            FoodsCompanion.insert(
              name: seed.name,
              genericGroup: Value(seed.genericGroup),
              isGeneric: Value(seed.isGeneric),
              kcalPer100g: Value(seed.kcal),
              proteinPer100g: Value(seed.protein),
              carbsPer100g: Value(seed.carbs),
              fatPer100g: Value(seed.fat),
              fiberPer100g: Value(seed.fiber),
              sugarPer100g: Value(seed.sugar),
              vitaminsJson: Value(seed.vitaminsJson),
              mineralsJson: Value(seed.mineralsJson),
              benefitNote: Value(seed.benefitNote),
              source: const Value('starter'),
            ),
          );

      for (final alias in seed.aliases) {
        await db.into(db.foodAliases).insert(
              FoodAliasesCompanion.insert(foodId: foodId, alias: alias),
            );
      }
      for (final (label, grams, isDefault) in seed.portions) {
        await db.into(db.foodPortions).insert(
              FoodPortionsCompanion.insert(
                foodId: foodId,
                label: label,
                grams: grams,
                isDefault: Value(isDefault),
              ),
            );
      }
      await db.syncFoodFts(foodId);
    }
  });
}

class _FoodSeed {
  const _FoodSeed({
    required this.name,
    this.genericGroup,
    this.isGeneric = false,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
    this.sugar,
    this.vitaminsJson,
    this.mineralsJson,
    this.benefitNote,
    this.aliases = const [],
    this.portions = const [],
  });

  final String name;
  final String? genericGroup;
  final bool isGeneric;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final double? sugar;
  final String? vitaminsJson;
  final String? mineralsJson;
  final String? benefitNote;
  final List<String> aliases;
  final List<(String, double, bool)> portions;
}
