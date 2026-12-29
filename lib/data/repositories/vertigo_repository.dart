import 'package:drift/drift.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/data/db/app_database.dart';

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
          ..where((t) => t.genericGroup.lower().equals(normalized))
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
    }
    await db.syncFoodFts(id);
    return id;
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
        await _maybeAutoFavorite(item.foodId!, defaultGrams: item.grams ?? 100);
      }
    }
    return entryId;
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
      INNER JOIN entries e ON e.id = ei.entry_id
      WHERE ei.food_id = ? AND e.status != 'planned' AND ei.item_status = 'ready'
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

  Future<void> deleteEntry(int entryId) async {
    await (db.delete(db.entries)..where((t) => t.id.equals(entryId))).go();
  }

  Future<List<DiaryEntryWithItems>> getEntriesForDate(String entryDate) async {
    final entryRows = await (db.select(db.entries)
          ..where((t) =>
              t.entryDate.equals(entryDate) & t.status.isNotValue('planned'))
          ..orderBy([(t) => OrderingTerm.desc(t.loggedAt)]))
        .get();
    final results = <DiaryEntryWithItems>[];
    for (final entry in entryRows) {
      final items = await (db.select(db.entryItems)
            ..where((t) => t.entryId.equals(entry.id)))
          .get();
      final exRows = await (db.select(db.exerciseSets)
            ..where((t) => t.entryId.equals(entry.id)))
          .get();
      results.add(
        DiaryEntryWithItems(entry: entry, items: items, exercises: exRows),
      );
    }
    return results;
  }

  Future<int> createExerciseEntry({
    required String entryDate,
    required String rawText,
    required List<ParsedExerciseItem> exercises,
  }) async {
    final entryId = await db.into(db.entries).insert(
          EntriesCompanion.insert(
            entryDate: entryDate,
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
            ),
          );
    }
    return entryId;
  }

  Future<Map<String, String>> getDailySummaryLabels({
    required int calorieGoal,
  }) async {
    final rows = await db.customSelect('''
      SELECT e.entry_date AS d,
             COALESCE(SUM(CASE WHEN ei.item_status = 'ready' THEN ei.kcal ELSE 0 END), 0) AS total_kcal,
             COUNT(ei.id) AS item_count
      FROM entries e
      LEFT JOIN entry_items ei ON ei.entry_id = e.id
      WHERE e.entry_type = 'food' AND e.status != 'planned'
      GROUP BY e.entry_date
    ''').get();

    final map = <String, String>{};
    for (final row in rows) {
      final d = row.read<String>('d');
      final kcal = row.read<double>('total_kcal').round();
      final count = row.read<int>('item_count');
      if (count > 0) {
        final diff = calorieGoal - kcal;
        map[d] = diff >= 0 ? '$kcal kcal' : '$kcal kcal (+${-diff})';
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
      WHERE e.entry_type = 'food' AND e.status != 'planned'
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

  Future<List<ExerciseSet>> getAllStrengthSets() {
    return (db.select(db.exerciseSets)
          ..where((t) => t.category.equals('strength'))
          ..orderBy([(t) => OrderingTerm.asc(t.loggedAt)]))
        .get();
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
      WHERE e.entry_type = 'food' AND e.status != 'planned' AND e.entry_date >= ? AND e.entry_date <= ?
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
    return (db.select(db.foods)..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
  }

  /// Returns log counts per foodId for ranking frequently eaten foods in Plan.
  Future<Map<int, int>> getFoodLogCounts() async {
    final rows = await db.customSelect('''
      SELECT ei.food_id AS fid, COUNT(*) AS cnt
      FROM entry_items ei
      INNER JOIN entries e ON e.id = ei.entry_id
      WHERE ei.food_id IS NOT NULL AND e.status != 'planned' AND ei.item_status = 'ready'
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
    final results = <DiaryEntryWithItems>[];
    for (final entry in entryRows) {
      final items = await (db.select(db.entryItems)
            ..where((t) => t.entryId.equals(entry.id)))
          .get();
      if (items.isNotEmpty) {
        results.add(DiaryEntryWithItems(entry: entry, items: items));
      }
    }
    return results;
  }

  Future<void> deletePlannedItem(int itemId) async {
    await (db.delete(db.entryItems)..where((t) => t.id.equals(itemId))).go();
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

  /// Promotes a planned meal entry straight into the real Diary for its date.
  Future<void> logPlannedEntryToDiary(int entryId) async {
    await (db.update(db.entries)..where((t) => t.id.equals(entryId))).write(
      EntriesCompanion(
        status: const Value('ready'),
        loggedAt: Value(DateTime.now()),
      ),
    );
    await (db.update(db.entryItems)..where((t) => t.entryId.equals(entryId)))
        .write(const EntryItemsCompanion(itemStatus: Value('ready')));
  }
}
