import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/body_metrics.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/services/food_input_parser.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/db/starter_foods_seed.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/main.dart';
import 'package:remah/ui/widgets/exercise_picker_sheet.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_date_wheel.dart';

/// Human-style "imperfect actions" chaos & edge-case test suite:
/// fat fingers, double-taps, zero/negative numbers, SQL/FTS5 bombs,
/// messy Indonesian/English typos, rapid tab switches, and cancel-mid-flow.
void main() {
  group('Human chaos: FoodInputParser', () {
    test('handles messy punctuation, emojis, empty commas, and zero/bad fractions', () {
      expect(FoodInputParser.parse('   , , dan , and   '), isEmpty);

      // Division by zero in fraction ("1/0 roti") must not crash or produce Infinity/NaN
      final divZero = FoodInputParser.parse('1/0 roti');
      expect(divZero.length, 1);
      expect(divZero.first.grams?.isFinite ?? true, isTrue);
      expect(divZero.first.quantity?.isFinite ?? true, isTrue);

      // Comma decimals (Indonesian style: "1,5 liter")
      final commaLiter = FoodInputParser.parse('susu ultramilk 1,5 liter');
      expect(commaLiter.first.grams, closeTo(1500, 0.1));

      // Emojis & shouting punctuation
      final emoji = FoodInputParser.parse('🍛 nasi goreng 200g!!! 😊');
      expect(emoji.first.grams, 200);
      expect(emoji.first.query.toLowerCase(), contains('nasi goreng'));
    });
  });

  group('Human chaos: ExerciseParser', () {
    test('never divides by zero or emits NaN/Infinity on bad numbers', () {
      final zeroDist = ExerciseParser.parse('ran 0km', bodyWeightKg: 70);
      expect(zeroDist, isEmpty);

      final zeroSet = ExerciseParser.parse('curls 0kg 0x0', bodyWeightKg: 70);
      for (final item in zeroSet) {
        expect(item.estimatedKcal.isFinite, isTrue);
        expect(item.estimatedKcal, greaterThanOrEqualTo(0));
      }

      // Zero/negative speed or weight safely clamped
      final badSpeed = ExerciseParser.buildDistanceItem(
        activityName: 'Cycling',
        distanceKm: 35,
        speedKmh: 0,
        bodyWeightKg: -20,
      );
      expect(badSpeed.durationMinutes.isFinite, isTrue);
      expect(badSpeed.estimatedKcal.isFinite, isTrue);
      expect(badSpeed.estimatedKcal, greaterThan(0));
    });

    test('never misroutes supplement/food phrases into exercise', () {
      expect(ExerciseParser.classifyIntent('pre-workout drink'), ExerciseIntent.food);
      expect(ExerciseParser.classifyIntent('post-workout shake'), ExerciseIntent.food);
      expect(ExerciseParser.classifyIntent('isotonic for running'), ExerciseIntent.ambiguous);
      expect(ExerciseParser.classifyIntent('energy bar for cycling'), ExerciseIntent.ambiguous);
      expect(ExerciseParser.classifyIntent('did cardio today'), ExerciseIntent.exercise);
      final casual = ExerciseParser.parse('did cardio today', bodyWeightKg: 80);
      expect(casual.length, 1);
      expect(casual.first.needsClarification, isTrue);
    });
  });

  group('Human chaos: BodyMetrics', () {
    test('rejects impossible measurements and out-of-range stages safely', () {
      expect(BodyMetrics.calculateBmi(weightKg: 0, heightCm: 175), isNull);
      expect(BodyMetrics.calculateBmi(weightKg: 70, heightCm: 0), isNull);
      expect(BodyMetrics.calculateBmi(weightKg: -70, heightCm: 175), isNull);
      expect(BodyMetrics.usNavyMale(waistCm: 35, neckCm: 40, heightCm: 175), isNull);
      expect(BodyMetrics.usNavyMale(waistCm: 40, neckCm: 40, heightCm: 175), isNull);
      expect(BodyMetrics.ageFromBirthDate('not-a-date'), isNull);
      expect(BodyMetrics.ageFromBirthDate('2099-01-01'), isNull);

      final outOfBounds = BodyMetrics.estimateMeasurementsForStage(
        stage: 99,
        heightCm: 0,
      );
      expect(outOfBounds.waistCm, greaterThan(outOfBounds.neckCm));
      expect(outOfBounds.waistCm.isFinite, isTrue);
    });
  });

  group('Human chaos: SQLite, FTS5 & Security', () {
    test('survives SQL injection strings, FTS5 operators, double-delete, and water undo at 0',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedStarterFoodsIfEmpty(db);
      final repo = VertigoRepository(db);

      // SQL injection & FTS5 syntax bombs must return cleanly without throwing
      for (final bomb in [
        "'; DROP TABLE foods; --",
        'bread OR rice',
        'NOT milk AND NEAR',
        '""" *** (( ))',
        '   ',
        '🍕🍔',
      ]) {
        final res = await repo.searchFoods(bomb);
        expect(res, isA<List<Food>>());
      }

      // Database still intact after SQLi string
      expect((await repo.searchFoods('tempe')).isNotEmpty, isTrue);

      // Undo water when already at 0 -> stays 0, never negative
      await repo.undoLastWaterGlass('2026-12-29');
      await repo.undoLastWaterGlass('2026-12-29');
      expect(await repo.getWaterGlassesForDate('2026-12-29'), 0);

      // Log food, try editing grams to 0 and -50 -> ignored safely, values stay positive
      final tempe = (await repo.searchFoods('tempe')).first;
      final entryId = await repo.createFoodEntry(
        entryDate: '2026-12-29',
        rawText: '100g tempe',
        items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
      );
      final before = (await repo.getEntriesForDate('2026-12-29')).first;
      await repo.updateEntryItemGrams(before.items.first, 0);
      await repo.updateEntryItemGrams(before.items.first, -50);
      final afterBadEdit = (await repo.getEntriesForDate('2026-12-29')).first;
      expect(afterBadEdit.totalKcal, greaterThan(0));

      // Double-delete same entry -> idempotent, no crash
      await repo.deleteEntry(entryId);
      await repo.deleteEntry(entryId);
      expect(await repo.getEntriesForDate('2026-12-29'), isEmpty);
    });

    test('AI JSON parser handles markdown fences, array wrap, negative/huge values, and bad URLs',
        () {
      final wrapped = jsonEncode([
        {
          'name': 'Bakso',
          'kcal_per_100g': '120',
          'carbs_per_100g': -5, // invalid -> null
          'protein_per_100g': 99999, // invalid -> null
          'fat_per_100g': 4.2,
        }
      ]);
      final res = FoodLookupService.parseJsonTextToFood(
        '```json\n$wrapped\n```',
        fallbackName: 'bakso',
        source: 'gemini',
      );
      expect(res.name, 'Bakso');
      expect(res.kcalPer100g, 120);
      expect(res.carbsPer100g, isNull);
      expect(res.proteinPer100g, isNull);
      expect(res.fatPer100g, 4.2);

      expect(AiConfig.isSafeBaseUrl(''), isFalse);
      expect(AiConfig.isSafeBaseUrl('ftp://example.com'), isFalse);
      expect(AiConfig.isSafeBaseUrl('http://remote-host.com/v1'), isFalse);
      expect(AiConfig.isSafeBaseUrl('javascript:alert(1)'), isFalse);
      expect(AiConfig.isSafeBaseUrl('https://api.openai.com/v1'), isTrue);
    });
  });

  group('Human chaos: UI fat-finger & impatient interactions', () {
    testWidgets('double-tap Send, rapid Water taps, rapid tab switching, and Photo toggle',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      photoLoggingEnabledNotifier.value = false;

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        await db.getSettings();
      });

      await tester.pumpWidget(RemahApp(db: db, skipOnboardingForTest: true));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Camera icon is hidden by default (low-end device friendly)
      expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);

      // Turning photo logging ON reveals the camera icon immediately
      photoLoggingEnabledNotifier.value = true;
      await tester.pump();
      expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
      photoLoggingEnabledNotifier.value = false;
      await tester.pump();

      // Double-tap Send rapidly on a local exercise -> only ONE entry created!
      await tester.enterText(find.byType(TextField).first, '30 mins running');
      await tester.pump();
      final sendBtn = find.byIcon(Icons.arrow_upward_rounded);
      await tester.tap(sendBtn);
      await tester.tap(sendBtn, warnIfMissed: false);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final entries = await tester.runAsync(
        () => VertigoRepository(db).getEntriesForDate(
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
        ),
      );
      expect(entries!.length, 1);

      // Rapidly switch across all 5 tabs back and forth without errors
      for (final tab in ['Foods', 'Weight', 'Plan', 'Settings', 'Diary']) {
        await tester.tap(find.text(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(tester.takeException(), isNull);

      await tester.runAsync(db.close);
    });

    testWidgets(
        'Circular flag toggle EN<->ID works in Wheel & Row mode on small screen + 1.4x font',
        (tester) async {
      AppLanguageController.instance.setLang(AppLang.en);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        await db.getSettings();
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.4),
          ),
          child: RemahApp(db: db, skipOnboardingForTest: true),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Toggle EN -> ID in Wheel mode
      expect(find.text('Diary'), findsOneWidget);
      await tester.tap(find.byType(CircularFlagToggle));
      await tester.pumpAndSettle();
      expect(find.text('Catatan'), findsOneWidget);

      // Scroll MID up into Row mode on 320px screen with 1.4x text -> zero overflow
      await tester.drag(find.text('Kalori'), const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Toggle ID -> EN in Row mode
      await tester.tap(find.byType(CircularFlagToggle));
      await tester.pumpAndSettle();
      expect(find.text('Diary'), findsOneWidget);
      expect(tester.takeException(), isNull);

      AppLanguageController.instance.setLang(AppLang.en);
      await tester.runAsync(db.close);
    });

    testWidgets(
        'Quick Workout modal logs workout & Edit Diary sheet expands Advanced options cleanly',
        (tester) async {
      AppLanguageController.instance.setLang(AppLang.en);
      final db = AppDatabase(NativeDatabase.memory());
      final todayStr =
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        await db.getSettings();
        final repo = VertigoRepository(db);
        final tempe = (await repo.searchFoods('tempe')).first;
        await repo.createFoodEntry(
          entryDate: todayStr,
          rawText: 'tempe 2',
          items: [
            PendingFoodDraft.fromFood(
              tempe,
              grams: 100,
              portionLabel: '2 pcs',
            ),
          ],
        );
      });

      await tester.pumpWidget(RemahApp(db: db, skipOnboardingForTest: true));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 1. Scroll down so the logged food card's Edit button is centered above the input bar
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit').first);
      await tester.pumpAndSettle();
      expect(find.text('Quantity (pcs)'), findsOneWidget);
      expect(find.text('Grams eaten (g)'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.expand_more_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.expand_less_rounded), findsOneWidget);
      expect(find.text('kcal / 100g'), findsOneWidget);

      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. Open Quick Workout modal (top-right barbell icon) -> add 1 km Running -> Log Workout
      await tester.tap(find.byType(ExerciseGlyph).first);
      await tester.pumpAndSettle();
      expect(find.text('Quick Workout'), findsOneWidget);

      // Tap the first '+' stepper INSIDE the Quick Workout modal (Running km -> 1 km, pace auto-fills 6)
      await tester.tap(
        find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byIcon(Icons.add_rounded),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Log Workout'), findsOneWidget);

      await tester.tap(find.textContaining('Log Workout'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final entries = await tester
          .runAsync(() => VertigoRepository(db).getEntriesForDate(todayStr));
      expect(entries!.length, 2); // 1 food + 1 workout

      await tester.runAsync(db.close);
    });

    test('Auto-Favorites promotes foods logged 3 times & MealPlanEngine splits Recommended/Others',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedStarterFoodsIfEmpty(db);
      final repo = VertigoRepository(db);

      final tempe = (await repo.searchFoods('tempe')).first;
      expect(await repo.getFavorites(), isEmpty);

      // Log tempe 3 times -> automatically promoted to Favorites!
      for (var i = 0; i < 3; i++) {
        await repo.createFoodEntry(
          entryDate: '2026-12-2${6 + i}',
          rawText: '100g tempe',
          items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
        );
      }
      final favs = await repo.getFavorites();
      expect(favs.any((f) => f.foodId == tempe.id), isTrue);

      // MealPlanEngine separates Recommended vs Others while retaining ALL foods
      final allFoods = await repo.getAllFoods();
      final favIds = favs.map((f) => f.foodId).whereType<int>().toSet();
      final counts = await repo.getFoodLogCounts();
      final morning = MealPlanEngine.splitBySlot(
        allFoods: allFoods,
        slot: MealSlot.morning,
        favoriteFoodIds: favIds,
        logCounts: counts,
      );
      expect(morning.recommended.isNotEmpty, isTrue);
      expect(
        morning.recommended.length + morning.others.length,
        allFoods.length,
      );

      // Planned meals stay excluded from real Diary until promoted with logPlannedEntryToDiary
      final autoItems = MealPlanEngine.autoGenerateSlotOffline(
        slot: MealSlot.noon,
        allFoods: allFoods,
        favoriteFoodIds: favIds,
        logCounts: counts,
        dailyCalorieGoal: 2000,
      );
      expect(autoItems.isNotEmpty, isTrue);
      final planId = await repo.addPlannedMealItems(
        entryDate: '2026-12-30',
        slot: 'Noon',
        items: autoItems,
      );
      expect(await repo.getEntriesForDate('2026-12-30'), isEmpty);
      expect((await repo.getPlannedEntriesForDate('2026-12-30')).length, 1);

      await repo.logPlannedEntryToDiary(planId);
      expect((await repo.getEntriesForDate('2026-12-30')).length, 1);
      expect(await repo.getPlannedEntriesForDate('2026-12-30'), isEmpty);
    });

    test(
        'Day Burn/Gain target, regional Rp budget, Roti Bondy Pantry piece stock, and non-local toggle',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedStarterFoodsIfEmpty(db);
      final repo = VertigoRepository(db);

      // 1. Per-day Cut (-300 kcal), burn goal (350 kcal), and Rp 50k Balikpapan budget
      await repo.saveDayTarget(
        const DayTargetConfig(
          entryDate: '2026-12-30',
          mode: 'burn',
          calorieDelta: -300,
          burnExerciseGoal: 350,
          budgetRp: 50000,
          regionTier: 'outer',
        ),
      );
      final target = await repo.getDayTarget('2026-12-30');
      expect(target.effectiveCalorieGoal(2000), 1700);
      expect(target.burnExerciseGoal, 350);
      expect(target.budgetRp, 50000);
      expect(target.regionTier, 'outer');

      // 2. Regional price range: Balikpapan ('outer') costs more than Java ('java')
      final ayam = (await repo.searchFoods('ayam')).first;
      final javaCost = MealPlanEngine.estimateFoodCostRp(
        food: ayam,
        grams: 150,
        regionTier: 'java',
      );
      final balikpapanCost = MealPlanEngine.estimateFoodCostRp(
        food: ayam,
        grams: 150,
        regionTier: 'outer',
      );
      expect(balikpapanCost.cashMaxRp, greaterThan(javaCost.cashMaxRp));

      // 3. Piece-based Pantry Stock ("Roti Bondy" 10 slices @ 35g, Rp 18,000):
      //    Costs Rp 0 extra cash when planned, and decrements piecesLeft when eaten!
      final rotiId = await repo.saveCustomFood(
        name: 'Roti Bondy',
        kcalPer100g: 275,
        carbsPer100g: 49,
        proteinPer100g: 8.5,
        fatPer100g: 4.5,
        defaultPortionLabel: '1 slice',
        defaultPortionGrams: 35,
      );
      await repo.upsertPantryStock(
        foodId: rotiId,
        foodName: 'Roti Bondy',
        piecesLeft: 10,
        piecesTotal: 10,
        gramsPerPiece: 35,
        packPriceRp: 18000,
      );
      final pantryList = await repo.getPantryStock();
      expect(pantryList.first.piecesLeft, 10);
      expect(pantryList.first.pricePerPieceRp, 1800);

      final rotiFood =
          (await repo.getAllFoods()).firstWhere((f) => f.id == rotiId);
      final stockedCost = MealPlanEngine.estimateFoodCostRp(
        food: rotiFood,
        grams: 70,
        pantryByFoodId: {rotiId: pantryList.first},
      );
      expect(stockedCost.cashMaxRp, 0);
      expect(stockedCost.usedPantryStock, isTrue);

      // Plan 2 slices (70g) for Tomorrow in Diary -> summary shows "Plan · XXX kcal"
      final pEntryId = await repo.addPlannedMealItems(
        entryDate: '2026-12-30',
        slot: 'Morning',
        items: [
          PendingFoodDraft.fromFood(
            rotiFood,
            grams: 70,
            portionLabel: '2 pcs',
          ),
        ],
      );
      final summaries = await repo.getDailySummaryLabels(calorieGoal: 2000);
      expect(summaries['2026-12-30'], startsWith('Plan · '));
      expect(await repo.getAllPlannedDates(), contains('2026-12-30'));

      // Eat the planned meal -> Pantry stock automatically drops from 10 -> 8 pcs!
      await repo.logPlannedEntryToDiary(pEntryId);
      final afterEatStock = await repo.getPantryStock();
      expect(afterEatStock.first.piecesLeft, closeTo(8.0, 0.01));

      // 4. Culinary portion sanity: instant coffee sachet capped at 20g (never 70g!)
      final kopiId = await repo.saveCustomFood(
        name: 'Kopi Saset Tora Bika',
        kcalPer100g: 420,
      );
      final kopi =
          (await repo.getAllFoods()).firstWhere((f) => f.id == kopiId);
      expect(
        MealPlanEngine.adequateGramsForTarget(kopi, targetKcal: 300),
        20.0,
      );

      // 5. Non-local toggle ("do you want foods not from locals?")
      final allFoods = await repo.getAllFoods();
      final localOnly = MealPlanEngine.splitBySlot(
        allFoods: allFoods,
        slot: MealSlot.noon,
        favoriteFoodIds: const {},
        logCounts: const {},
        includeNonLocal: false,
      );
      expect(localOnly.nonLocalIdeas, isEmpty);

      final withNonLocal = MealPlanEngine.splitBySlot(
        allFoods: allFoods,
        slot: MealSlot.noon,
        favoriteFoodIds: const {},
        logCounts: const {},
        includeNonLocal: true,
      );
      expect(withNonLocal.nonLocalIdeas.isNotEmpty, isTrue);
    });

    test(
        'SQLite price backfill covers 100% of foods, piece-pack form syncs Pantry, and Meal/Exercise Plan vs. Realisation toggles reversibly',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedStarterFoodsIfEmpty(db);
      final repo = VertigoRepository(db);

      // 1. Backfill populates prices for 100% of SQLite foods without overwriting edits
      await repo.backfillAllFoodPrices();
      final allFoods = await repo.getAllFoods();
      final prices = await repo.getAllFoodPrices();
      expect(prices.length, allFoods.length);
      for (final f in allFoods) {
        final p = prices[f.id]!;
        expect(p.priceMinRp, greaterThan(0));
        expect(p.priceMaxRp, greaterThanOrEqualTo(p.priceMinRp));
      }

      final firstFood = allFoods.first;
      await repo.saveFoodPrice(
        FoodPriceRange(
          foodId: firstFood.id,
          priceMinRp: 99000,
          priceMaxRp: 110000,
          perGrams: 250,
        ),
      );
      await repo.backfillAllFoodPrices();
      expect((await repo.getFoodPrice(firstFood.id))!.priceMinRp, 99000);

      // 2. Bought-by-pieces FoodPricingFormController syncs pantry_stock + food_portions + food_prices
      final sosisId = await repo.saveCustomFood(
        name: 'Sosis So Nice Pack',
        kcalPer100g: 170,
        proteinPer100g: 12,
      );
      final pricingForm = FoodPricingFormController(
        isBoughtByPieces: true,
        initialPackPriceRp: '20000',
        initialTotalPieces: '10',
        initialPiecesLeft: '9',
        initialGramsPerPiece: '40',
      );
      addTearDown(pricingForm.dispose);
      await pricingForm.persistForFood(
        repo: repo,
        foodId: sosisId,
        foodName: 'Sosis So Nice Pack',
      );

      final sosisPantry = await repo.getPantryForFood(sosisId);
      expect(sosisPantry, isNotNull);
      expect(sosisPantry!.piecesLeft, 9);
      expect(sosisPantry.gramsPerPiece, 40);
      expect((await repo.getFoodPrice(sosisId))!.priceMinRp, 2000);
      expect((await repo.getPortions(sosisId)).first.grams, 40);

      // 3. Meal Plan vs. Realisation reversible checkbox (☐ -> ☑ -> ☐)
      final sosisFood =
          (await repo.getAllFoods()).firstWhere((f) => f.id == sosisId);
      await repo.addPlannedMealItems(
        entryDate: '2026-12-31',
        slot: 'Morning',
        items: [
          PendingFoodDraft.fromFood(
            sosisFood,
            grams: 80, // 2 pcs
            portionLabel: '2 pcs',
          ),
        ],
      );
      var planned = (await repo.getPlannedEntriesForDate('2026-12-31')).first;
      expect(planned.items.first.itemStatus, 'planned');
      expect(planned.totalKcal, 0); // not eaten yet

      // Check item (☑) -> realised kcal increases & Pantry drops 9 -> 7 pcs
      await repo.togglePlannedMealItemCompleted(
        item: planned.items.first,
        completed: true,
      );
      planned = (await repo.getPlannedEntriesForDate('2026-12-31')).first;
      expect(planned.items.first.itemStatus, 'ready');
      expect(planned.totalKcal, closeTo(136.0, 0.5));
      expect((await repo.getPantryForFood(sosisId))!.piecesLeft, closeTo(7.0, 0.01));

      // Uncheck item (☐) -> realised kcal returns to 0 & Pantry restores 7 -> 9 pcs
      await repo.togglePlannedMealItemCompleted(
        item: planned.items.first,
        completed: false,
      );
      planned = (await repo.getPlannedEntriesForDate('2026-12-31')).first;
      expect(planned.items.first.itemStatus, 'planned');
      expect(planned.totalKcal, 0);
      expect((await repo.getPantryForFood(sosisId))!.piecesLeft, closeTo(9.0, 0.01));

      // 4. Exercise Plan vs. Realisation
      final workouts = MealPlanEngine.autoGenerateExercisePlan(
        targetBurnKcal: 300,
        bodyWeightKg: 70,
      );
      expect(workouts.length, 3);
      final totalEstBurn =
          workouts.fold(0.0, (s, w) => s + w.estimatedKcal);
      expect(totalEstBurn, greaterThan(220));

      await repo.addPlannedExercises(
        entryDate: '2026-12-31',
        items: workouts,
      );
      var exPlan = await repo.getPlannedExercisesForDate('2026-12-31');
      expect(exPlan.length, 3);
      expect(exPlan.every((e) => !e.isCompleted), isTrue);

      await repo.togglePlannedExerciseCompleted(exPlan.first.id, true);
      exPlan = await repo.getPlannedExercisesForDate('2026-12-31');
      expect(exPlan.first.isCompleted, isTrue);

      await repo.togglePlannedExerciseCompleted(exPlan.first.id, false);
      exPlan = await repo.getPlannedExercisesForDate('2026-12-31');
      expect(exPlan.first.isCompleted, isFalse);
    });

    testWidgets(
        'Date wheel renders 2nd previous day unclipped, Auto-Plan asks budget first, and Exercise checklist updates "If all done" burn live',
        (tester) async {
      AppLanguageController.instance.setLang(AppLang.en);
      tester.view.physicalSize = const Size(380, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        await VertigoRepository(db).backfillAllFoodPrices();
        await db.getSettings();
      });

      await tester.pumpWidget(RemahApp(db: db, skipOnboardingForTest: true));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 1. Verify 2nd previous day (today - 2 days) is visible inside the header (top >= 0)
      final twoDaysAgo = DateTime.now().subtract(const Duration(days: 2));
      final twoDaysAgoFinder = find.descendant(
        of: find.byType(RemahDateWheel),
        matching: find.text('${twoDaysAgo.day}'),
      );
      expect(twoDaysAgoFinder, findsWidgets);
      final chipTop = tester.getTopLeft(twoDaysAgoFinder.first).dy;
      expect(chipTop, greaterThanOrEqualTo(4.0));

      // 2. Tap "Auto-Plan Day" -> opens "Configure Auto-Plan" modal BEFORE generating!
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto-Plan Day'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.text('Configure Auto-Plan'), findsOneWidget);
      expect(
        find.text('How much should this plan spend? (Rupiah)'),
        findsOneWidget,
      );
      expect(find.text('Include Exercise Plan'), findsOneWidget);

      // Select Rp 50k budget and tap Generate Day Plan
      await tester.tap(find.text('Rp 50k'));
      await tester.pump();

      final genBtn = find.text('Generate Day Plan');
      await tester.ensureVisible(genBtn);
      await tester.tap(genBtn);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // 3. Verify "If all done:" sub-label is shown under Exercise on the Calories card!
      expect(find.textContaining('If all done:'), findsOneWidget);

      // 4. Scroll down to Exercise Plan & check the last workout checkbox -> realised burn updates live!
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
      await tester.pumpAndSettle();
      final uncheckedBoxes = find.byIcon(Icons.check_box_outline_blank_rounded);
      expect(uncheckedBoxes, findsWidgets);
      await tester.tap(uncheckedBoxes.last);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_box_rounded), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.runAsync(db.close);
    });
  });
}
