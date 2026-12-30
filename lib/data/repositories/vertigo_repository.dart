import 'package:drift/drift.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/data/db/app_database.dart';

class DayTargetConfig {
  const DayTargetConfig({
    required this.entryDate,
    this.mode = 'maintain', // 'burn' | 'maintain' | 'gain' | 'custom'
    this.calorieDelta = 0, // e.g. -500, -300, 0, +300, +500
    this.customCalorieGoal,
    this.burnExerciseGoal = 0,
    this.budgetRp,
    this.regionTier = 'standard', // 'java' | 'standard' | 'outer' (Balikpapan/Kalimantan)
  });

  final String entryDate;
  final String mode;
  final int calorieDelta;
  final int? customCalorieGoal;
  final int burnExerciseGoal;
  final int? budgetRp;
  final String regionTier;

  int effectiveCalorieGoal(int baseGoal) {
    if (mode == 'custom' && customCalorieGoal != null && customCalorieGoal! > 0) {
      return customCalorieGoal!;
    }
    return (baseGoal + calorieDelta).clamp(1000, 8000);
  }

  String shortBadge(int baseGoal) {
    final eff = effectiveCalorieGoal(baseGoal);
    final label = switch (mode) {
      'burn' => 'Cut ${calorieDelta >= 0 ? "-300" : "$calorieDelta"}',
      'gain' => 'Gain +${calorieDelta.abs()}',
      'custom' => 'Target $eff',
      _ => 'Maintain',
    };
    final burnPart = burnExerciseGoal > 0 ? ' · Burn $burnExerciseGoal' : '';
    final budgetPart = (budgetRp != null && budgetRp! > 0)
        ? ' · Rp ${(budgetRp! / 1000).round()}k'
        : '';
    return '$label$burnPart$budgetPart';
  }
}

class FoodPriceRange {
  const FoodPriceRange({
    required this.foodId,
    required this.priceMinRp,
    required this.priceMaxRp,
    this.perGrams = 100.0,
  });

  final int foodId;
  final int priceMinRp;
  final int priceMaxRp;
  final double perGrams;

  (int, int) estimateForGrams(double grams) {
    final ratio = (perGrams > 0 ? grams / perGrams : 1.0).clamp(0.1, 30.0);
    return ((priceMinRp * ratio).round(), (priceMaxRp * ratio).round());
  }
}

class PantryStockItem {
  const PantryStockItem({
    required this.id,
    this.foodId,
    required this.foodName,
    required this.piecesLeft,
    required this.piecesTotal,
    required this.gramsPerPiece,
    this.packPriceRp,
  });

  final int id;
  final int? foodId;
  final String foodName;
  final double piecesLeft;
  final double piecesTotal;
  final double gramsPerPiece;
  final int? packPriceRp;

  int? get pricePerPieceRp =>
      (packPriceRp != null && piecesTotal > 0)
          ? (packPriceRp! / piecesTotal).round()
          : null;
}

class PlannedExerciseItem {
  const PlannedExerciseItem({
    required this.id,
    required this.entryDate,
    required this.exerciseName,
    required this.category,
    this.durationMinutes,
    required this.metValue,
    required this.estimatedKcal,
    this.weightKg,
    this.sets,
    this.reps,
    this.isCompleted = false,
  });

  final int id;
  final String entryDate;
  final String exerciseName;
  final String category;
  final double? durationMinutes;
  final double metValue;
  final double estimatedKcal;
  final double? weightKg;
  final int? sets;
  final int? reps;
  final bool isCompleted;

  bool get isStrength => category == 'strength';

  String get subtitle {
    if (isStrength) {
      final wPart = (weightKg != null && weightKg! > 0)
          ? '${weightKg!.toStringAsFixed(weightKg == weightKg!.roundToDouble() ? 0 : 1)} kg · '
          : '';
      return '$wPart${reps ?? 10} × ${sets ?? 3}';
    }
    return '${(durationMinutes ?? 20).round()} min';
  }
}

class DiaryEntryWithItems {
  const DiaryEntryWithItems({
    required this.entry,
    required this.items,
    this.exercises = const [],
  });

  final Entry entry;
  final List<EntryItem> items;
  final List<ExerciseSet> exercises;

  bool get isExercise => entry.entryType == 'exercise';

  double get totalExerciseKcal =>
      exercises.fold(0.0, (sum, e) => sum + e.estimatedKcal);

  double get totalKcal => items
      .where((i) => i.itemStatus == 'ready')
      .fold(0.0, (sum, i) => sum + (i.kcal ?? 0));
  double get totalCarbs => items
      .where((i) => i.itemStatus == 'ready')
      .fold(0.0, (sum, i) => sum + (i.carbs ?? 0));
  double get totalProtein => items
      .where((i) => i.itemStatus == 'ready')
      .fold(0.0, (sum, i) => sum + (i.protein ?? 0));
  double get totalFat => items
      .where((i) => i.itemStatus == 'ready')
      .fold(0.0, (sum, i) => sum + (i.fat ?? 0));

  double? get totalFiber {
    final vals = items
        .where((i) => i.itemStatus == 'ready' && i.fiber != null)
        .map((i) => i.fiber!);
    return vals.isEmpty ? null : vals.reduce((a, b) => a + b);
  }

  double? get totalSugar {
    final vals = items
        .where((i) => i.itemStatus == 'ready' && i.sugar != null)
        .map((i) => i.sugar!);
    return vals.isEmpty ? null : vals.reduce((a, b) => a + b);
  }
}

class DayTotals {
  const DayTotals({
    required this.foodKcal,
    required this.exerciseKcal,
    required this.carbsG,
    required this.proteinG,
    required this.fatG,
  });

  final double foodKcal;
  final double exerciseKcal;
  final double carbsG;
  final double proteinG;
  final double fatG;

  double remainingKcal(int goal) => goal - foodKcal + exerciseKcal;
}

class PendingFoodDraft {
  const PendingFoodDraft({
    this.foodId,
    required this.name,
    this.portionLabel,
    this.grams,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.fiber,
    this.sugar,
    this.sodiumMg,
    this.vitaminsJson,
    this.mineralsJson,
    this.source,
    this.isAiEstimate = false,
    this.itemStatus = 'ready',
  });

  final int? foodId;
  final String name;
  final String? portionLabel;
  final double? grams;
  final double? kcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fiber;
  final double? sugar;
  final double? sodiumMg;
  final String? vitaminsJson;
  final String? mineralsJson;
  final String? source;
  final bool isAiEstimate;
  final String itemStatus;

  factory PendingFoodDraft.fromFood(
    Food food, {
    required double grams,
    String? portionLabel,
  }) {
    final factor = grams / 100.0;
    return PendingFoodDraft(
      foodId: food.id,
      name: food.name,
      portionLabel: portionLabel,
      grams: grams,
      kcal: food.kcalPer100g != null ? food.kcalPer100g! * factor : null,
      protein:
          food.proteinPer100g != null ? food.proteinPer100g! * factor : null,
      carbs: food.carbsPer100g != null ? food.carbsPer100g! * factor : null,
      fat: food.fatPer100g != null ? food.fatPer100g! * factor : null,
      fiber: food.fiberPer100g != null ? food.fiberPer100g! * factor : null,
      sugar: food.sugarPer100g != null ? food.sugarPer100g! * factor : null,
      sodiumMg:
          food.sodiumMgPer100g != null ? food.sodiumMgPer100g! * factor : null,
      vitaminsJson: food.vitaminsJson,
      mineralsJson: food.mineralsJson,
      source: food.source,
      isAiEstimate: food.isAiEstimate,
    );
  }
}

/// Staged new food resolved during a rename (online / AI) that must ONLY be
/// inserted into SQLite when the user presses "Save changes".
class StagedNewFoodSpec {
  const StagedNewFoodSpec({
    required this.name,
    this.kcalPer100g,
    this.carbsPer100g,
    this.proteinPer100g,
    this.fatPer100g,
    this.fiberPer100g,
    this.sugarPer100g,
    this.sodiumMgPer100g,
    this.vitaminsJson,
    this.mineralsJson,
    this.benefitNote,
    required this.source,
    this.sourceId,
    this.isAiEstimate = false,
    this.defaultPortionLabel,
    this.defaultPortionGrams,
  });

  final String name;
  final double? kcalPer100g;
  final double? carbsPer100g;
  final double? proteinPer100g;
  final double? fatPer100g;
  final double? fiberPer100g;
  final double? sugarPer100g;
  final double? sodiumMgPer100g;
  final String? vitaminsJson;
  final String? mineralsJson;
  final String? benefitNote;
  final String source;
  final String? sourceId;
  final bool isAiEstimate;
  final String? defaultPortionLabel;
  final double? defaultPortionGrams;
}

/// Atomic commit payload for one card inside the multi-food Diary edit sheet.
class DiaryItemEditCommit {
  const DiaryItemEditCommit({
    required this.originalItem,
    required this.name,
    required this.grams,
    this.portionLabel,
    this.linkedFoodId,
    this.stagedNewFood,
    this.kcalPer100g,
    this.carbsPer100g,
    this.proteinPer100g,
    this.fatPer100g,
    this.fiberPer100g,
    this.sugarPer100g,
    this.sodiumMgPer100g,
    this.vitaminsJson,
    this.mineralsJson,
    this.benefitNote,
    this.source,
    required this.isAiEstimate,
    required this.itemStatus,
    this.wasRenamed = false,
    this.updateSavedFoodGlobally = false,
  });

  final EntryItem originalItem;
  final String name;
  final double grams;
  final String? portionLabel;
  final int? linkedFoodId;
  final StagedNewFoodSpec? stagedNewFood;
  final double? kcalPer100g;
  final double? carbsPer100g;
  final double? proteinPer100g;
  final double? fatPer100g;
  final double? fiberPer100g;
  final double? sugarPer100g;
  final double? sodiumMgPer100g;
  final String? vitaminsJson;
  final String? mineralsJson;
  final String? benefitNote;
  final String? source;
  final bool isAiEstimate;
  final String itemStatus; // 'ready' | 'pending' | 'planned'
  final bool wasRenamed;
  final bool updateSavedFoodGlobally;
}

class VertigoRepository {
  VertigoRepository(this.db);

  final AppDatabase db;

  // --- Settings ---

  Stream<UserSetting> watchSettings() {
    return (db.select(db.userSettings)..where((t) => t.id.equals(1)))
        .watchSingle();
  }

  Future<void> updateSettings(UserSettingsCompanion companion) async {
    await (db.update(db.userSettings)..where((t) => t.id.equals(1)))
        .write(companion);
  }

  Future<void> completeFirstLaunch({
    required int calorieGoal,
    required int carbsGoalG,
    required int proteinGoalG,
    required int fatGoalG,
    required bool saveFoodsLocally,
    double? initialWeightKg,
    double? heightCm,
    String? birthDate,
  }) async {
    await updateSettings(
      UserSettingsCompanion(
        calorieGoal: Value(calorieGoal),
        carbsGoalG: Value(carbsGoalG),
        proteinGoalG: Value(proteinGoalG),
        fatGoalG: Value(fatGoalG),
        heightCm: heightCm != null ? Value(heightCm) : const Value.absent(),
        birthDate: birthDate != null ? Value(birthDate) : const Value.absent(),
        saveFoodsLocally: Value(saveFoodsLocally),
        onboardingCompleted: const Value(true),
      ),
    );
    if (initialWeightKg != null && initialWeightKg > 0) {
      await db.into(db.weights).insert(
            WeightsCompanion.insert(weightKg: initialWeightKg),
          );
    }
  }

  // --- Foods & FTS5 ---

  Future<List<Food>> searchFoods(String query, {int limit = 12}) async {
    if (query.trim().isEmpty) {
      return (db.select(db.foods)
            ..where((t) => t.isSavedToLibrary.equals(true))
            ..orderBy([
              (t) => OrderingTerm.desc(t.lastUsedAt),
              (t) => OrderingTerm.asc(t.name),
            ])
            ..limit(limit))
          .get();
    }
    return db.searchFoodsFts(query, limit: limit);
  }

  Stream<List<Food>> watchSavedFoods() {
    return (db.select(db.foods)
          ..where((t) => t.isSavedToLibrary.equals(true))
          ..orderBy([
            (t) => OrderingTerm.desc(t.lastUsedAt),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Future<List<Food>> getRecentFoods({int limit = 8}) {
    return (db.select(db.foods)
          ..where(
              (t) => t.isSavedToLibrary.equals(true) & t.lastUsedAt.isNotNull())
          ..orderBy([(t) => OrderingTerm.desc(t.lastUsedAt)])
          ..limit(limit))
        .get();
  }

  Future<List<FoodPortion>> getPortions(int foodId) {
    return (db.select(db.foodPortions)
          ..where((t) => t.foodId.equals(foodId))
          ..orderBy([(t) => OrderingTerm.desc(t.isDefault)]))
        .get();
  }

  /// Checks if a query matches a vague generic group (e.g. "nasi goreng")
  /// that has multiple variants in the local DB.
  Future<List<Food>> findVariantsForVagueQuery(String query) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return [];
    final variants = await (db.select(db.foods)
          ..where((t) =>
              t.genericGroup.lower().equals(normalized) &
              t.isSavedToLibrary.equals(true))
          ..orderBy([
            (t) => OrderingTerm.desc(t.isGeneric),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();
    return variants.length > 1 ? variants : [];
  }

  Future<int> saveCustomFood({
    int? existingId,
    required String name,
    double? kcalPer100g,
    double? proteinPer100g,
    double? carbsPer100g,
    double? fatPer100g,
    double? fiberPer100g,
    double? sugarPer100g,
    double? sodiumMgPer100g,
    String? vitaminsJson,
    String? mineralsJson,
    String? benefitNote,
    String source = 'user',
    String? sourceId,
    bool isAiEstimate = false,
    String? defaultPortionLabel,
    double? defaultPortionGrams,
  }) async {
    final settings = await db.getSettings();
    int id;
    if (existingId != null) {
      await (db.update(db.foods)..where((t) => t.id.equals(existingId))).write(
        FoodsCompanion(
          name: Value(name),
          kcalPer100g: Value(kcalPer100g),
          proteinPer100g: Value(proteinPer100g),
          carbsPer100g: Value(carbsPer100g),
          fatPer100g: Value(fatPer100g),
          fiberPer100g: Value(fiberPer100g),
          sugarPer100g: Value(sugarPer100g),
          sodiumMgPer100g: sodiumMgPer100g != null
              ? Value(sodiumMgPer100g)
              : const Value.absent(),
          benefitNote: Value(benefitNote),
          updatedAt: Value(DateTime.now()),
        ),
      );
      id = existingId;
    } else {
      id = await db.into(db.foods).insert(
            FoodsCompanion.insert(
              name: name,
              kcalPer100g: Value(kcalPer100g),
              proteinPer100g: Value(proteinPer100g),
              carbsPer100g: Value(carbsPer100g),
              fatPer100g: Value(fatPer100g),
              fiberPer100g: Value(fiberPer100g),
              sugarPer100g: Value(sugarPer100g),
              sodiumMgPer100g: Value(sodiumMgPer100g),
              vitaminsJson: Value(vitaminsJson),
              mineralsJson: Value(mineralsJson),
              benefitNote: Value(benefitNote),
              source: Value(source),
              sourceId: Value(sourceId),
              isAiEstimate: Value(isAiEstimate),
              isSavedToLibrary: Value(settings.saveFoodsLocally),
            ),
          );
      if (defaultPortionLabel != null &&
          defaultPortionLabel.isNotEmpty &&
          defaultPortionGrams != null &&
          defaultPortionGrams > 0) {
        await db.into(db.foodPortions).insert(
              FoodPortionsCompanion.insert(
                foodId: id,
                label: defaultPortionLabel,
                grams: defaultPortionGrams,
                isDefault: const Value(true),
              ),
            );
      }
      final defPrice = estimateDefaultPriceForFoodName(
        foodId: id,
        name: name,
        portionGrams: defaultPortionGrams,
      );
      await db.customStatement(
        '''
        INSERT OR IGNORE INTO food_prices (food_id, price_min_rp, price_max_rp, per_grams)
        VALUES (?, ?, ?, ?)
        ''',
        [
          defPrice.foodId,
          defPrice.priceMinRp,
          defPrice.priceMaxRp,
          defPrice.perGrams,
        ],
      );
    }
    await db.syncFoodFts(id);
    return id;
  }

  Future<void> upsertDefaultPortion(
    int foodId, {
    required String label,
    required double grams,
  }) async {
    if (grams <= 0 || label.trim().isEmpty) return;
    final existing = await (db.select(db.foodPortions)
          ..where((t) => t.foodId.equals(foodId) & t.isDefault.equals(true))
          ..limit(1))
        .getSingleOrNull();
    if (existing != null) {
      await (db.update(db.foodPortions)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        FoodPortionsCompanion(
          label: Value(label.trim()),
          grams: Value(grams),
        ),
      );
    } else {
      await db.into(db.foodPortions).insert(
            FoodPortionsCompanion.insert(
              foodId: foodId,
              label: label.trim(),
              grams: grams,
              isDefault: const Value(true),
            ),
          );
    }
  }

  Future<void> resolvePendingEntryItem({
    required EntryItem pendingItem,
    required PendingFoodDraft resolved,
  }) async {
    await (db.update(db.entryItems)..where((t) => t.id.equals(pendingItem.id)))
        .write(
      EntryItemsCompanion(
        foodId: Value(resolved.foodId),
        name: Value(resolved.name),
        portionLabel: Value(resolved.portionLabel),
        grams: Value(resolved.grams),
        kcal: Value(resolved.kcal),
        protein: Value(resolved.protein),
        carbs: Value(resolved.carbs),
        fat: Value(resolved.fat),
        fiber: Value(resolved.fiber),
        sugar: Value(resolved.sugar),
        sodiumMg: Value(resolved.sodiumMg),
        vitaminsJson: Value(resolved.vitaminsJson),
        mineralsJson: Value(resolved.mineralsJson),
        source: Value(resolved.source),
        isAiEstimate: Value(resolved.isAiEstimate),
        itemStatus: const Value('ready'),
      ),
    );

    // Check if any pending items remain in this entry
    final remainingPending = await (db.select(db.entryItems)
          ..where((t) =>
              t.entryId.equals(pendingItem.entryId) &
              t.itemStatus.equals('pending')))
        .get();
    await (db.update(db.entries)
          ..where((t) => t.id.equals(pendingItem.entryId)))
        .write(
      EntriesCompanion(
        status: Value(remainingPending.isEmpty ? 'ready' : 'pending'),
        isAiEstimate: Value(resolved.isAiEstimate),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteFood(int foodId) async {
    await (db.delete(db.foods)..where((t) => t.id.equals(foodId))).go();
    await db.syncFoodFts(foodId);
  }

  // --- Favorites ---

  Stream<List<Favorite>> watchFavorites() {
    return (db.select(db.favorites)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  Future<List<Favorite>> getFavorites() {
    return (db.select(db.favorites)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  Future<bool> isFoodFavorited(int foodId) async {
    final row = await (db.select(db.favorites)
          ..where((t) => t.foodId.equals(foodId) & t.kind.equals('food')))
        .getSingleOrNull();
    return row != null;
  }

  Future<void> toggleFoodFavorite(Food food, {double defaultGrams = 100}) async {
    final existing = await (db.select(db.favorites)
          ..where((t) => t.foodId.equals(food.id) & t.kind.equals('food')))
        .getSingleOrNull();
    if (existing != null) {
      await (db.delete(db.favorites)..where((t) => t.id.equals(existing.id)))
          .go();
    } else {
      await db.into(db.favorites).insert(
            FavoritesCompanion.insert(
              kind: const Value('food'),
              title: food.name,
              foodId: Value(food.id),
              defaultGrams: Value(defaultGrams),
            ),
          );
    }
  }

  // --- Diary Entries (snapshot-safe) ---

  Future<int> createFoodEntry({
    required String entryDate,
    required String rawText,
    required List<PendingFoodDraft> items,
  }) async {
    final hasPending = items.any((i) => i.itemStatus == 'pending');
    final hasAi = items.any((i) => i.isAiEstimate);
    return db.transaction(() async {
      final entryId = await db.into(db.entries).insert(
            EntriesCompanion.insert(
              entryDate: entryDate,
              rawText: rawText,
              entryType: const Value('food'),
              status: Value(hasPending ? 'pending' : 'ready'),
              isAiEstimate: Value(hasAi),
            ),
          );

      final now = DateTime.now();
      for (final item in items) {
        await db.into(db.entryItems).insert(
              EntryItemsCompanion.insert(
                entryId: entryId,
                foodId: Value(item.foodId),
                name: item.name,
                portionLabel: Value(item.portionLabel),
                grams: Value(item.grams),
                kcal: Value(item.kcal),
                protein: Value(item.protein),
                carbs: Value(item.carbs),
                fat: Value(item.fat),
                fiber: Value(item.fiber),
                sugar: Value(item.sugar),
                sodiumMg: Value(item.sodiumMg),
                vitaminsJson: Value(item.vitaminsJson),
                mineralsJson: Value(item.mineralsJson),
                source: Value(item.source),
                isAiEstimate: Value(item.isAiEstimate),
                itemStatus: Value(item.itemStatus),
              ),
            );
        if (item.foodId != null) {
          await (db.update(db.foods)..where((t) => t.id.equals(item.foodId!)))
              .write(FoodsCompanion(lastUsedAt: Value(now)));
          await _maybeAutoFavorite(item.foodId!,
              defaultGrams: item.grams ?? 100);
          await _consumePantryIfStocked(
            foodId: item.foodId!,
            gramsEaten: item.grams ?? 0,
          );
        }
      }
      return entryId;
    });
  }

  /// Automatically promotes a frequently eaten food into Favorites once it has
  /// been logged 3 times (if not already favorited).
  Future<void> _maybeAutoFavorite(
    int foodId, {
    required double defaultGrams,
  }) async {
    final rows = await db.customSelect(
      '''
      SELECT COUNT(*) AS cnt
      FROM entry_items ei
      WHERE ei.food_id = ? AND ei.item_status = 'ready'
      ''',
      variables: [Variable.withInt(foodId)],
    ).get();
    final count = rows.isNotEmpty ? rows.first.read<int>('cnt') : 0;
    if (count != 3) return;

    final existing = await (db.select(db.favorites)
          ..where((t) => t.foodId.equals(foodId)))
        .getSingleOrNull();
    if (existing != null) return;

    final food = await (db.select(db.foods)..where((t) => t.id.equals(foodId)))
        .getSingleOrNull();
    if (food == null) return;

    await db.into(db.favorites).insert(
          FavoritesCompanion.insert(
            kind: const Value('food'),
            title: food.name,
            foodId: Value(food.id),
            defaultGrams: Value(defaultGrams > 0 ? defaultGrams : 100),
          ),
        );
  }

  Future<void> updateEntryItemGrams(EntryItem item, double newGrams) async {
    if (newGrams <= 0) return;
    final oldGrams = item.grams;
    if (oldGrams != null && oldGrams > 0) {
      final ratio = newGrams / oldGrams;
      await (db.update(db.entryItems)..where((t) => t.id.equals(item.id)))
          .write(
        EntryItemsCompanion(
          grams: Value(newGrams),
          kcal: Value(item.kcal != null ? item.kcal! * ratio : null),
          protein: Value(item.protein != null ? item.protein! * ratio : null),
          carbs: Value(item.carbs != null ? item.carbs! * ratio : null),
          fat: Value(item.fat != null ? item.fat! * ratio : null),
          fiber: Value(item.fiber != null ? item.fiber! * ratio : null),
          sugar: Value(item.sugar != null ? item.sugar! * ratio : null),
          sodiumMg:
              Value(item.sodiumMg != null ? item.sodiumMg! * ratio : null),
        ),
      );
    }
  }

  /// Detailed edit for a Diary entry item (quantity/grams, portionLabel, and
  /// optional advanced per-100g nutrition + optional global saved-food update).
  Future<void> updateEntryItemDetailed({
    required EntryItem item,
    required String name,
    required double newGrams,
    String? portionLabel,
    double? kcalPer100g,
    double? carbsPer100g,
    double? proteinPer100g,
    double? fatPer100g,
    String? benefitNote,
    bool updateSavedFoodGlobally = false,
  }) async {
    if (newGrams <= 0) return;
    final f = newGrams / 100.0;
    final ratio =
        (item.grams != null && item.grams! > 0) ? newGrams / item.grams! : 1.0;

    await (db.update(db.entryItems)..where((t) => t.id.equals(item.id))).write(
      EntryItemsCompanion(
        name: Value(name),
        grams: Value(newGrams),
        portionLabel: Value(portionLabel),
        kcal: Value(kcalPer100g != null ? kcalPer100g * f : null),
        carbs: Value(carbsPer100g != null ? carbsPer100g * f : null),
        protein: Value(proteinPer100g != null ? proteinPer100g * f : null),
        fat: Value(fatPer100g != null ? fatPer100g * f : null),
        fiber: Value(item.fiber != null ? item.fiber! * ratio : null),
        sugar: Value(item.sugar != null ? item.sugar! * ratio : null),
        sodiumMg: Value(item.sodiumMg != null ? item.sodiumMg! * ratio : null),
      ),
    );

    if (updateSavedFoodGlobally && item.foodId != null) {
      await (db.update(db.foods)..where((t) => t.id.equals(item.foodId!)))
          .write(
        FoodsCompanion(
          name: Value(name),
          kcalPer100g: Value(kcalPer100g),
          carbsPer100g: Value(carbsPer100g),
          proteinPer100g: Value(proteinPer100g),
          fatPer100g: Value(fatPer100g),
          benefitNote: Value(benefitNote),
        ),
      );
      await db.syncFoodFts(item.foodId!);
    }
  }

  /// Atomically saves all edited foods in a Diary entry inside a single SQLite
  /// transaction. Any brand-new foods from rename lookups are created here on
  /// Save (never earlier), so discarding leaves zero rows behind.
  Future<void> saveEditedDiaryEntryBatch(
    List<DiaryItemEditCommit> commits, {
    Future<void> Function(int index, int? finalFoodId, String finalName)?
        onPersistPricing,
  }) async {
    if (commits.isEmpty) return;

    await db.transaction(() async {
      final settings = await db.getSettings();
      final affectedEntryIds = <int>{};
      final ftsIdsToSync = <int>{};

      for (var i = 0; i < commits.length; i++) {
        final c = commits[i];
        if (c.grams <= 0) continue;
        affectedEntryIds.add(c.originalItem.entryId);

        int? finalFoodId = c.linkedFoodId;

        // 1. If renamed to an online / AI food not yet in SQLite, create a NEW
        //    food row now (never overwriting the old saved food or past entries).
        if (c.stagedNewFood != null) {
          final spec = c.stagedNewFood!;
          if (settings.saveFoodsLocally) {
            final newId = await db.into(db.foods).insert(
                  FoodsCompanion.insert(
                    name: c.name,
                    kcalPer100g: Value(c.kcalPer100g ?? spec.kcalPer100g),
                    carbsPer100g: Value(c.carbsPer100g ?? spec.carbsPer100g),
                    proteinPer100g:
                        Value(c.proteinPer100g ?? spec.proteinPer100g),
                    fatPer100g: Value(c.fatPer100g ?? spec.fatPer100g),
                    fiberPer100g: Value(c.fiberPer100g ?? spec.fiberPer100g),
                    sugarPer100g: Value(c.sugarPer100g ?? spec.sugarPer100g),
                    sodiumMgPer100g:
                        Value(c.sodiumMgPer100g ?? spec.sodiumMgPer100g),
                    vitaminsJson: Value(c.vitaminsJson ?? spec.vitaminsJson),
                    mineralsJson: Value(c.mineralsJson ?? spec.mineralsJson),
                    benefitNote: Value(c.benefitNote ?? spec.benefitNote),
                    source: Value(spec.source),
                    sourceId: Value(spec.sourceId),
                    isAiEstimate: Value(c.isAiEstimate),
                    isSavedToLibrary: const Value(true),
                    lastUsedAt: Value(DateTime.now()),
                  ),
                );
            if (spec.defaultPortionLabel != null &&
                spec.defaultPortionLabel!.trim().isNotEmpty &&
                spec.defaultPortionGrams != null &&
                spec.defaultPortionGrams! > 0) {
              await db.into(db.foodPortions).insert(
                    FoodPortionsCompanion.insert(
                      foodId: newId,
                      label: spec.defaultPortionLabel!.trim(),
                      grams: spec.defaultPortionGrams!,
                      isDefault: const Value(true),
                    ),
                  );
            }
            final defPrice = estimateDefaultPriceForFoodName(
              foodId: newId,
              name: c.name,
              portionGrams: spec.defaultPortionGrams,
            );
            await db.customStatement(
              '''
              INSERT OR IGNORE INTO food_prices (food_id, price_min_rp, price_max_rp, per_grams)
              VALUES (?, ?, ?, ?)
              ''',
              [
                defPrice.foodId,
                defPrice.priceMinRp,
                defPrice.priceMaxRp,
                defPrice.perGrams,
              ],
            );
            finalFoodId = newId;
            ftsIdsToSync.add(newId);
          } else {
            finalFoodId = null;
          }
        } else if (c.updateSavedFoodGlobally &&
            !c.wasRenamed &&
            finalFoodId != null) {
          // Global library update is ONLY allowed when the item was NOT renamed!
          await (db.update(db.foods)..where((t) => t.id.equals(finalFoodId!)))
              .write(
            FoodsCompanion(
              kcalPer100g: Value(c.kcalPer100g),
              carbsPer100g: Value(c.carbsPer100g),
              proteinPer100g: Value(c.proteinPer100g),
              fatPer100g: Value(c.fatPer100g),
              fiberPer100g: Value(c.fiberPer100g),
              sugarPer100g: Value(c.sugarPer100g),
              benefitNote: Value(c.benefitNote),
              updatedAt: Value(DateTime.now()),
            ),
          );
          ftsIdsToSync.add(finalFoodId);
        }

        // 2. Persist any manual price / piece-pack edits inside the same transaction
        if (onPersistPricing != null) {
          await onPersistPricing(i, finalFoodId, c.name);
        }

        // 3. Update this Diary entry_items snapshot (unknowns stay null -> '-', never 0)
        final isUnresolvedPending = c.itemStatus == 'pending';
        final f = c.grams / 100.0;
        await (db.update(db.entryItems)
              ..where((t) => t.id.equals(c.originalItem.id)))
            .write(
          EntryItemsCompanion(
            foodId: Value(finalFoodId),
            name: Value(c.name),
            grams: Value(c.grams),
            portionLabel: Value(c.portionLabel),
            kcal: Value(
              !isUnresolvedPending && c.kcalPer100g != null
                  ? c.kcalPer100g! * f
                  : null,
            ),
            carbs: Value(
              !isUnresolvedPending && c.carbsPer100g != null
                  ? c.carbsPer100g! * f
                  : null,
            ),
            protein: Value(
              !isUnresolvedPending && c.proteinPer100g != null
                  ? c.proteinPer100g! * f
                  : null,
            ),
            fat: Value(
              !isUnresolvedPending && c.fatPer100g != null
                  ? c.fatPer100g! * f
                  : null,
            ),
            fiber: Value(
              !isUnresolvedPending && c.fiberPer100g != null
                  ? c.fiberPer100g! * f
                  : null,
            ),
            sugar: Value(
              !isUnresolvedPending && c.sugarPer100g != null
                  ? c.sugarPer100g! * f
                  : null,
            ),
            sodiumMg: Value(
              !isUnresolvedPending && c.sodiumMgPer100g != null
                  ? c.sodiumMgPer100g! * f
                  : null,
            ),
            vitaminsJson: Value(c.vitaminsJson),
            mineralsJson: Value(c.mineralsJson),
            source: Value(c.source),
            isAiEstimate: Value(c.isAiEstimate),
            itemStatus: Value(c.itemStatus),
          ),
        );
      }

      // 4. Sync parent entries status & isAiEstimate
      for (final entryId in affectedEntryIds) {
        final parent = await (db.select(db.entries)
              ..where((t) => t.id.equals(entryId)))
            .getSingleOrNull();
        if (parent == null) continue;
        final siblingItems = await (db.select(db.entryItems)
              ..where((t) => t.entryId.equals(entryId)))
            .get();
        final anyAi = siblingItems.any((it) => it.isAiEstimate);
        final anyPending = siblingItems.any((it) => it.itemStatus == 'pending');
        final nextStatus = parent.status == 'planned'
            ? 'planned'
            : (anyPending ? 'pending' : 'ready');

        await (db.update(db.entries)..where((t) => t.id.equals(entryId))).write(
          EntriesCompanion(
            status: Value(nextStatus),
            isAiEstimate: Value(anyAi),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      for (final fid in ftsIdsToSync) {
        await db.syncFoodFts(fid);
      }
    });
  }

  Future<void> deleteEntry(int entryId) async {
    await (db.delete(db.entries)..where((t) => t.id.equals(entryId))).go();
  }

  Future<List<DiaryEntryWithItems>> getEntriesForDate(String entryDate) async {
    final entryRows = await (db.select(db.entries)
          ..where((t) =>
              t.entryDate.equals(entryDate) & t.status.isNotValue('planned'))
          ..orderBy([(t) => OrderingTerm.desc(t.loggedAt)]))
        .get();
    if (entryRows.isEmpty) return const [];

    final ids = entryRows.map((e) => e.id).toList();
    final allItems = await (db.select(db.entryItems)
          ..where((t) => t.entryId.isIn(ids)))
        .get();
    final allEx = await (db.select(db.exerciseSets)
          ..where((t) => t.entryId.isIn(ids)))
        .get();

    final itemsByEntry = <int, List<EntryItem>>{};
    for (final it in allItems) {
      (itemsByEntry[it.entryId] ??= []).add(it);
    }
    final exByEntry = <int, List<ExerciseSet>>{};
    for (final ex in allEx) {
      (exByEntry[ex.entryId] ??= []).add(ex);
    }

    return entryRows
        .map(
          (entry) => DiaryEntryWithItems(
            entry: entry,
            items: itemsByEntry[entry.id] ?? const [],
            exercises: exByEntry[entry.id] ?? const [],
          ),
        )
        .toList();
  }

  DateTime _timestampForEntryDate(String entryDate) {
    final now = DateTime.now();
    final parts = entryDate.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d, now.hour, now.minute, now.second);
      }
    }
    return now;
  }

  Future<int> createExerciseEntry({
    required String entryDate,
    required String rawText,
    required List<ParsedExerciseItem> exercises,
  }) async {
    final loggedAt = _timestampForEntryDate(entryDate);
    return db.transaction(() async {
      final entryId = await db.into(db.entries).insert(
            EntriesCompanion.insert(
              entryDate: entryDate,
              loggedAt: Value(loggedAt),
              rawText: rawText,
              entryType: const Value('exercise'),
              status: const Value('ready'),
              isAiEstimate: const Value(false),
            ),
          );
      for (final ex in exercises) {
        await db.into(db.exerciseSets).insert(
              ExerciseSetsCompanion.insert(
                entryId: entryId,
                exerciseName: ex.exerciseName,
                category: Value(ex.category),
                durationMinutes: Value(ex.durationMinutes),
                weightKg: Value(ex.weightKg),
                sets: Value(ex.sets),
                reps: Value(ex.reps),
                metValue: ex.metValue,
                estimatedKcal: ex.estimatedKcal,
                loggedAt: Value(loggedAt),
              ),
            );
      }
      return entryId;
    });
  }

  Future<Map<String, String>> getDailySummaryLabels({
    required int calorieGoal,
  }) async {
    final rows = await db.customSelect('''
      SELECT e.entry_date AS d,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.kcal ELSE 0 END), 0) AS total_kcal,
             SUM(CASE WHEN ei.item_status = 'ready' THEN 1 ELSE 0 END) AS ready_count
      FROM entries e
      LEFT JOIN entry_items ei ON ei.entry_id = e.id
      WHERE e.entry_type = 'food'
      GROUP BY e.entry_date
    ''').get();

    final map = <String, String>{};
    for (final row in rows) {
      final d = row.read<String>('d');
      final kcal = row.read<double>('total_kcal').round();
      final count = row.readNullable<int>('ready_count') ?? 0;
      if (count > 0) {
        final diff = calorieGoal - kcal;
        map[d] = diff >= 0 ? '$kcal kcal' : '$kcal kcal (+${-diff})';
      }
    }

    // Also include dates that have Planned meals (when no realised food logs exist yet)
    final planRows = await db.customSelect('''
      SELECT e.entry_date AS d,
             COALESCE(SUM(ei.kcal), 0) AS plan_kcal,
             COUNT(ei.id) AS cnt
      FROM entries e
      INNER JOIN entry_items ei ON ei.entry_id = e.id
      WHERE e.status = 'planned'
      GROUP BY e.entry_date
    ''').get();
    for (final row in planRows) {
      final d = row.read<String>('d');
      final cnt = row.read<int>('cnt');
      final kcal = row.read<double>('plan_kcal').round();
      if (cnt > 0 && !map.containsKey(d)) {
        map[d] = 'Plan · $kcal kcal';
      }
    }

    // Include dates that only have Planned Exercises so far
    final exPlanRows = await db.customSelect('''
      SELECT entry_date AS d,
             COALESCE(SUM(estimated_kcal), 0) AS burn_kcal,
             COUNT(id) AS cnt
      FROM planned_exercises
      GROUP BY entry_date
    ''').get();
    for (final row in exPlanRows) {
      final d = row.read<String>('d');
      final cnt = row.read<int>('cnt');
      final burn = row.read<double>('burn_kcal').round();
      if (cnt > 0 && !map.containsKey(d)) {
        map[d] = 'Plan · -$burn kcal';
      }
    }
    return map;
  }

  Future<Set<String>> getOverGoalDates({required int calorieGoal}) async {
    final rows = await db.customSelect('''
      SELECT e.entry_date AS d,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.kcal ELSE 0 END), 0) AS total_kcal
      FROM entries e
      INNER JOIN entry_items ei ON ei.entry_id = e.id
      WHERE e.entry_type = 'food'
      GROUP BY e.entry_date
      HAVING total_kcal > ?
    ''', variables: [Variable.withInt(calorieGoal)]).get();

    return rows.map((r) => r.read<String>('d')).toSet();
  }

  // --- Water ---

  Future<int> getWaterGlassesForDate(String date) async {
    final rows = await (db.select(db.waterLogs)
          ..where((t) => t.logDate.equals(date)))
        .get();
    return rows.fold<int>(0, (sum, r) => sum + r.glasses);
  }

  Future<void> addWaterGlass(String date) async {
    await db.into(db.waterLogs).insert(
          WaterLogsCompanion.insert(logDate: date, glasses: const Value(1)),
        );
  }

  Future<void> undoLastWaterGlass(String date) async {
    final last = await (db.select(db.waterLogs)
          ..where((t) => t.logDate.equals(date))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(1))
        .getSingleOrNull();
    if (last != null) {
      await (db.delete(db.waterLogs)..where((t) => t.id.equals(last.id))).go();
    }
  }

  // --- Weights ---

  Future<List<Weight>> getWeights() {
    return (db.select(db.weights)
          ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]))
        .get();
  }

  Future<Weight?> getLatestWeight() {
    return (db.select(db.weights)
          ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<int> addWeight(double weightKg, {DateTime? recordedAt}) {
    return db.into(db.weights).insert(
          WeightsCompanion.insert(
            weightKg: weightKg,
            recordedAt: recordedAt != null
                ? Value(recordedAt)
                : const Value.absent(),
          ),
        );
  }

  Future<void> updateWeight(int id, double weightKg, DateTime recordedAt) async {
    await (db.update(db.weights)..where((t) => t.id.equals(id))).write(
      WeightsCompanion(
        weightKg: Value(weightKg),
        recordedAt: Value(recordedAt),
      ),
    );
  }

  Future<void> deleteWeight(int id) async {
    await (db.delete(db.weights)..where((t) => t.id.equals(id))).go();
  }

  // --- Body Measurements (waist & neck only) ---

  Future<List<Measurement>> getMeasurements() {
    return (db.select(db.measurements)
          ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]))
        .get();
  }

  Future<Measurement?> getLatestMeasurement() {
    return (db.select(db.measurements)
          ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<int> addMeasurement({
    required double waistCm,
    required double neckCm,
    DateTime? recordedAt,
  }) {
    return db.into(db.measurements).insert(
          MeasurementsCompanion.insert(
            waistCm: waistCm,
            neckCm: neckCm,
            recordedAt: recordedAt != null
                ? Value(recordedAt)
                : const Value.absent(),
          ),
        );
  }

  // --- Strength Progress ---

  Future<List<ExerciseSet>> getAllStrengthSets() async {
    final rows = await db.customSelect('''
      SELECT es.*, e.entry_date AS parent_entry_date
      FROM exercise_sets es
      INNER JOIN entries e ON e.id = es.entry_id
      WHERE es.category = 'strength'
      ORDER BY e.entry_date ASC, es.logged_at ASC
    ''', readsFrom: {db.exerciseSets, db.entries}).get();
    return rows.map((row) {
      final base = db.exerciseSets.map(row.data);
      final parentDate = row.read<String>('parent_entry_date');
      final parts = parentDate.split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null &&
            m != null &&
            d != null &&
            (base.loggedAt.year != y ||
                base.loggedAt.month != m ||
                base.loggedAt.day != d)) {
          return base.copyWith(
            loggedAt: DateTime(
              y,
              m,
              d,
              base.loggedAt.hour,
              base.loggedAt.minute,
              base.loggedAt.second,
            ),
          );
        }
      }
      return base;
    }).toList();
  }

  // --- Weekly Summary ---

  Future<List<({String date, double kcal, double carbs, double protein, double fat})>>
      getDailyTotalsRange(String startDate, String endDate) async {
    final rows = await db.customSelect('''
      SELECT e.entry_date AS d,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.kcal ELSE 0 END), 0) AS kcal,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.carbs ELSE 0 END), 0) AS carbs,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.protein ELSE 0 END), 0) AS protein,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.fat ELSE 0 END), 0) AS fat
      FROM entries e
      LEFT JOIN entry_items ei ON ei.entry_id = e.id
      WHERE e.entry_type = 'food' AND e.entry_date >= ? AND e.entry_date <= ?
      GROUP BY e.entry_date
      ORDER BY e.entry_date ASC
    ''', variables: [
      Variable.withString(startDate),
      Variable.withString(endDate),
    ]).get();

    return rows
        .map(
          (r) => (
            date: r.read<String>('d'),
            kcal: r.read<double>('kcal'),
            carbs: r.read<double>('carbs'),
            protein: r.read<double>('protein'),
            fat: r.read<double>('fat'),
          ),
        )
        .toList();
  }

  // --- Meal Planning (Phase 7) ---

  Future<List<Food>> getAllFoods() {
    return (db.select(db.foods)
          ..where((t) => t.isSavedToLibrary.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
  }

  /// Returns log counts per foodId for ranking frequently eaten foods in Plan.
  Future<Map<int, int>> getFoodLogCounts() async {
    final rows = await db.customSelect('''
      SELECT ei.food_id AS fid, COUNT(*) AS cnt
      FROM entry_items ei
      WHERE ei.food_id IS NOT NULL AND ei.item_status = 'ready'
      GROUP BY ei.food_id
    ''').get();
    return {
      for (final r in rows) r.read<int>('fid'): r.read<int>('cnt'),
    };
  }

  /// Adds planned items under a slot ('Morning' | 'Noon' | 'Night') for [entryDate].
  Future<int> addPlannedMealItems({
    required String entryDate,
    required String slot,
    required List<PendingFoodDraft> items,
  }) async {
    final slotTag = 'Plan · $slot';
    final existing = await (db.select(db.entries)
          ..where((t) =>
              t.entryDate.equals(entryDate) &
              t.status.equals('planned') &
              t.rawText.equals(slotTag)))
        .getSingleOrNull();

    final entryId = existing?.id ??
        await db.into(db.entries).insert(
              EntriesCompanion.insert(
                entryDate: entryDate,
                rawText: slotTag,
                entryType: const Value('food'),
                status: const Value('planned'),
              ),
            );

    for (final item in items) {
      await db.into(db.entryItems).insert(
            EntryItemsCompanion.insert(
              entryId: entryId,
              foodId: Value(item.foodId),
              name: item.name,
              portionLabel: Value(item.portionLabel),
              grams: Value(item.grams),
              kcal: Value(item.kcal),
              protein: Value(item.protein),
              carbs: Value(item.carbs),
              fat: Value(item.fat),
              fiber: Value(item.fiber),
              sugar: Value(item.sugar),
              sodiumMg: Value(item.sodiumMg),
              source: Value(item.source),
              isAiEstimate: Value(item.isAiEstimate),
              itemStatus: const Value('planned'),
            ),
          );
    }
    return entryId;
  }

  Future<List<DiaryEntryWithItems>> getPlannedEntriesForDate(
    String entryDate,
  ) async {
    final entryRows = await (db.select(db.entries)
          ..where((t) =>
              t.entryDate.equals(entryDate) & t.status.equals('planned')))
        .get();
    if (entryRows.isEmpty) return const [];

    final ids = entryRows.map((e) => e.id).toList();
    final allItems = await (db.select(db.entryItems)
          ..where((t) => t.entryId.isIn(ids)))
        .get();
    final itemsByEntry = <int, List<EntryItem>>{};
    for (final it in allItems) {
      (itemsByEntry[it.entryId] ??= []).add(it);
    }

    final results = <DiaryEntryWithItems>[];
    for (final entry in entryRows) {
      final items = itemsByEntry[entry.id];
      if (items != null && items.isNotEmpty) {
        results.add(DiaryEntryWithItems(entry: entry, items: items));
      }
    }
    return results;
  }

  Future<void> deletePlannedItem(int itemId) async {
    final existing = await (db.select(db.entryItems)
          ..where((t) => t.id.equals(itemId)))
        .getSingleOrNull();
    if (existing != null &&
        existing.itemStatus == 'ready' &&
        existing.foodId != null) {
      await _restorePantryIfStocked(
        foodId: existing.foodId!,
        gramsRestored: existing.grams ?? 0,
      );
    }
    await (db.delete(db.entryItems)..where((t) => t.id.equals(itemId))).go();
  }

  /// Toggles a planned meal item between Planned ('planned' = ☐) and
  /// Realised/Eaten ('ready' = ☑) while keeping it in the Day Plan checklist!
  Future<void> togglePlannedMealItemCompleted({
    required EntryItem item,
    required bool completed,
  }) async {
    final nextStatus = completed ? 'ready' : 'planned';
    if (item.itemStatus == nextStatus) return;

    await (db.update(db.entryItems)..where((t) => t.id.equals(item.id))).write(
      EntryItemsCompanion(itemStatus: Value(nextStatus)),
    );

    if (item.foodId != null) {
      if (completed) {
        await (db.update(db.foods)..where((t) => t.id.equals(item.foodId!)))
            .write(FoodsCompanion(lastUsedAt: Value(DateTime.now())));
        await _consumePantryIfStocked(
          foodId: item.foodId!,
          gramsEaten: item.grams ?? 0,
        );
        await _maybeAutoFavorite(
          item.foodId!,
          defaultGrams: item.grams ?? 100,
        );
      } else {
        await _restorePantryIfStocked(
          foodId: item.foodId!,
          gramsRestored: item.grams ?? 0,
        );
      }
    }
  }

  /// Marks every item in a planned meal slot as completed (☑) or uncompleted (☐).
  Future<void> setPlannedSlotCompleted(int entryId, bool completed) async {
    final items = await (db.select(db.entryItems)
          ..where((t) => t.entryId.equals(entryId)))
        .get();
    for (final it in items) {
      await togglePlannedMealItemCompleted(item: it, completed: completed);
    }
  }

  Future<void> clearPlannedSlot(String entryDate, String slot) async {
    final slotTag = 'Plan · $slot';
    await (db.delete(db.entries)
          ..where((t) =>
              t.entryDate.equals(entryDate) &
              t.status.equals('planned') &
              t.rawText.equals(slotTag)))
        .go();
  }

  /// Promotes a planned meal entry straight into the real Diary for its date,
  /// and decrements any matching Pantry piece stock automatically.
  Future<void> logPlannedEntryToDiary(int entryId) async {
    final items = await (db.select(db.entryItems)
          ..where((t) => t.entryId.equals(entryId)))
        .get();
    await (db.update(db.entries)..where((t) => t.id.equals(entryId))).write(
      EntriesCompanion(
        status: const Value('ready'),
        loggedAt: Value(DateTime.now()),
      ),
    );
    await (db.update(db.entryItems)..where((t) => t.entryId.equals(entryId)))
        .write(const EntryItemsCompanion(itemStatus: Value('ready')));
    for (final it in items) {
      if (it.foodId != null && it.itemStatus != 'ready') {
        await _consumePantryIfStocked(
          foodId: it.foodId!,
          gramsEaten: it.grams ?? 0,
        );
      }
    }
  }

  /// Promotes a single planned item into its own logged Diary entry.
  Future<void> logSinglePlannedItemToDiary({
    required String entryDate,
    required EntryItem item,
  }) async {
    await createFoodEntry(
      entryDate: entryDate,
      rawText: item.portionLabel != null
          ? '${item.portionLabel} ${item.name}'
          : '${item.grams?.round() ?? 100}g ${item.name}',
      items: [
        PendingFoodDraft(
          foodId: item.foodId,
          name: item.name,
          portionLabel: item.portionLabel,
          grams: item.grams,
          kcal: item.kcal,
          protein: item.protein,
          carbs: item.carbs,
          fat: item.fat,
          fiber: item.fiber,
          sugar: item.sugar,
          sodiumMg: item.sodiumMg,
          source: item.source,
          isAiEstimate: item.isAiEstimate,
        ),
      ],
    );
    await deletePlannedItem(item.id);
  }

  /// Returns all dates that currently have at least 1 planned meal or planned exercise, ordered ascending.
  Future<List<String>> getAllPlannedDates() async {
    final rows = await db.customSelect('''
      SELECT d FROM (
        SELECT DISTINCT e.entry_date AS d
        FROM entries e
        INNER JOIN entry_items ei ON ei.entry_id = e.id
        WHERE e.status = 'planned'
        UNION
        SELECT DISTINCT entry_date AS d
        FROM planned_exercises
      )
      ORDER BY d ASC
    ''').get();
    return rows.map((r) => r.read<String>('d')).toList();
  }

  // --- Planned Exercises (Plan vs. Realisation) ---

  Future<List<PlannedExerciseItem>> getPlannedExercisesForDate(
    String entryDate,
  ) async {
    final rows = await db.customSelect(
      'SELECT * FROM planned_exercises WHERE entry_date = ? ORDER BY id ASC',
      variables: [Variable.withString(entryDate)],
    ).get();
    return rows
        .map(
          (r) => PlannedExerciseItem(
            id: r.read<int>('id'),
            entryDate: r.read<String>('entry_date'),
            exerciseName: r.read<String>('exercise_name'),
            category: r.read<String>('category'),
            durationMinutes: r.readNullable<double>('duration_minutes'),
            metValue: r.read<double>('met_value'),
            estimatedKcal: r.read<double>('estimated_kcal'),
            weightKg: r.readNullable<double>('weight_kg'),
            sets: r.readNullable<int>('sets'),
            reps: r.readNullable<int>('reps'),
            isCompleted: r.read<int>('is_completed') == 1,
          ),
        )
        .toList();
  }

  Future<void> addPlannedExercises({
    required String entryDate,
    required List<ParsedExerciseItem> items,
  }) async {
    if (items.isEmpty) return;
    await db.transaction(() async {
      for (final ex in items) {
        await db.customStatement(
          '''
          INSERT INTO planned_exercises (
            entry_date, exercise_name, category, duration_minutes,
            met_value, estimated_kcal, weight_kg, sets, reps, is_completed
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          ''',
          [
            entryDate,
            ex.exerciseName,
            ex.category,
            ex.durationMinutes,
            ex.metValue,
            ex.estimatedKcal,
            ex.weightKg,
            ex.sets,
            ex.reps,
          ],
        );
      }
    });
  }

  Future<void> clearPlannedExercisesForDate(String entryDate) async {
    await db.customStatement(
      'DELETE FROM planned_exercises WHERE entry_date = ?',
      [entryDate],
    );
  }

  Future<void> togglePlannedExerciseCompleted(int id, bool completed) async {
    await db.customStatement(
      'UPDATE planned_exercises SET is_completed = ? WHERE id = ?',
      [completed ? 1 : 0, id],
    );
  }

  Future<void> deletePlannedExercise(int id) async {
    await db.customStatement(
      'DELETE FROM planned_exercises WHERE id = ?',
      [id],
    );
  }

  // --- Per-Day Calorie / Burn / Gain / Budget Target ---

  Future<DayTargetConfig> getDayTarget(String entryDate) async {
    final rows = await db.customSelect(
      'SELECT * FROM day_targets WHERE entry_date = ? LIMIT 1',
      variables: [Variable.withString(entryDate)],
    ).get();
    if (rows.isEmpty) return DayTargetConfig(entryDate: entryDate);
    final r = rows.first;
    return DayTargetConfig(
      entryDate: entryDate,
      mode: r.read<String>('mode'),
      calorieDelta: r.read<int>('calorie_delta'),
      customCalorieGoal: r.readNullable<int>('custom_calorie_goal'),
      burnExerciseGoal: r.read<int>('burn_exercise_goal'),
      budgetRp: r.readNullable<int>('budget_rp'),
      regionTier: r.read<String>('region_tier'),
    );
  }

  Future<void> saveDayTarget(DayTargetConfig cfg) async {
    await db.customStatement(
      '''
      INSERT INTO day_targets (
        entry_date, mode, calorie_delta, custom_calorie_goal,
        burn_exercise_goal, budget_rp, region_tier
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(entry_date) DO UPDATE SET
        mode = excluded.mode,
        calorie_delta = excluded.calorie_delta,
        custom_calorie_goal = excluded.custom_calorie_goal,
        burn_exercise_goal = excluded.burn_exercise_goal,
        budget_rp = excluded.budget_rp,
        region_tier = excluded.region_tier
      ''',
      [
        cfg.entryDate,
        cfg.mode,
        cfg.calorieDelta,
        cfg.customCalorieGoal,
        cfg.burnExerciseGoal,
        cfg.budgetRp,
        cfg.regionTier,
      ],
    );
  }

  // --- Optional Food Price Ranges & Pantry Piece Stock ---

  Future<Map<int, FoodPriceRange>> getAllFoodPrices() async {
    final rows = await db.customSelect('SELECT * FROM food_prices').get();
    return {
      for (final r in rows)
        r.read<int>('food_id'): FoodPriceRange(
          foodId: r.read<int>('food_id'),
          priceMinRp: r.read<int>('price_min_rp'),
          priceMaxRp: r.read<int>('price_max_rp'),
          perGrams: r.read<double>('per_grams'),
        ),
    };
  }

  Future<FoodPriceRange?> getFoodPrice(int foodId) async {
    final rows = await db.customSelect(
      'SELECT * FROM food_prices WHERE food_id = ? LIMIT 1',
      variables: [Variable.withInt(foodId)],
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return FoodPriceRange(
      foodId: r.read<int>('food_id'),
      priceMinRp: r.read<int>('price_min_rp'),
      priceMaxRp: r.read<int>('price_max_rp'),
      perGrams: r.read<double>('per_grams'),
    );
  }

  Future<PantryStockItem?> getPantryForFood(int foodId) async {
    final rows = await db.customSelect(
      'SELECT * FROM pantry_stock WHERE food_id = ? LIMIT 1',
      variables: [Variable.withInt(foodId)],
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return PantryStockItem(
      id: r.read<int>('id'),
      foodId: r.readNullable<int>('food_id'),
      foodName: r.read<String>('food_name'),
      piecesLeft: r.read<double>('pieces_left'),
      piecesTotal: r.read<double>('pieces_total'),
      gramsPerPiece: r.read<double>('grams_per_piece'),
      packPriceRp: r.readNullable<int>('pack_price_rp'),
    );
  }

  /// Realistic Indonesian Rupiah price estimator for every food in SQLite.
  static FoodPriceRange estimateDefaultPriceForFoodName({
    required int foodId,
    required String name,
    double? portionGrams,
  }) {
    final lower = name.trim().toLowerCase();

    final exactTable = <String, (int, int, double)>{
      'nasi goreng (biasa)': (12000, 18000, 250.0),
      'nasi goreng spesial': (16000, 25000, 280.0),
      'nasi goreng sosis': (14000, 22000, 260.0),
      'nasi goreng mawut': (14000, 22000, 300.0),
      'mie goreng (biasa)': (10000, 16000, 220.0),
      'mie goreng telur': (13000, 20000, 260.0),
      'bakso sapi (kuah)': (13000, 20000, 300.0),
      'bakso urat': (16000, 25000, 320.0),
      'nasi putih': (3000, 5000, 150.0),
      'tempe goreng': (1500, 3000, 50.0),
      'tahu goreng': (1500, 3000, 50.0),
      'telur rebus': (2000, 3500, 50.0),
      'dada ayam panggang': (10000, 18000, 120.0),
      'greek yogurt': (12000, 20000, 150.0),
      'granola': (6000, 10000, 45.0),
      'blueberries': (15000, 25000, 50.0),
      'madu': (3000, 6000, 21.0),
      'kopi susu': (10000, 18000, 250.0),
    };
    final exact = exactTable[lower];
    if (exact != null) {
      return FoodPriceRange(
        foodId: foodId,
        priceMinRp: exact.$1,
        priceMaxRp: exact.$2,
        perGrams: exact.$3,
      );
    }

    final refG =
        (portionGrams != null && portionGrams > 0) ? portionGrams : 100.0;
    final (int min100, int max100) = lower.contains('sosis') ||
            lower.contains('sausage')
        ? (4500, 8000)
        : lower.contains('roti') || lower.contains('bread')
            ? (4000, 7500)
            : lower.contains('kopi saset') ||
                    lower.contains('sachet') ||
                    lower.contains('tora bika') ||
                    lower.contains('kapal api')
                ? (7500, 12500)
                : lower.contains('oreo') ||
                        lower.contains('biskuit') ||
                        lower.contains('cookie')
                    ? (6000, 10000)
                    : lower.contains('susu') || lower.contains('milk')
                        ? (2200, 3800)
                        : lower.contains('keju') || lower.contains('cheese')
                            ? (12000, 20000)
                            : lower.contains('sapi') ||
                                    lower.contains('beef') ||
                                    lower.contains('rendang') ||
                                    lower.contains('salmon')
                                ? (13000, 20000)
                                : lower.contains('ayam') ||
                                        lower.contains('chicken') ||
                                        lower.contains('ikan') ||
                                        lower.contains('fish')
                                    ? (7000, 12000)
                                    : lower.contains('telur') ||
                                            lower.contains('egg') ||
                                            lower.contains('tempe') ||
                                            lower.contains('tahu')
                                        ? (3000, 5500)
                                        : lower.contains('nasi') ||
                                                lower.contains('rice') ||
                                                lower.contains('mie')
                                            ? (2500, 5000)
                                            : (4000, 7500);

    final f = (refG / 100.0).clamp(0.15, 5.0);
    final mn = (((min100 * f) / 500).round() * 500).clamp(1000, 250000);
    final mx = (((max100 * f) / 500).round() * 500).clamp(mn, 350000);
    return FoodPriceRange(
      foodId: foodId,
      priceMinRp: mn,
      priceMaxRp: mx,
      perGrams: refG,
    );
  }

  /// Ensures 100% of foods in SQLite have a realistic Rupiah price row in `food_prices`
  /// without overwriting any manual prices the user has edited.
  Future<void> backfillAllFoodPrices() async {
    final missingRows = await db.customSelect('''
      SELECT f.id AS fid, f.name AS fname
      FROM foods f
      LEFT JOIN food_prices fp ON fp.food_id = f.id
      WHERE fp.food_id IS NULL
    ''').get();
    if (missingRows.isEmpty) return;

    final portionRows = await (db.select(db.foodPortions)
          ..orderBy([(t) => OrderingTerm.desc(t.isDefault)]))
        .get();
    final defaultPortionByFood = <int, double>{};
    for (final p in portionRows) {
      defaultPortionByFood.putIfAbsent(p.foodId, () => p.grams);
    }

    await db.transaction(() async {
      for (final row in missingRows) {
        final fid = row.read<int>('fid');
        final fname = row.read<String>('fname');
        final est = estimateDefaultPriceForFoodName(
          foodId: fid,
          name: fname,
          portionGrams: defaultPortionByFood[fid],
        );
        await db.customStatement(
          '''
          INSERT OR IGNORE INTO food_prices (food_id, price_min_rp, price_max_rp, per_grams)
          VALUES (?, ?, ?, ?)
          ''',
          [est.foodId, est.priceMinRp, est.priceMaxRp, est.perGrams],
        );
      }
    });
  }

  Future<void> saveFoodPrice(FoodPriceRange price) async {
    await db.customStatement(
      '''
      INSERT INTO food_prices (food_id, price_min_rp, price_max_rp, per_grams)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(food_id) DO UPDATE SET
        price_min_rp = excluded.price_min_rp,
        price_max_rp = excluded.price_max_rp,
        per_grams = excluded.per_grams
      ''',
      [price.foodId, price.priceMinRp, price.priceMaxRp, price.perGrams],
    );
  }

  Future<List<PantryStockItem>> getPantryStock() async {
    final rows = await db
        .customSelect('SELECT * FROM pantry_stock ORDER BY pieces_left DESC')
        .get();
    return rows
        .map(
          (r) => PantryStockItem(
            id: r.read<int>('id'),
            foodId: r.readNullable<int>('food_id'),
            foodName: r.read<String>('food_name'),
            piecesLeft: r.read<double>('pieces_left'),
            piecesTotal: r.read<double>('pieces_total'),
            gramsPerPiece: r.read<double>('grams_per_piece'),
            packPriceRp: r.readNullable<int>('pack_price_rp'),
          ),
        )
        .toList();
  }

  Future<void> upsertPantryStock({
    int? foodId,
    required String foodName,
    required double piecesLeft,
    required double piecesTotal,
    required double gramsPerPiece,
    int? packPriceRp,
  }) async {
    if (foodId != null) {
      await db.customStatement(
        '''
        INSERT INTO pantry_stock (food_id, food_name, pieces_left, pieces_total, grams_per_piece, pack_price_rp)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(food_id) DO UPDATE SET
          food_name = excluded.food_name,
          pieces_left = excluded.pieces_left,
          pieces_total = excluded.pieces_total,
          grams_per_piece = excluded.grams_per_piece,
          pack_price_rp = excluded.pack_price_rp
        ''',
        [foodId, foodName, piecesLeft, piecesTotal, gramsPerPiece, packPriceRp],
      );
    } else {
      await db.customStatement(
        '''
        INSERT INTO pantry_stock (food_id, food_name, pieces_left, pieces_total, grams_per_piece, pack_price_rp)
        VALUES (NULL, ?, ?, ?, ?, ?)
        ''',
        [foodName, piecesLeft, piecesTotal, gramsPerPiece, packPriceRp],
      );
    }
  }

  Future<void> adjustPantryPieces(int id, double nextPiecesLeft) async {
    if (nextPiecesLeft < 0) nextPiecesLeft = 0;
    await db.customStatement(
      'UPDATE pantry_stock SET pieces_left = ? WHERE id = ?',
      [nextPiecesLeft, id],
    );
  }

  Future<void> deletePantryItem(int id) async {
    await db.customStatement('DELETE FROM pantry_stock WHERE id = ?', [id]);
  }

  Future<void> _consumePantryIfStocked({
    required int foodId,
    required double gramsEaten,
  }) async {
    if (gramsEaten <= 0) return;
    final rows = await db.customSelect(
      'SELECT * FROM pantry_stock WHERE food_id = ? LIMIT 1',
      variables: [Variable.withInt(foodId)],
    ).get();
    if (rows.isEmpty) return;
    final r = rows.first;
    final left = r.read<double>('pieces_left');
    final gPerPiece = r.read<double>('grams_per_piece');
    if (left <= 0 || gPerPiece <= 0) return;
    final used = (gramsEaten / gPerPiece).clamp(0.25, left);
    final next = ((left - used) * 2).round() / 2.0; // nearest 0.5 piece
    await adjustPantryPieces(r.read<int>('id'), next < 0 ? 0 : next);
  }

  Future<void> _restorePantryIfStocked({
    required int foodId,
    required double gramsRestored,
  }) async {
    if (gramsRestored <= 0) return;
    final rows = await db.customSelect(
      'SELECT * FROM pantry_stock WHERE food_id = ? LIMIT 1',
      variables: [Variable.withInt(foodId)],
    ).get();
    if (rows.isEmpty) return;
    final r = rows.first;
    final left = r.read<double>('pieces_left');
    final total = r.read<double>('pieces_total');
    final gPerPiece = r.read<double>('grams_per_piece');
    if (gPerPiece <= 0) return;
    final added = (gramsRestored / gPerPiece).clamp(0.25, 99.0);
    final maxCap = total > left ? total : left + added;
    final next = (((left + added) * 2).round() / 2.0).clamp(0.0, maxCap);
    await adjustPantryPieces(r.read<int>('id'), next);
  }
}
