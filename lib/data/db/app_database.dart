import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get genericGroup => text().nullable()();
  BoolColumn get isGeneric => boolean().withDefault(const Constant(false))();
  RealColumn get kcalPer100g => real().nullable()();
  RealColumn get proteinPer100g => real().nullable()();
  RealColumn get carbsPer100g => real().nullable()();
  RealColumn get fatPer100g => real().nullable()();
  RealColumn get fiberPer100g => real().nullable()();
  RealColumn get sugarPer100g => real().nullable()();
  RealColumn get sodiumMgPer100g => real().nullable()();
  TextColumn get vitaminsJson => text().nullable()();
  TextColumn get mineralsJson => text().nullable()();
  TextColumn get benefitNote => text().nullable()();
  TextColumn get source => text().withDefault(const Constant('local'))();
  TextColumn get sourceId => text().nullable()();
  BoolColumn get isAiEstimate => boolean().withDefault(const Constant(false))();
  BoolColumn get isSavedToLibrary =>
      boolean().withDefault(const Constant(true))();
  DateTimeColumn get lastUsedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class FoodAliases extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get foodId =>
      integer().references(Foods, #id, onDelete: KeyAction.cascade)();
  TextColumn get alias => text()();
}

class FoodPortions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get foodId =>
      integer().references(Foods, #id, onDelete: KeyAction.cascade)();
  TextColumn get label => text()();
  RealColumn get grams => real()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
}

class Entries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entryDate => text()(); // YYYY-MM-DD
  DateTimeColumn get loggedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get rawText => text()();
  TextColumn get entryType => text().withDefault(const Constant('food'))();
  TextColumn get status => text().withDefault(const Constant('ready'))();
  BoolColumn get isAiEstimate => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class EntryItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get entryId =>
      integer().references(Entries, #id, onDelete: KeyAction.cascade)();
  IntColumn get foodId => integer()
      .nullable()
      .references(Foods, #id, onDelete: KeyAction.setNull)();
  TextColumn get name => text()();
  TextColumn get portionLabel => text().nullable()();
  RealColumn get grams => real().nullable()();
  RealColumn get kcal => real().nullable()();
  RealColumn get protein => real().nullable()();
  RealColumn get carbs => real().nullable()();
  RealColumn get fat => real().nullable()();
  RealColumn get fiber => real().nullable()();
  RealColumn get sugar => real().nullable()();
  RealColumn get sodiumMg => real().nullable()();
  TextColumn get vitaminsJson => text().nullable()();
  TextColumn get mineralsJson => text().nullable()();
  TextColumn get source => text().nullable()();
  BoolColumn get isAiEstimate => boolean().withDefault(const Constant(false))();
  TextColumn get itemStatus => text().withDefault(const Constant('ready'))();
}

class ExerciseSets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get entryId =>
      integer().references(Entries, #id, onDelete: KeyAction.cascade)();
  TextColumn get exerciseName => text()();
  TextColumn get category => text().withDefault(const Constant('cardio'))();
  RealColumn get durationMinutes => real().nullable()();
  RealColumn get weightKg => real().nullable()();
  IntColumn get sets => integer().nullable()();
  IntColumn get reps => integer().nullable()();
  RealColumn get metValue => real()();
  RealColumn get estimatedKcal => real()();
  DateTimeColumn get loggedAt => dateTime().withDefault(currentDateAndTime)();
}

class Favorites extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text().withDefault(const Constant('food'))();
  TextColumn get title => text()();
  IntColumn get foodId => integer()
      .nullable()
      .references(Foods, #id, onDelete: KeyAction.cascade)();
  RealColumn get defaultGrams => real().nullable()();
  TextColumn get mealItemsJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Weights extends Table {
  IntColumn get id => integer().autoIncrement()();
  RealColumn get weightKg => real()();
  DateTimeColumn get recordedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get note => text().nullable()();
}

class Measurements extends Table {
  IntColumn get id => integer().autoIncrement()();
  RealColumn get waistCm => real()();
  RealColumn get neckCm => real()();
  DateTimeColumn get recordedAt => dateTime().withDefault(currentDateAndTime)();
}

class WaterLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get logDate => text()(); // YYYY-MM-DD
  IntColumn get glasses => integer().withDefault(const Constant(1))();
  IntColumn get mlPerGlass => integer().withDefault(const Constant(250))();
  DateTimeColumn get loggedAt => dateTime().withDefault(currentDateAndTime)();
}

class Reminders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()(); // meal | water | weigh_in
  TextColumn get label => text()();
  IntColumn get hour => integer()();
  IntColumn get minute => integer()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
}

class UserSettings extends Table {
  IntColumn get id => integer()();
  IntColumn get calorieGoal => integer().withDefault(const Constant(2000))();
  IntColumn get carbsGoalG => integer().withDefault(const Constant(250))();
  IntColumn get proteinGoalG => integer().withDefault(const Constant(100))();
  IntColumn get fatGoalG => integer().withDefault(const Constant(65))();
  IntColumn get waterGoalGlasses => integer().withDefault(const Constant(8))();
  RealColumn get targetWeightKg => real().nullable()();
  RealColumn get heightCm => real().nullable()();
  TextColumn get birthDate => text().nullable()(); // YYYY-MM-DD
  TextColumn get activityLevel =>
      text().withDefault(const Constant('moderate'))();
  BoolColumn get saveFoodsLocally =>
      boolean().withDefault(const Constant(true))();
  TextColumn get geminiModel =>
      text().withDefault(const Constant('gemini-3.5-flash-lite'))();
  BoolColumn get onboardingCompleted =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Foods,
    FoodAliases,
    FoodPortions,
    Entries,
    EntryItems,
    ExerciseSets,
    Favorites,
    Weights,
    Measurements,
    WaterLogs,
    Reminders,
    UserSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createFts5Index();
          await _seedDefaultSettingsAndReminders();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _ensurePlanningAndBudgetTables();
          await _ensurePerformanceIndexes();
        },
      );

  /// Non-destructive schema extensions for per-day calorie/burn/gain targets,
  /// optional Rupiah price ranges, and piece-based Pantry stock (e.g. Roti Bondy).
  Future<void> _ensurePlanningAndBudgetTables() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS day_targets (
        entry_date TEXT PRIMARY KEY NOT NULL,
        mode TEXT NOT NULL DEFAULT 'maintain',
        calorie_delta INTEGER NOT NULL DEFAULT 0,
        custom_calorie_goal INTEGER,
        burn_exercise_goal INTEGER NOT NULL DEFAULT 0,
        budget_rp INTEGER,
        region_tier TEXT NOT NULL DEFAULT 'standard',
        auto_generated INTEGER NOT NULL DEFAULT 0
      );
    ''');
    // Non-destructive upgrade for existing installations without auto_generated
    final dtCols = await customSelect('PRAGMA table_info(day_targets)').get();
    final hasAutoGen = dtCols.any((r) => r.read<String>('name') == 'auto_generated');
    if (!hasAutoGen) {
      await customStatement(
        'ALTER TABLE day_targets ADD COLUMN auto_generated INTEGER NOT NULL DEFAULT 0',
      );
    }
    // Non-destructive nullable column on entry_items storing per-item typed query & amount
    final eiCols = await customSelect('PRAGMA table_info(entry_items)').get();
    final hasTypedMeta =
        eiCols.any((r) => r.read<String>('name') == 'typed_query_json');
    if (!hasTypedMeta) {
      await customStatement(
        'ALTER TABLE entry_items ADD COLUMN typed_query_json TEXT',
      );
    }
    await customStatement('''
      CREATE TABLE IF NOT EXISTS food_prices (
        food_id INTEGER PRIMARY KEY NOT NULL,
        price_min_rp INTEGER NOT NULL,
        price_max_rp INTEGER NOT NULL,
        per_grams REAL NOT NULL DEFAULT 100.0
      );
    ''');
    await customStatement('''
      CREATE TABLE IF NOT EXISTS pantry_stock (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        food_id INTEGER UNIQUE,
        food_name TEXT NOT NULL,
        pieces_left REAL NOT NULL,
        pieces_total REAL NOT NULL,
        grams_per_piece REAL NOT NULL DEFAULT 40.0,
        pack_price_rp INTEGER
      );
    ''');
    await customStatement('''
      CREATE TABLE IF NOT EXISTS planned_exercises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_date TEXT NOT NULL,
        exercise_name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'cardio',
        duration_minutes REAL NOT NULL DEFAULT 20.0,
        met_value REAL NOT NULL DEFAULT 6.0,
        estimated_kcal REAL NOT NULL,
        weight_kg REAL,
        sets INTEGER,
        reps INTEGER,
        is_completed INTEGER NOT NULL DEFAULT 0
      );
    ''');
  }

  /// Non-destructive indexes for fast date/diary/food lookups on low-RAM phones.
  Future<void> _ensurePerformanceIndexes() async {
    const statements = [
      'CREATE INDEX IF NOT EXISTS idx_entries_date_status ON entries(entry_date, status)',
      'CREATE INDEX IF NOT EXISTS idx_entry_items_entry_id ON entry_items(entry_id)',
      'CREATE INDEX IF NOT EXISTS idx_entry_items_food_status ON entry_items(food_id, item_status)',
      'CREATE INDEX IF NOT EXISTS idx_exercise_sets_entry_id ON exercise_sets(entry_id)',
      'CREATE INDEX IF NOT EXISTS idx_exercise_sets_cat_logged ON exercise_sets(category, logged_at)',
      'CREATE INDEX IF NOT EXISTS idx_water_logs_date ON water_logs(log_date)',
      'CREATE INDEX IF NOT EXISTS idx_food_portions_food_id ON food_portions(food_id)',
      'CREATE INDEX IF NOT EXISTS idx_food_aliases_food_id ON food_aliases(food_id)',
      'CREATE INDEX IF NOT EXISTS idx_planned_exercises_date ON planned_exercises(entry_date)',
      'CREATE INDEX IF NOT EXISTS idx_weights_recorded ON weights(recorded_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_foods_saved_used ON foods(is_saved_to_library, last_used_at DESC)',
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }

  Future<void> _createFts5Index() async {
    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS foods_fts USING fts5(
        food_id UNINDEXED,
        name,
        aliases,
        generic_group,
        tokenize = 'unicode61',
        prefix = '2 3'
      );
    ''');
  }

  Future<void> _seedDefaultSettingsAndReminders() async {
    await into(userSettings).insert(
      const UserSettingsCompanion(id: Value(1)),
      mode: InsertMode.insertOrIgnore,
    );

    final existingReminders = await select(reminders).get();
    if (existingReminders.isEmpty) {
      await batch((b) {
        b.insertAll(reminders, [
          RemindersCompanion.insert(
            kind: 'meal',
            label: 'Breakfast',
            hour: 7,
            minute: 30,
          ),
          RemindersCompanion.insert(
            kind: 'meal',
            label: 'Lunch',
            hour: 12,
            minute: 30,
          ),
          RemindersCompanion.insert(
            kind: 'meal',
            label: 'Dinner',
            hour: 19,
            minute: 0,
          ),
          RemindersCompanion.insert(
            kind: 'water',
            label: 'Drink water',
            hour: 10,
            minute: 0,
          ),
          RemindersCompanion.insert(
            kind: 'weigh_in',
            label: 'Morning weigh-in',
            hour: 7,
            minute: 0,
          ),
        ]);
      });
    }
  }

  /// Rebuild a single food's entry in the FTS5 table.
  Future<void> syncFoodFts(int foodId) async {
    final food =
        await (select(foods)..where((t) => t.id.equals(foodId))).getSingleOrNull();
    await customStatement(
      'DELETE FROM foods_fts WHERE food_id = ?',
      [foodId],
    );
    if (food == null || !food.isSavedToLibrary) return;
    final aliasRows = await (select(foodAliases)
          ..where((t) => t.foodId.equals(foodId)))
        .get();
    final aliasesJoined = aliasRows.map((a) => a.alias).join(' ');
    await customStatement(
      'INSERT INTO foods_fts (food_id, name, aliases, generic_group) VALUES (?, ?, ?, ?)',
      [food.id, food.name, aliasesJoined, food.genericGroup ?? ''],
    );
  }

  /// Fast offline prefix autocomplete using FTS5 (zero AI tokens).
  Future<List<Food>> searchFoodsFts(String rawQuery, {int limit = 12}) async {
    final cleaned = rawQuery.trim().replaceAll(RegExp(r'[^\w\s]'), ' ');
    if (cleaned.isEmpty) return [];
    final tokens =
        cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return [];
    // Double-quote each token so FTS5 reserved keywords (OR, AND, NOT, NEAR)
    // are treated as literal prefix terms and never cause syntax errors.
    final matchExpr = tokens.map((t) => '"$t"*').join(' ');

    final rows = await customSelect(
      '''
      SELECT f.* FROM foods_fts fts
      INNER JOIN foods f ON f.id = fts.food_id
      WHERE foods_fts MATCH ? AND f.is_saved_to_library = 1
      ORDER BY bm25(foods_fts), f.last_used_at DESC
      LIMIT ?
      ''',
      variables: [Variable.withString(matchExpr), Variable.withInt(limit)],
      readsFrom: {foods},
    ).get();

    return rows.map((row) => foods.map(row.data)).toList();
  }

  Future<UserSetting> getSettings() async {
    final row = await (select(userSettings)..where((t) => t.id.equals(1)))
        .getSingleOrNull();
    if (row != null) return row;
    await into(userSettings).insert(const UserSettingsCompanion(id: Value(1)));
    return (select(userSettings)..where((t) => t.id.equals(1))).getSingle();
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'remah.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
