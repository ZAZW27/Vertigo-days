import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';

enum MealSlot {
  morning,
  noon,
  night,
}

extension MealSlotInfo on MealSlot {
  String get label => switch (this) {
        MealSlot.morning => 'Morning',
        MealSlot.noon => 'Noon',
        MealSlot.night => 'Night',
      };

  String get mealType => switch (this) {
        MealSlot.morning => 'Breakfast',
        MealSlot.noon => 'Lunch',
        MealSlot.night => 'Dinner',
      };

  double get calorieShare => switch (this) {
        MealSlot.morning => 0.28,
        MealSlot.noon => 0.40,
        MealSlot.night => 0.32,
      };
}

enum _CulinaryRole {
  completeDish,
  staple,
  protein,
  veggieOrFruit,
  drinkOrDairy,
  snack,
}

class NonLocalCatalogMeal {
  const NonLocalCatalogMeal({
    required this.name,
    required this.slots,
    required this.role,
    required this.defaultGrams,
    required this.portionLabel,
    required this.kcalPer100g,
    required this.carbsPer100g,
    required this.proteinPer100g,
    required this.fatPer100g,
    required this.baseMinRp,
    required this.baseMaxRp,
  });

  final String name;
  final List<MealSlot> slots;
  final _CulinaryRole role;
  final double defaultGrams;
  final String portionLabel;
  final double kcalPer100g;
  final double carbsPer100g;
  final double proteinPer100g;
  final double fatPer100g;
  final int baseMinRp;
  final int baseMaxRp;

  PendingFoodDraft toDraft({double? gramsOverride}) {
    final g = gramsOverride ?? defaultGrams;
    final f = g / 100.0;
    return PendingFoodDraft(
      name: name,
      portionLabel: gramsOverride == null ? portionLabel : null,
      grams: g,
      kcal: kcalPer100g * f,
      carbs: carbsPer100g * f,
      protein: proteinPer100g * f,
      fat: fatPer100g * f,
      source: 'suggested',
      isAiEstimate: false,
    );
  }
}

class RecommendedSplit {
  const RecommendedSplit({
    required this.recommended,
    required this.others,
    this.nonLocalIdeas = const [],
  });

  final List<Food> recommended;
  final List<Food> others;
  final List<NonLocalCatalogMeal> nonLocalIdeas;
}

class CostEstimateRp {
  const CostEstimateRp({
    required this.cashMinRp,
    required this.cashMaxRp,
    required this.usedPantryStock,
  });

  final int cashMinRp;
  final int cashMaxRp;
  final bool usedPantryStock;

  String formatShort() {
    if (cashMaxRp <= 0 && usedPantryStock) return 'Rp 0 (from Pantry)';
    if (cashMaxRp <= 0) return '—';
    String k(int v) => v >= 1000
        ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k'
        : '$v';
    if ((cashMaxRp - cashMinRp).abs() < 1500) {
      return 'Rp ${k(cashMinRp)}';
    }
    return 'Rp ${k(cashMinRp)}–${k(cashMaxRp)}';
  }
}

/// Smart meal recommender, culinary pairing solver, Rupiah budget range
/// estimator, Pantry-stock prioritizer, and optional AI planner.
abstract final class MealPlanEngine {
  /// Curated Indonesian everyday meals outside the user's local library
  /// (used when "Include non-local foods" is ON).
  static const List<NonLocalCatalogMeal> nonLocalCatalog = [
    // Morning
    NonLocalCatalogMeal(
      name: 'Bubur Ayam Komplit',
      slots: [MealSlot.morning],
      role: _CulinaryRole.completeDish,
      defaultGrams: 300,
      portionLabel: '1 mangkuk',
      kcalPer100g: 124,
      carbsPer100g: 18.0,
      proteinPer100g: 6.8,
      fatPer100g: 2.8,
      baseMinRp: 10000,
      baseMaxRp: 15000,
    ),
    NonLocalCatalogMeal(
      name: 'Nasi Uduk + Telur Balado',
      slots: [MealSlot.morning],
      role: _CulinaryRole.completeDish,
      defaultGrams: 260,
      portionLabel: '1 porsi',
      kcalPer100g: 168,
      carbsPer100g: 23.0,
      proteinPer100g: 6.5,
      fatPer100g: 5.8,
      baseMinRp: 10000,
      baseMaxRp: 16000,
    ),
    NonLocalCatalogMeal(
      name: 'Roti Gandum + Telur Orak-Arik',
      slots: [MealSlot.morning],
      role: _CulinaryRole.completeDish,
      defaultGrams: 180,
      portionLabel: '1 porsi',
      kcalPer100g: 195,
      carbsPer100g: 21.0,
      proteinPer100g: 11.2,
      fatPer100g: 7.4,
      baseMinRp: 8000,
      baseMaxRp: 13000,
    ),
    NonLocalCatalogMeal(
      name: 'Oatmeal Pisang Susu',
      slots: [MealSlot.morning],
      role: _CulinaryRole.completeDish,
      defaultGrams: 280,
      portionLabel: '1 mangkuk',
      kcalPer100g: 132,
      carbsPer100g: 22.5,
      proteinPer100g: 5.2,
      fatPer100g: 2.6,
      baseMinRp: 7000,
      baseMaxRp: 12000,
    ),
    // Noon
    NonLocalCatalogMeal(
      name: 'Nasi Putih + Ayam Bakar Lalapan',
      slots: [MealSlot.noon, MealSlot.night],
      role: _CulinaryRole.completeDish,
      defaultGrams: 340,
      portionLabel: '1 porsi',
      kcalPer100g: 165,
      carbsPer100g: 20.5,
      proteinPer100g: 12.4,
      fatPer100g: 3.9,
      baseMinRp: 15000,
      baseMaxRp: 22000,
    ),
    NonLocalCatalogMeal(
      name: 'Nasi + Sayur Sop Ayam + Tempe',
      slots: [MealSlot.noon, MealSlot.night],
      role: _CulinaryRole.completeDish,
      defaultGrams: 380,
      portionLabel: '1 porsi',
      kcalPer100g: 135,
      carbsPer100g: 18.2,
      proteinPer100g: 8.6,
      fatPer100g: 3.4,
      baseMinRp: 12000,
      baseMaxRp: 18000,
    ),
    NonLocalCatalogMeal(
      name: 'Gado-Gado Lontong Telur',
      slots: [MealSlot.noon],
      role: _CulinaryRole.completeDish,
      defaultGrams: 320,
      portionLabel: '1 porsi',
      kcalPer100g: 152,
      carbsPer100g: 17.5,
      proteinPer100g: 7.4,
      fatPer100g: 6.2,
      baseMinRp: 12000,
      baseMaxRp: 17000,
    ),
    NonLocalCatalogMeal(
      name: 'Nasi Pecel Ayam + Tahu Tempe',
      slots: [MealSlot.noon],
      role: _CulinaryRole.completeDish,
      defaultGrams: 350,
      portionLabel: '1 porsi',
      kcalPer100g: 178,
      carbsPer100g: 20.0,
      proteinPer100g: 11.8,
      fatPer100g: 5.8,
      baseMinRp: 15000,
      baseMaxRp: 23000,
    ),
    // Night
    NonLocalCatalogMeal(
      name: 'Ikan Kembung Bakar + Nasi + Sayur Bening',
      slots: [MealSlot.night, MealSlot.noon],
      role: _CulinaryRole.completeDish,
      defaultGrams: 340,
      portionLabel: '1 porsi',
      kcalPer100g: 142,
      carbsPer100g: 17.0,
      proteinPer100g: 11.6,
      fatPer100g: 3.1,
      baseMinRp: 14000,
      baseMaxRp: 21000,
    ),
    NonLocalCatalogMeal(
      name: 'Capcay Ayam Kuah + Nasi',
      slots: [MealSlot.night, MealSlot.noon],
      role: _CulinaryRole.completeDish,
      defaultGrams: 350,
      portionLabel: '1 porsi',
      kcalPer100g: 128,
      carbsPer100g: 16.5,
      proteinPer100g: 8.4,
      fatPer100g: 3.2,
      baseMinRp: 13000,
      baseMaxRp: 19000,
    ),
    NonLocalCatalogMeal(
      name: 'Pepes Tahu Jamur + Telur Rebus + Nasi',
      slots: [MealSlot.night],
      role: _CulinaryRole.completeDish,
      defaultGrams: 300,
      portionLabel: '1 porsi',
      kcalPer100g: 138,
      carbsPer100g: 17.2,
      proteinPer100g: 9.2,
      fatPer100g: 3.8,
      baseMinRp: 10000,
      baseMaxRp: 15000,
    ),
  ];

  static double regionMultiplier(String regionTier) => switch (regionTier) {
        'java' => 0.80, // Java / affordable warung pricing (~10k-14k chicken)
        'outer' => 1.28, // Balikpapan / Kalimantan / outer islands (~15k-22k chicken)
        _ => 1.0,
      };

  static _CulinaryRole _classifyRole(String rawName) {
    final n = rawName.toLowerCase();
    if (n.contains('oreo') ||
        n.contains('biskuit') ||
        n.contains('cookie') ||
        n.contains('keripik') ||
        n.contains('coklat') ||
        n.contains('chocolate') ||
        n.contains('permen') ||
        n.contains('madu') ||
        n.contains('honey')) {
      return _CulinaryRole.snack;
    }
    if (n.contains('kopi') ||
        n.contains('coffee') ||
        n.contains('teh') ||
        n.contains('tea') ||
        n.contains('susu') ||
        n.contains('milk') ||
        n.contains('yogurt') ||
        n.contains('yoghurt')) {
      return _CulinaryRole.drinkOrDairy;
    }
    if (n.contains('nasi goreng') ||
        n.contains('mie goreng') ||
        n.contains('soto') ||
        n.contains('bakso') ||
        n.contains('bubur ayam') ||
        n.contains('gado') ||
        n.contains('rawon') ||
        n.contains('sate')) {
      return _CulinaryRole.completeDish;
    }
    if (n.contains('nasi') ||
        n.contains('rice') ||
        n.contains('roti') ||
        n.contains('bread') ||
        n.contains('oat') ||
        n.contains('granola') ||
        n.contains('kentang') ||
        n.contains('potato') ||
        n.contains('mie') ||
        n.contains('pasta')) {
      return _CulinaryRole.staple;
    }
    if (n.contains('ayam') ||
        n.contains('chicken') ||
        n.contains('ikan') ||
        n.contains('fish') ||
        n.contains('telur') ||
        n.contains('egg') ||
        n.contains('tempe') ||
        n.contains('tahu') ||
        n.contains('tofu') ||
        n.contains('daging') ||
        n.contains('sapi') ||
        n.contains('beef') ||
        n.contains('rendang') ||
        n.contains('sosis') ||
        n.contains('sausage') ||
        n.contains('keju') ||
        n.contains('cheese')) {
      return _CulinaryRole.protein;
    }
    return _CulinaryRole.veggieOrFruit;
  }

  static bool matchesSlot(Food food, MealSlot slot) {
    final lower = food.name.toLowerCase();
    final role = _classifyRole(lower);
    if (role == _CulinaryRole.snack) return false; // keep snacks in Others, not main meals!

    return switch (slot) {
      MealSlot.morning => lower.contains('oat') ||
          lower.contains('yogurt') ||
          lower.contains('granola') ||
          lower.contains('telur') ||
          lower.contains('egg') ||
          lower.contains('roti') ||
          lower.contains('bread') ||
          lower.contains('susu') ||
          lower.contains('milk') ||
          lower.contains('kopi') ||
          lower.contains('coffee') ||
          lower.contains('pisang') ||
          lower.contains('banana') ||
          lower.contains('buah') ||
          lower.contains('bubur') ||
          lower.contains('keju'),
      MealSlot.noon => role == _CulinaryRole.completeDish ||
          role == _CulinaryRole.staple ||
          role == _CulinaryRole.protein ||
          lower.contains('sayur'),
      MealSlot.night => (role == _CulinaryRole.protein ||
              role == _CulinaryRole.veggieOrFruit ||
              lower.contains('soto') ||
              lower.contains('sup') ||
              lower.contains('ikan') ||
              lower.contains('ayam') ||
              lower.contains('tempe') ||
              lower.contains('tahu') ||
              lower.contains('telur') ||
              lower.contains('nasi putih')) &&
          !lower.contains('kopi'),
    };
  }

  /// Realistic gram cap per culinary type so Vertigo never suggests 70g of
  /// instant coffee sachets or 400g of yogurt!
  static double adequateGramsForTarget(
    Food food, {
    required double targetKcal,
    PantryStockItem? pantryItem,
  }) {
    final lower = food.name.toLowerCase();
    final role = _classifyRole(lower);

    // Instant coffee / sachet powder -> strictly 1 sachet (~20g)
    if (lower.contains('saset') ||
        lower.contains('sachet') ||
        lower.contains('kopi')) {
      return lower.contains('saset') || lower.contains('sachet') ? 20.0 : 200.0;
    }

    // If stocked by piece in Pantry (e.g. Roti Bondy, Sosis, Telur), snap to whole pieces!
    if (pantryItem != null &&
        pantryItem.piecesLeft > 0 &&
        pantryItem.gramsPerPiece > 0) {
      final kcalPerPiece =
          ((food.kcalPer100g ?? 180) * pantryItem.gramsPerPiece) / 100.0;
      final rawPieces = kcalPerPiece > 10 ? (targetKcal / kcalPerPiece) : 2.0;
      final wholePieces =
          rawPieces.round().clamp(1, pantryItem.piecesLeft.floor().clamp(1, 4));
      return wholePieces * pantryItem.gramsPerPiece;
    }

    final (double minG, double maxG) = switch (role) {
      _CulinaryRole.snack => (20.0, 35.0),
      _CulinaryRole.drinkOrDairy => (150.0, 250.0),
      _CulinaryRole.protein => (60.0, 180.0),
      _CulinaryRole.staple => (70.0, 220.0),
      _CulinaryRole.completeDish => (200.0, 350.0),
      _CulinaryRole.veggieOrFruit => (80.0, 200.0),
    };

    final kcal100 = food.kcalPer100g;
    if (kcal100 == null || kcal100 <= 10) {
      return ((minG + maxG) / 20.0).round() * 10.0;
    }
    final raw = (targetKcal / kcal100) * 100.0;
    final clamped = raw.clamp(minG, maxG);
    return (clamped / 10.0).round() * 10.0;
  }

  /// Estimates cash cost range (Rupiah) for [grams] of a local [Food].
  /// Returns Rp 0 cash if covered by existing [pantryItem] stock!
  static CostEstimateRp estimateFoodCostRp({
    required Food food,
    required double grams,
    Map<int, FoodPriceRange> customPrices = const {},
    Map<int, PantryStockItem> pantryByFoodId = const {},
    String regionTier = 'standard',
  }) {
    final stocked = pantryByFoodId[food.id];
    if (stocked != null && stocked.piecesLeft >= 1) {
      return const CostEstimateRp(
        cashMinRp: 0,
        cashMaxRp: 0,
        usedPantryStock: true,
      );
    }

    final custom = customPrices[food.id];
    if (custom != null) {
      final mult = regionMultiplier(regionTier);
      final (mn, mx) = custom.estimateForGrams(grams);
      final adjMin = (((mn * mult) / 500).round() * 500).clamp(500, 999999);
      final adjMax = (((mx * mult) / 500).round() * 500).clamp(adjMin, 999999);
      return CostEstimateRp(
        cashMinRp: adjMin,
        cashMaxRp: adjMax,
        usedPantryStock: false,
      );
    }

    // Fallback heuristic Indonesian Rupiah range per 100g by category
    final mult = regionMultiplier(regionTier);
    final lower = food.name.toLowerCase();
    final (int baseMin100, int baseMax100) = lower.contains('sapi') ||
            lower.contains('beef') ||
            lower.contains('rendang') ||
            lower.contains('salmon')
        ? (12000, 18000)
        : lower.contains('ayam') ||
                lower.contains('chicken') ||
                lower.contains('ikan') ||
                lower.contains('fish')
            ? (6500, 10500)
            : lower.contains('telur') ||
                    lower.contains('egg') ||
                    lower.contains('tempe') ||
                    lower.contains('tahu')
                ? (2500, 4500)
                : lower.contains('nasi putih') || lower.contains('rice')
                    ? (1500, 2500)
                    : (3500, 6000);

    final factor = (grams / 100.0).clamp(0.25, 6.0);
    final minRp = ((baseMin100 * factor * mult) / 500).round() * 500;
    final maxRp = ((baseMax100 * factor * mult) / 500).round() * 500;
    return CostEstimateRp(
      cashMinRp: minRp,
      cashMaxRp: maxRp,
      usedPantryStock: false,
    );
  }

  static CostEstimateRp estimateCatalogMealCostRp(
    NonLocalCatalogMeal meal, {
    String regionTier = 'standard',
  }) {
    final mult = regionMultiplier(regionTier);
    return CostEstimateRp(
      cashMinRp: ((meal.baseMinRp * mult) / 500).round() * 500,
      cashMaxRp: ((meal.baseMaxRp * mult) / 500).round() * 500,
      usedPantryStock: false,
    );
  }

  /// Splits [allFoods] into `recommended` (for [slot], prioritizing Pantry stock,
  /// Favorites, and frequent logs) and `others` (retaining every remaining food),
  /// plus optional `nonLocalIdeas` when [includeNonLocal] is true.
  static RecommendedSplit splitBySlot({
    required List<Food> allFoods,
    required MealSlot slot,
    required Set<int> favoriteFoodIds,
    required Map<int, int> logCounts,
    Map<int, PantryStockItem> pantryByFoodId = const {},
    bool includeNonLocal = false,
  }) {
    final rec = <Food>[];
    final others = <Food>[];

    for (final f in allFoods) {
      final hasStock = (pantryByFoodId[f.id]?.piecesLeft ?? 0) > 0;
      if (matchesSlot(f, slot) ||
          (hasStock && _classifyRole(f.name) != _CulinaryRole.snack)) {
        rec.add(f);
      } else {
        others.add(f);
      }
    }

    int score(Food f) {
      var s = 0;
      if ((pantryByFoodId[f.id]?.piecesLeft ?? 0) > 0) s += 80; // use Pantry stock first!
      if (favoriteFoodIds.contains(f.id)) s += 50;
      s += (logCounts[f.id] ?? 0) * 10;
      if (f.lastUsedAt != null) s += 5;
      return s;
    }

    rec.sort((a, b) {
      final cmp = score(b).compareTo(score(a));
      return cmp != 0 ? cmp : a.name.compareTo(b.name);
    });
    others.sort((a, b) {
      final cmp = score(b).compareTo(score(a));
      return cmp != 0 ? cmp : a.name.compareTo(b.name);
    });

    if (rec.isEmpty && others.isNotEmpty) {
      final take = others.length < 3 ? others.length : 3;
      rec.addAll(others.sublist(0, take));
      others.removeRange(0, take);
    }

    final localNames = allFoods.map((f) => f.name.toLowerCase()).toSet();
    final nonLocal = includeNonLocal
        ? nonLocalCatalog
            .where((m) =>
                m.slots.contains(slot) &&
                !localNames.contains(m.name.toLowerCase()))
            .toList()
        : const <NonLocalCatalogMeal>[];

    return RecommendedSplit(
      recommended: rec,
      others: others,
      nonLocalIdeas: nonLocal,
    );
  }

  /// Offline culinary-aware, budget-aware, Pantry-first auto-generator!
  /// - Never pairs two complete dishes (e.g. 2 nasi gorengs).
  /// - Uses Pantry stock first (Rp 0 extra cash).
  /// - Respects [slotBudgetRp] when provided, and blends [includeNonLocal] dishes if enabled.
  static List<PendingFoodDraft> autoGenerateSlotOffline({
    required MealSlot slot,
    required List<Food> allFoods,
    required Set<int> favoriteFoodIds,
    required Map<int, int> logCounts,
    required int dailyCalorieGoal,
    Map<int, PantryStockItem> pantryByFoodId = const {},
    Map<int, FoodPriceRange> customPrices = const {},
    int? dailyBudgetRp,
    String regionTier = 'standard',
    bool includeNonLocal = false,
  }) {
    final slotTargetKcal =
        (dailyCalorieGoal * slot.calorieShare).clamp(250.0, 1400.0);
    final slotBudgetRp = dailyBudgetRp != null && dailyBudgetRp > 0
        ? (dailyBudgetRp * slot.calorieShare).round()
        : null;

    final split = splitBySlot(
      allFoods: allFoods,
      slot: slot,
      favoriteFoodIds: favoriteFoodIds,
      logCounts: logCounts,
      pantryByFoodId: pantryByFoodId,
      includeNonLocal: includeNonLocal,
    );

    // If non-local is enabled and fits budget nicely (or local pool lacks variety),
    // pick a balanced complete Indonesian dish when appropriate!
    if (includeNonLocal && split.nonLocalIdeas.isNotEmpty) {
      final affordableIdeas = split.nonLocalIdeas.where((idea) {
        if (slotBudgetRp == null) return true;
        final cost = estimateCatalogMealCostRp(idea, regionTier: regionTier);
        return cost.cashMinRp <= slotBudgetRp;
      }).toList();

      // If user has no Pantry stock for this slot, a curated balanced meal is super clean
      final hasPantryForSlot = split.recommended
          .any((f) => (pantryByFoodId[f.id]?.piecesLeft ?? 0) >= 1);
      if (!hasPantryForSlot && affordableIdeas.isNotEmpty) {
        final chosenIdea = affordableIdeas.first;
        final kcal100 = chosenIdea.kcalPer100g;
        final scaledGrams =
            (((slotTargetKcal / kcal100) * 100.0).clamp(180.0, 450.0) / 10.0)
                    .round() *
                10.0;
        return [chosenIdea.toDraft(gramsOverride: scaledGrams)];
      }
    }

    final pool = [
      ...split.recommended.where((f) => (f.kcalPer100g ?? 0) > 10),
      ...split.others.where((f) =>
          (f.kcalPer100g ?? 0) > 10 &&
          _classifyRole(f.name) != _CulinaryRole.snack),
    ];
    if (pool.isEmpty) return [];

    // Filter by budget if set (Pantry items cost Rp 0 so they ALWAYS pass!)
    bool fitsBudget(Food f, double g, int remainingRp) {
      if (slotBudgetRp == null) return true;
      final c = estimateFoodCostRp(
        food: f,
        grams: g,
        customPrices: customPrices,
        pantryByFoodId: pantryByFoodId,
        regionTier: regionTier,
      );
      return c.cashMinRp <= remainingRp;
    }

    var remainingBudget = slotBudgetRp ?? 999999999;

    // Option A: Structured Staple + Protein (+ Drink in Morning)
    final staples =
        pool.where((f) => _classifyRole(f.name) == _CulinaryRole.staple).toList();
    final proteins =
        pool.where((f) => _classifyRole(f.name) == _CulinaryRole.protein).toList();
    final completeDishes = pool
        .where((f) => _classifyRole(f.name) == _CulinaryRole.completeDish)
        .toList();
    final drinks = pool
        .where((f) => _classifyRole(f.name) == _CulinaryRole.drinkOrDairy)
        .toList();

    final drafts = <PendingFoodDraft>[];

    PendingFoodDraft makeDraft(Food f, double targetK) {
      final pItem = pantryByFoodId[f.id];
      final g = adequateGramsForTarget(f, targetKcal: targetK, pantryItem: pItem);
      String? label;
      if (pItem != null && pItem.gramsPerPiece > 0) {
        final pcs = (g / pItem.gramsPerPiece).round();
        if (pcs >= 1) label = '$pcs pcs';
      }
      final cost = estimateFoodCostRp(
        food: f,
        grams: g,
        customPrices: customPrices,
        pantryByFoodId: pantryByFoodId,
        regionTier: regionTier,
      );
      remainingBudget -= cost.cashMinRp;
      return PendingFoodDraft.fromFood(f, grams: g, portionLabel: label);
    }

    if (staples.isNotEmpty && proteins.isNotEmpty) {
      final st = staples.firstWhere(
        (f) => fitsBudget(f, 150, remainingBudget),
        orElse: () => staples.first,
      );
      drafts.add(makeDraft(st, slotTargetKcal * 0.50));

      final pr = proteins.firstWhere(
        (f) => f.id != st.id && fitsBudget(f, 100, remainingBudget),
        orElse: () => proteins.first,
      );
      if (pr.id != st.id) {
        drafts.add(makeDraft(pr, slotTargetKcal * 0.38));
      }

      if (slot == MealSlot.morning && drinks.isNotEmpty) {
        final dr = drinks.first;
        if (fitsBudget(dr, 150, remainingBudget)) {
          drafts.add(makeDraft(dr, slotTargetKcal * 0.15));
        }
      }
      return drafts;
    }

    // Option B: 1 Complete Dish (never 2 nasi gorengs!) + optional protein side
    if (completeDishes.isNotEmpty) {
      final dish = completeDishes.first;
      drafts.add(makeDraft(dish, slotTargetKcal * (proteins.isNotEmpty ? 0.72 : 1.0)));
      if (proteins.isNotEmpty) {
        final side = proteins.first;
        if (side.id != dish.id && fitsBudget(side, 60, remainingBudget)) {
          drafts.add(makeDraft(side, slotTargetKcal * 0.28));
        }
      }
      return drafts;
    }

    // Fallback: up to 2 distinct non-snack items
    for (final f in pool.take(2)) {
      drafts.add(makeDraft(f, slotTargetKcal * 0.5));
    }
    return drafts;
  }

  /// AI-powered meal planner with high-demand retry, budget constraint,
  /// Pantry awareness, and explicit `includeNonLocal` control!
  static Future<List<PendingFoodDraft>> autoGenerateSlotWithAi({
    required MealSlot slot,
    required List<Food> allFoods,
    required int dailyCalorieGoal,
    required AiConfig config,
    bool includeNonLocal = true,
    int? dailyBudgetRp,
    String regionTier = 'standard',
    List<PantryStockItem> pantryItems = const [],
  }) async {
    final key = config.apiKey?.trim() ?? '';
    if (key.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'No AI API key set in Settings.',
      );
    }
    if (config.provider != AiProviderKind.gemini &&
        config.provider != AiProviderKind.anthropic &&
        !AiConfig.isSafeBaseUrl(config.effectiveBaseUrl)) {
      throw const FoodLookupException(
        LookupFailureKind.invalidApiKey,
        'Custom AI base URL must use https://.',
      );
    }

    final slotTargetKcal = (dailyCalorieGoal * slot.calorieShare).round();
    final slotBudget = (dailyBudgetRp != null && dailyBudgetRp > 0)
        ? (dailyBudgetRp * slot.calorieShare).round()
        : null;
    final regionDesc = switch (regionTier) {
      'java' => 'Java Indonesia pricing (affordable warung)',
      'outer' => 'Balikpapan / Kalimantan Indonesia pricing (+25-30% higher)',
      _ => 'Indonesian everyday pricing',
    };
    final pantryDesc = pantryItems
        .where((p) => p.piecesLeft > 0)
        .map((p) => '${p.foodName} (${p.piecesLeft.round()} pcs in stock, Rp 0 extra cost)')
        .join(', ');
    final foodList = allFoods
        .take(35)
        .map((f) => '${f.name} (${f.kcalPer100g?.round() ?? 150} kcal/100g)')
        .join(', ');

    final sourceRule = includeNonLocal
        ? 'You MAY suggest realistic everyday Indonesian foods outside the saved list if they make a better meal, plus use stocked pantry items when suitable.'
        : 'STRICT RULE: Pick ONLY from the user\'s saved foods list below. Do NOT invent foods outside that list.';
    final budgetRule = slotBudget != null
        ? 'Keep total out-of-pocket cost for this meal under ~Rp $slotBudget ($regionDesc). Stocked pantry items cost Rp 0.'
        : '';

    final prompt =
        'Plan ONE realistic, appetizing ${slot.mealType} (${slot.label}) meal targeting ~$slotTargetKcal kcal. '
        'Never pair two heavy dishes like two fried rices, and keep coffee/snacks to 1 small serving. '
        '$sourceRule $budgetRule\n'
        '${pantryDesc.isNotEmpty ? "Pantry stock available: [$pantryDesc].\n" : ""}'
        'Saved foods: [$foodList].\n'
        'Return ONLY valid JSON: {"items":[{"name":"string","grams":number,"kcal_per_100g":number,"carbs_per_100g":number,"protein_per_100g":number,"fat_per_100g":number}]}';

    final client = http.Client();
    try {
      http.Response? response;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (config.provider == AiProviderKind.gemini) {
          response = await client
              .post(
                FoodLookupService.buildGeminiUri(model: config.selectedModel),
                headers: {
                  'Content-Type': 'application/json',
                  'x-goog-api-key': key,
                },
                body: jsonEncode({
                  'contents': [
                    {
                      'parts': [
                        {'text': prompt},
                      ],
                    },
                  ],
                  'generationConfig': {
                    'temperature': 0.35,
                    'responseMimeType': 'application/json',
                  },
                }),
              )
              .timeout(const Duration(seconds: 20));
        } else if (config.provider == AiProviderKind.anthropic) {
          response = await client
              .post(
                Uri.parse('https://api.anthropic.com/v1/messages'),
                headers: {
                  'Content-Type': 'application/json',
                  'x-api-key': key,
                  'anthropic-version': '2023-06-01',
                },
                body: jsonEncode({
                  'model': config.selectedModel,
                  'max_tokens': 500,
                  'messages': [
                    {'role': 'user', 'content': prompt},
                  ],
                }),
              )
              .timeout(const Duration(seconds: 20));
        } else {
          response = await client
              .post(
                Uri.parse('${config.effectiveBaseUrl}/chat/completions'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $key',
                },
                body: jsonEncode({
                  'model': config.selectedModel,
                  'temperature': 0.35,
                  'messages': [
                    {'role': 'user', 'content': prompt},
                  ],
                }),
              )
              .timeout(const Duration(seconds: 20));
        }

        if (response.statusCode == 502 ||
            response.statusCode == 503 ||
            response.statusCode == 504) {
          if (attempt < 2) {
            await Future<void>.delayed(Duration(seconds: attempt + 2));
            continue;
          }
        }
        break;
      }

      if (response == null || response.statusCode != 200) {
        throw FoodLookupException(
          LookupFailureKind.invalidResponse,
          '${config.providerDisplayName} returned HTTP ${response?.statusCode ?? 0}. Try Auto-fill (works offline) or retry.',
        );
      }

      final decoded = jsonDecode(response.body);
      String? text;
      if (config.provider == AiProviderKind.gemini) {
        final c = decoded['candidates'];
        if (c is List && c.isNotEmpty) {
          final p = c.first['content']?['parts'];
          if (p is List && p.isNotEmpty) text = p.first['text']?.toString();
        }
      } else if (config.provider == AiProviderKind.anthropic) {
        final c = decoded['content'];
        if (c is List && c.isNotEmpty) text = c.first['text']?.toString();
      } else {
        final c = decoded['choices'];
        if (c is List && c.isNotEmpty) {
          text = c.first['message']?['content']?.toString();
        }
      }
      if (text == null || text.trim().isEmpty) return [];

      var cleaned = text.trim();
      if (cleaned.startsWith('```')) {
        cleaned = cleaned
            .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
            .replaceFirst(RegExp(r'\s*```$'), '')
            .trim();
      }
      final parsed = jsonDecode(cleaned);
      final rawItems = parsed is Map && parsed['items'] is List
          ? parsed['items'] as List
          : (parsed is List ? parsed : const []);

      final foodByLower = {for (final f in allFoods) f.name.toLowerCase(): f};
      final drafts = <PendingFoodDraft>[];
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final grams = ((raw['grams'] is num)
                ? (raw['grams'] as num).toDouble()
                : double.tryParse(raw['grams']?.toString() ?? '') ?? 100.0)
            .clamp(15.0, 600.0);
        final matched = foodByLower[name.toLowerCase()];
        if (matched != null) {
          drafts.add(PendingFoodDraft.fromFood(matched, grams: grams));
        } else if (includeNonLocal) {
          final f = grams / 100.0;
          double? numVal(Object? v) =>
              v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
          final kcal100 = numVal(raw['kcal_per_100g']);
          final c100 = numVal(raw['carbs_per_100g']);
          final p100 = numVal(raw['protein_per_100g']);
          final fat100 = numVal(raw['fat_per_100g']);
          drafts.add(
            PendingFoodDraft(
              name: name,
              grams: grams,
              kcal: kcal100 != null ? kcal100 * f : null,
              carbs: c100 != null ? c100 * f : null,
              protein: p100 != null ? p100 * f : null,
              fat: fat100 != null ? fat100 * f : null,
              source: config.provider.name,
              isAiEstimate: true,
            ),
          );
        }
      }
      return drafts;
    } finally {
      client.close();
    }
  }

  /// Offline realistic daily Exercise Plan generator using exact MET * weight * hours math.
  static List<ParsedExerciseItem> autoGenerateExercisePlan({
    required int targetBurnKcal,
    required double bodyWeightKg,
  }) {
    final safeKg = bodyWeightKg.clamp(35.0, 200.0);
    final goalBurn = targetBurnKcal.clamp(100, 1800).toDouble();

    final pushUpMins = 8.0;
    final pushUpKcal = 5.0 * safeKg * (pushUpMins / 60.0);

    final squatMins = 9.0;
    final squatKcal = 5.5 * safeKg * (squatMins / 60.0);

    final strengthTotal = pushUpKcal + squatKcal;
    final remainingForCardio =
        (goalBurn - strengthTotal).clamp(60.0, 1400.0);

    final useJogging = goalBurn >= 240;
    final cardioName = useJogging ? 'Jogging' : 'Brisk Walking';
    final cardioMet = useJogging ? 7.5 : 4.5;
    final rawCardioMins = (remainingForCardio / (cardioMet * safeKg)) * 60.0;
    final cardioMins =
        ((rawCardioMins / 5.0).round() * 5.0).clamp(10.0, 90.0);
    final cardioKcal = cardioMet * safeKg * (cardioMins / 60.0);

    return [
      ParsedExerciseItem(
        exerciseName: '$cardioName (${cardioMins.round()} min)',
        category: 'cardio',
        durationMinutes: cardioMins,
        metValue: cardioMet,
        estimatedKcal: cardioKcal,
      ),
      ParsedExerciseItem(
        exerciseName: 'Push-ups',
        category: 'strength',
        durationMinutes: pushUpMins,
        metValue: 5.0,
        estimatedKcal: pushUpKcal,
        sets: 3,
        reps: 12,
      ),
      ParsedExerciseItem(
        exerciseName: 'Bodyweight Squats',
        category: 'strength',
        durationMinutes: squatMins,
        metValue: 5.5,
        estimatedKcal: squatKcal,
        sets: 3,
        reps: 15,
      ),
    ];
  }
}
