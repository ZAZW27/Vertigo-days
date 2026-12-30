import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/body_metrics.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/services/food_input_parser.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/db/starter_foods_seed.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/main.dart';
import 'package:remah/ui/screens/diary_screen.dart';
import 'package:remah/ui/widgets/day_plan_card.dart';
import 'package:remah/ui/widgets/exercise_picker_sheet.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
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

      // 4. Open Today's slide-out plan panel via the right-edge pen tab & check the workout checkbox!
      await tester.tap(find.byKey(const ValueKey('today_plan_pen_tab')));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const ValueKey('today_plan_panel_card')),
        const Offset(0, -450),
      );
      await tester.pumpAndSettle();
      final uncheckedBoxes = find.byIcon(Icons.check_box_outline_blank_rounded);
      expect(uncheckedBoxes, findsWidgets);
      await tester.ensureVisible(uncheckedBoxes.last);
      await tester.pumpAndSettle();
      await tester.tap(uncheckedBoxes.last);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_box_rounded), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.runAsync(db.close);
    });
  });

  group('Stacked Multi-Food Diary Editor', () {
    testWidgets(
        'edits 2 items in one save, accepts comma decimals ("2,0"), toggles green<->gold, and recalculates pcs & resets price on rename without mutating old food',
        (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      late List<EntryItem> entryItems;
      late Food origNasi;

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        await repo.backfillAllFoodPrices();

        final yogurt = (await repo.searchFoods('Greek yogurt')).first;
        origNasi = (await repo.searchFoods('Nasi putih')).first;

        await repo.createFoodEntry(
          entryDate: '2026-12-30',
          rawText: 'yogurt and rice',
          items: [
            PendingFoodDraft.fromFood(
              yogurt,
              grams: 400,
              portionLabel: '2.7 pcs',
            ),
            PendingFoodDraft.fromFood(
              origNasi,
              grams: 150,
              portionLabel: '1 piring',
            ),
          ],
        );
        entryItems = (await repo.getEntriesForDate('2026-12-30')).first.items;
      });

      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await showEditDiaryEntrySheet(
                    ctx,
                    repo: repo,
                    items: entryItems,
                  );
                },
                child: const Text('Open Editor'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Editor'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      // Active card body stays green (#4B5A47), top strip starts green, and 2nd food ("Nasi putih") peeks full-width behind
      Container frontSurface() => tester.widget<Container>(
            find.byKey(const ValueKey('active_edit_card_surface')),
          );
      AnimatedContainer topStrip() => tester.widget<AnimatedContainer>(
            find.byKey(const ValueKey('active_edit_top_strip')),
          );
      expect(
        (frontSurface().decoration as BoxDecoration).color,
        RemahColors.surface,
      );
      expect(
        (topStrip().decoration as BoxDecoration).color,
        RemahColors.surface,
      );
      final bgCard2Finder =
          find.byKey(ValueKey('stacked_bg_card_${entryItems[1].id}'));
      expect(bgCard2Finder, findsOneWidget);
      expect(
        tester.getSize(bgCard2Finder).width,
        tester.getSize(find.byKey(const ValueKey('active_edit_card_surface'))).width,
      );

      // Edit Quantity (pcs) with comma decimal "2,0" (2.0 * 150g = 300g):
      // Active card body STAYS green, while ONLY top strip turns GOLD
      final qtyField = find.widgetWithText(TextField, 'Quantity (pcs)');
      await tester.enterText(qtyField, '2,0');
      await tester.pumpAndSettle();
      expect(
        (frontSurface().decoration as BoxDecoration).color,
        RemahColors.surface,
      );
      expect(
        (topStrip().decoration as BoxDecoration).color,
        RemahColors.accent,
      );

      // Revert grams back to original "400" -> top strip returns to GREEN
      final gramsField = find.widgetWithText(TextField, 'Grams eaten (g)');
      await tester.enterText(gramsField, '400');
      await tester.pumpAndSettle();
      expect(
        (topStrip().decoration as BoxDecoration).color,
        RemahColors.surface,
      );

      // Set Quantity to "2,0" (300 g) again -> top strip turns GOLD
      await tester.enterText(qtyField, '2,0');
      await tester.pumpAndSettle();
      expect(
        (topStrip().decoration as BoxDecoration).color,
        RemahColors.accent,
      );

      // Tap background stacked card ("Nasi putih") to bring it to the front
      await tester.tap(bgCard2Finder);
      await tester.pumpAndSettle();

      // Card 2 starts untouched -> top strip is GREEN, while tucked Card 1 ("Greek yogurt") is darkened GOLD
      expect(
        (topStrip().decoration as BoxDecoration).color,
        RemahColors.surface,
      );
      final tuckedEditedContainer = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(ValueKey('stacked_bg_card_${entryItems[0].id}')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      final tuckedEditedCol =
          (tuckedEditedContainer.decoration as BoxDecoration).color!;
      // Darkened gold has significantly more red than blue
      expect(tuckedEditedCol.r, greaterThan(tuckedEditedCol.b + 0.20));

      // Rename Card 2 ("Nasi putih", 150g, Rp 3000-5000) -> "Telur rebus" (1 butir = 50g, Rp 2000-3500)
      final titleInput =
          find.byKey(ValueKey('food_title_input_${entryItems[1].id}'));
      await tester.tap(titleInput);
      await tester.enterText(titleInput, 'Telur rebus');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      // Grams stayed 150, Quantity recalculated to 3 (150g / 50g), and Min Rp reset to 2000 (not 3000)
      final card2Grams = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Grams eaten (g)'),
      );
      final card2Qty = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Quantity (pcs)'),
      );
      final card2MinRp = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Min Rp'),
      );
      expect(card2Grams.controller!.text, '150');
      expect(card2Qty.controller!.text, '3');
      expect(card2MinRp.controller!.text, '2000');

      // One "Save changes" saves BOTH edited cards together
      await tester.tap(find.text('Save changes'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      // Verify SQLite updates & old saved food ("Nasi putih") isolation
      final savedEntry = await tester.runAsync(
        () async => (await repo.getEntriesForDate('2026-12-30')).first,
      );
      expect(savedEntry!.items[0].name, 'Greek yogurt');
      expect(savedEntry.items[0].grams, 300);
      expect(savedEntry.items[1].name, 'Telur rebus');
      expect(savedEntry.items[1].grams, 150);
      expect(savedEntry.items[1].portionLabel, '3 pcs');

      final nasiInLibrary = await tester.runAsync(
        () async => (await (db.select(db.foods)
                  ..where((t) => t.id.equals(origNasi.id)))
                .getSingle()),
      );
      expect(nasiInLibrary!.name, 'Nasi putih');

      await tester.runAsync(db.close);
    });

    testWidgets(
        'outside tap and swipe-down ask before discarding, and discarding creates zero new food rows',
        (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      late List<EntryItem> entryItems;
      late int foodCountBefore;

      final fakeLookup = _ControllableLookupService(
        onAiLookup: (q) async => const RemoteFoodResult(
          name: 'Soto Banjar Spesial',
          source: 'gemini',
          isAiEstimate: true,
          kcalPer100g: 140,
          carbsPer100g: 14,
          proteinPer100g: 11,
          fatPer100g: 4.5,
          defaultPortionLabel: '1 mangkuk',
          defaultPortionGrams: 250,
        ),
      );

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        await repo.backfillAllFoodPrices();
        final tempe = (await repo.searchFoods('Tempe goreng')).first;
        await repo.createFoodEntry(
          entryDate: '2026-12-30',
          rawText: 'tempe',
          items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
        );
        entryItems = (await repo.getEntriesForDate('2026-12-30')).first.items;
        foodCountBefore = (await repo.getAllFoods()).length;
      });

      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await showEditDiaryEntrySheet(
                    ctx,
                    repo: repo,
                    items: entryItems,
                    lookupService: fakeLookup,
                    loadAiConfig: () async => const AiConfig(
                      apiKey: 'AIzaFakeTestKey',
                      provider: AiProviderKind.gemini,
                      selectedModel: 'gemini-3.5-flash-lite',
                    ),
                  );
                },
                child: const Text('Open Editor'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Editor'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      // Rename to brand-new AI food "Soto Banjar Spesial"
      final titleInput =
          find.byKey(ValueKey('food_title_input_${entryItems[0].id}'));
      await tester.tap(titleInput);
      await tester.enterText(titleInput, 'Soto Banjar Spesial');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.text('AI estimate'), findsOneWidget);

      // Before pressing Save, NO new row exists in `foods`!
      final midCount =
          await tester.runAsync(() async => (await repo.getAllFoods()).length);
      expect(midCount, foodCountBefore);

      // 1. Tap outside barrier -> must ask "Discard unsaved changes?"
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsNothing);
      expect(find.text('Save changes'), findsOneWidget);

      // 2. Swipe down on the drag handle -> must ALSO ask "Discard unsaved changes?"
      await tester.drag(
        find.byKey(const ValueKey('edit_sheet_drag_handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);

      // Confirm Discard
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      // Verify zero new food rows were left behind and original entry item is untouched
      final afterCount =
          await tester.runAsync(() async => (await repo.getAllFoods()).length);
      expect(afterCount, foodCountBefore);
      final unchangedEntry = await tester.runAsync(
        () async => (await repo.getEntriesForDate('2026-12-30')).first,
      );
      expect(unchangedEntry!.items.first.name, 'Tempe goreng');
      expect(unchangedEntry.items.first.kcal!.round(), 225);

      await tester.runAsync(db.close);
    });

    testWidgets(
        'failed offline rename keeps old nutrition, warns user, blocks silent mismatched save, and recovers on Retry',
        (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      late List<EntryItem> entryItems;
      bool offline = true;

      final fakeLookup = _ControllableLookupService(
        onOffLookup: (q) async {
          if (offline) {
            throw const FoodLookupException(
              LookupFailureKind.offline,
              'You appear to be offline.',
            );
          }
          return const [];
        },
        onAiLookup: (q) async => const RemoteFoodResult(
          name: 'Ayam Taliwang',
          source: 'gemini',
          isAiEstimate: true,
          kcalPer100g: 190,
          carbsPer100g: 3.0,
          proteinPer100g: 24.0,
          fatPer100g: 10.0,
          fiberPer100g: null, // unknown stays null -> '-'
        ),
      );

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        final tempe = (await repo.searchFoods('Tempe goreng')).first;
        await repo.createFoodEntry(
          entryDate: '2026-12-30',
          rawText: 'tempe',
          items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
        );
        entryItems = (await repo.getEntriesForDate('2026-12-30')).first.items;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showEditDiaryEntrySheet(
                  ctx,
                  repo: repo,
                  items: entryItems,
                  lookupService: fakeLookup,
                  loadAiConfig: () async => const AiConfig(
                    apiKey: 'AIzaFakeTestKey',
                    provider: AiProviderKind.gemini,
                    selectedModel: 'gemini-3.5-flash-lite',
                  ),
                ),
                child: const Text('Open Editor'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Editor'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      // Rename while offline -> keeps old nutrition (225 kcal), warns user, shows Retry
      final titleInput =
          find.byKey(ValueKey('food_title_input_${entryItems[0].id}'));
      await tester.tap(titleInput);
      await tester.enterText(titleInput, 'Ayam Taliwang');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.textContaining('You appear to be offline.'), findsOneWidget);
      expect(find.text('225 kcal'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Pressing "Save changes" blocks silent mismatched save & asks explicitly
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(
        find.text('Nutrition not updated for "Ayam Taliwang"'),
        findsOneWidget,
      );

      // Go back online and tap "Retry lookup" from the guard dialog
      offline = false;
      await tester.tap(find.text('Retry lookup'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.text('190 kcal'), findsOneWidget);
      expect(find.text('AI estimate'), findsOneWidget);

      // Save now succeeds cleanly and preserves null fiber (shown as '-', never 0)
      await tester.tap(find.text('Save changes'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      final updated = await tester.runAsync(
        () async => (await repo.getEntriesForDate('2026-12-30')).first,
      );
      expect(updated!.items.first.name, 'Ayam Taliwang');
      expect(updated.items.first.kcal!.round(), 190);
      expect(updated.items.first.fiber, isNull);
      expect(updated.totalFiber, isNull);

      await tester.runAsync(db.close);
    });

    testWidgets(
        'ignores stale lookup results when renamed again, ignores post-close results, keeps unresolved pending uncounted, and fits 5+ "+1" stack on 320x640 with keyboard',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      late List<EntryItem> fiveItems;

      final completers = <String, Completer<RemoteFoodResult>>{
        'rawon': Completer<RemoteFoodResult>(),
        'gado gado': Completer<RemoteFoodResult>(),
        'late soto': Completer<RemoteFoodResult>(),
      };

      final fakeLookup = _ControllableLookupService(
        onAiLookup: (q) => completers[q.toLowerCase()]!.future,
      );

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        final foods = await repo.getAllFoods();
        await repo.createFoodEntry(
          entryDate: '2026-12-30',
          rawText: '5 items with 1 pending',
          items: [
            PendingFoodDraft.fromFood(foods[0], grams: 100),
            PendingFoodDraft.fromFood(foods[1], grams: 100),
            PendingFoodDraft.fromFood(foods[2], grams: 100),
            PendingFoodDraft.fromFood(foods[3], grams: 100),
            const PendingFoodDraft(
              name: 'Mystery Dish',
              grams: 120,
              itemStatus: 'pending',
            ),
          ],
        );
        fiveItems = (await repo.getEntriesForDate('2026-12-30')).first.items;
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            viewInsets: EdgeInsets.only(bottom: 210), // simulated open keyboard
          ),
          child: MaterialApp(
            theme: buildRemahTheme(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showEditDiaryEntrySheet(
                    ctx,
                    repo: repo,
                    items: fiveItems,
                    lookupService: fakeLookup,
                    loadAiConfig: () async => const AiConfig(
                      apiKey: 'AIzaFakeTestKey',
                      provider: AiProviderKind.gemini,
                      selectedModel: 'gemini-3.5-flash-lite',
                    ),
                  ),
                  child: const Text('Open 5-Item Editor'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open 5-Item Editor'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 5 foods -> 1 front + 3 behind + "+1" badge, zero overflow on 320x640 + keyboard!
      expect(
        find.byKey(const ValueKey('stacked_plus_more_badge')),
        findsOneWidget,
      );
      expect(find.text('+1'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Start lookup #1 ("Rawon"), then immediately rename to "Gado Gado" (lookup #2)
      final titleInput =
          find.byKey(ValueKey('food_title_input_${fiveItems[0].id}'));
      await tester.enterText(titleInput, 'Rawon');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      await tester.enterText(titleInput, 'Gado Gado');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      // Resolve #2 ("Gado Gado" = 152 kcal/100g) first
      completers['gado gado']!.complete(
        const RemoteFoodResult(
          name: 'Gado Gado',
          source: 'gemini',
          isAiEstimate: true,
          kcalPer100g: 152,
          carbsPer100g: 17,
          proteinPer100g: 8,
          fatPer100g: 6,
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      expect(find.text('152 kcal'), findsOneWidget);

      // Now stale lookup #1 ("Rawon" = 310 kcal/100g) arrives late -> MUST BE IGNORED!
      completers['rawon']!.complete(
        const RemoteFoodResult(
          name: 'Rawon',
          source: 'gemini',
          isAiEstimate: true,
          kcalPer100g: 310,
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      expect(find.text('152 kcal'), findsOneWidget);
      expect(find.text('310 kcal'), findsNothing);

      // Save all (note item #5 was pending and unresolved -> stays 'pending' and uncounted)
      await tester.tap(find.text('Save changes'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      final savedEntry = await tester.runAsync(
        () async => (await repo.getEntriesForDate('2026-12-30')).first,
      );
      expect(savedEntry!.items[0].name, 'Gado Gado');
      expect(savedEntry.items[4].itemStatus, 'pending');
      expect(savedEntry.items[4].kcal, isNull);
      expect(savedEntry.entry.status, 'pending');

      // Reopen, start a slow lookup ("Late Soto"), discard/close while in-flight,
      // then complete the future AFTER sheet closes -> zero crash or mutation!
      await tester.tap(find.text('Open 5-Item Editor'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      final reopenedTitle =
          find.byKey(ValueKey('food_title_input_${fiveItems[0].id}'));
      await tester.enterText(reopenedTitle, 'Late Soto');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Discard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      completers['late soto']!.complete(
        const RemoteFoodResult(
          name: 'Late Soto',
          source: 'gemini',
          isAiEstimate: true,
          kcalPer100g: 99,
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      final afterLate = await tester.runAsync(
        () async => (await repo.getEntriesForDate('2026-12-30')).first,
      );
      expect(afterLate!.items[0].name, 'Gado Gado');

      await tester.runAsync(db.close);
    });

    testWidgets(
        'Review before saving opens expanded by default and keeps Food name in basic fields',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final repo = VertigoRepository(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showReviewRemoteFoodSheet(
                  ctx,
                  repo: repo,
                  result: const RemoteFoodResult(
                    name: 'Nasi Padang Ayam Goreng',
                    source: 'gemini',
                    isAiEstimate: true,
                    kcalPer100g: 195,
                    carbsPer100g: 22.0,
                    proteinPer100g: 9.5,
                    fatPer100g: 7.8,
                    defaultPortionLabel: '1 piring',
                    defaultPortionGrams: 350,
                  ),
                ),
                child: const Text('Open Review'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Review'));
      await tester.pumpAndSettle();

      // Opened by default: both Food name AND per-100g macros are immediately visible
      expect(find.widgetWithText(TextField, 'Food name'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'kcal / 100g'), findsOneWidget);
      expect(find.text('Hide advanced options'), findsOneWidget);

      // Collapsing advanced options hides per-100g macros, while Food name stays in basics!
      await tester.tap(find.text('Hide advanced options'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Food name'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'kcal / 100g'), findsNothing);

      await tester.runAsync(db.close);
    });
  });

  group('DayPlanCard, Slide-Out Panel, Past Lock & Expanded Food List', () {
    testWidgets('Panel adds to today while another date is selected',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = today.add(const Duration(days: 1));
      final todayKey = DateFormat('yyyy-MM-dd').format(today);
      final tomorrowKey = DateFormat('yyyy-MM-dd').format(tomorrow);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        await repo.backfillAllFoodPrices();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(db: db, initialDate: tomorrow),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      // Open Today's slide-out plan panel via the right-edge pen tab while viewing tomorrow
      await tester.tap(find.byKey(const ValueKey('today_plan_pen_tab')));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final panelCard = find.byKey(const ValueKey('today_plan_panel_card'));
      expect(panelCard, findsOneWidget);
      expect(
        find.descendant(
          of: panelCard,
          matching: find.textContaining('Today ·'),
        ),
        findsOneWidget,
      );

      // Tap "+ Pick" inside the panel and add the first food
      await tester.tap(
        find.descendant(of: panelCard, matching: find.text('+ Pick')),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final todayPlanned =
          await tester.runAsync(() => repo.getPlannedEntriesForDate(todayKey));
      final tomorrowPlanned = await tester
          .runAsync(() => repo.getPlannedEntriesForDate(tomorrowKey));

      expect(todayPlanned, isNotEmpty);
      expect(tomorrowPlanned, isEmpty);

      await tester.runAsync(db.close);
    });

    testWidgets(
        'Past card is locked; Edit unlocks; changing date locks it again',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final yesterdayKey = DateFormat('yyyy-MM-dd').format(yesterday);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        final yogurt = (await repo.searchFoods('Greek yogurt')).first;
        await repo.addPlannedMealItems(
          entryDate: yesterdayKey,
          slot: 'Morning',
          items: [PendingFoodDraft.fromFood(yogurt, grams: 150)],
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(db: db, initialDate: yesterday),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final lockBtn = find.byKey(ValueKey('day_plan_lock_btn_$yesterdayKey'));
      expect(lockBtn, findsOneWidget);
      expect(
        find.descendant(of: lockBtn, matching: find.text('Edit')),
        findsOneWidget,
      );
      expect(tester.widget<DayPlanCard>(find.byType(DayPlanCard)).locked, isTrue);

      // Tap Edit -> unlocks & switches label to Done
      await tester.tap(lockBtn);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: lockBtn, matching: find.text('Done')),
        findsOneWidget,
      );
      expect(
        tester.widget<DayPlanCard>(find.byType(DayPlanCard)).locked,
        isFalse,
      );

      // Change date to today via the date wheel "Today" button -> then return to yesterday -> locked again!
      await tester.tap(find.text('Today').first);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(find.byType(DayPlanCard), findsNothing);

      // Tap yesterday in the date wheel
      final yesterdayWheelChip = find.descendant(
        of: find.byType(RemahDateWheel),
        matching: find.text('${yesterday.day}'),
      );
      await tester.tap(yesterdayWheelChip.first);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      expect(tester.widget<DayPlanCard>(find.byType(DayPlanCard)).locked, isTrue);
      expect(
        find.descendant(of: lockBtn, matching: find.text('Edit')),
        findsOneWidget,
      );

      await tester.runAsync(db.close);
    });

    testWidgets("Locked controls don't write to the database", (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final yesterdayKey = DateFormat('yyyy-MM-dd').format(yesterday);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        final yogurt = (await repo.searchFoods('Greek yogurt')).first;
        await repo.addPlannedMealItems(
          entryDate: yesterdayKey,
          slot: 'Morning',
          items: [PendingFoodDraft.fromFood(yogurt, grams: 150)],
        );
        final exItems = MealPlanEngine.autoGenerateExercisePlan(
          targetBurnKcal: 250,
          bodyWeightKg: 70,
        ).take(1).toList();
        await repo.addPlannedExercises(
          entryDate: yesterdayKey,
          items: exItems,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(db: db, initialDate: yesterday),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final cardFinder = find.byType(DayPlanCard);
      expect(tester.widget<DayPlanCard>(cardFinder).locked, isTrue);

      // Try tapping every write control inside the locked DayPlanCard
      await tester.tap(
        find.descendant(of: cardFinder, matching: find.text('Auto Day')),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(of: cardFinder, matching: find.text('+ Pick')),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(of: cardFinder, matching: find.text('Check all')),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(of: cardFinder, matching: find.text('+ Add')).first,
      );
      await tester.pump();
      await tester.tap(
        find.descendant(of: cardFinder, matching: find.text('Greek yogurt')),
      );
      await tester.pump();
      await tester.tap(
        find
            .descendant(
              of: cardFinder,
              matching: find.byIcon(Icons.check_box_outline_blank_rounded),
            )
            .first,
      );
      await tester.pump();
      await tester.tap(
        find
            .descendant(
              of: cardFinder,
              matching: find.byIcon(Icons.close_rounded),
            )
            .first,
      );
      await tester.pump();

      // Scroll down to Exercise Plan & try tapping exercise checkbox, remove, and + Add
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await tester.pumpAndSettle();

      final exChecks = find.descendant(
        of: cardFinder,
        matching: find.byIcon(Icons.check_box_outline_blank_rounded),
      );
      await tester.tap(exChecks.last);
      await tester.pump();
      final exCloses = find.descendant(
        of: cardFinder,
        matching: find.byIcon(Icons.close_rounded),
      );
      await tester.tap(exCloses.last);
      await tester.pump();

      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      // Confirm zero writes happened in SQLite & no editor/modal opened
      final plannedMeals = await tester
          .runAsync(() => repo.getPlannedEntriesForDate(yesterdayKey));
      final plannedEx = await tester
          .runAsync(() => repo.getPlannedExercisesForDate(yesterdayKey));
      expect(plannedMeals!.single.items.single.itemStatus, 'planned');
      expect(plannedEx!.single.isCompleted, isFalse);
      expect(find.text('Save changes'), findsNothing);
      expect(find.text('Configure Auto-Plan'), findsNothing);

      await tester.runAsync(db.close);
    });

    testWidgets('Expanding and collapsing the list keeps unsaved edits',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      late VertigoRepository repo;
      late List<EntryItem> fiveItems;

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        repo = VertigoRepository(db);
        final foods = await repo.getAllFoods();
        await repo.createFoodEntry(
          entryDate: '2026-12-30',
          rawText: '5 foods for expand test',
          items: [
            PendingFoodDraft.fromFood(foods[0], grams: 100),
            PendingFoodDraft.fromFood(foods[1], grams: 100),
            PendingFoodDraft.fromFood(foods[2], grams: 100),
            PendingFoodDraft.fromFood(foods[3], grams: 100),
            PendingFoodDraft.fromFood(foods[4], grams: 100),
          ],
        );
        fiveItems = (await repo.getEntriesForDate('2026-12-30')).first.items;
      });

      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                hostContext = ctx;
                return ElevatedButton(
                  onPressed: () => showEditDiaryEntrySheet(
                    ctx,
                    repo: repo,
                    items: fiveItems,
                  ),
                  child: const Text('Open 5-Food Sheet'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open 5-Food Sheet'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();

      // Edit active card #1 grams: 100 -> 222
      await tester.enterText(
        find.widgetWithText(TextField, 'Grams eaten (g)'),
        '222',
      );
      await tester.pumpAndSettle();

      // 1. Drag up > 30px on a peeking strip to expand full food list
      final peekCard =
          find.byKey(ValueKey('stacked_bg_card_${fiveItems[1].id}'));
      await tester.drag(peekCard, const Offset(0, -80));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('expanded_food_list_sheet')),
        findsOneWidget,
      );
      for (final item in fiveItems) {
        expect(
          find.byKey(ValueKey('expanded_food_row_${item.id}')),
          findsOneWidget,
        );
      }

      // 2. Press Back -> collapses ONLY, does NOT close the sheet, keeps unsaved "222"!
      await Navigator.of(hostContext).maybePop();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('expanded_food_list_sheet')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('active_edit_card_surface')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Grams eaten (g)'))
            .controller!
            .text,
        '222',
      );

      // 3. Tap "+1" badge -> expands full list, then drag down on header -> collapses & keeps "222"
      await tester.tap(find.byKey(const ValueKey('stacked_plus_more_badge')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('expanded_food_list_sheet')),
        findsOneWidget,
      );

      await tester.drag(
        find.byKey(const ValueKey('expanded_food_list_header')),
        const Offset(0, 80),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('expanded_food_list_sheet')),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Grams eaten (g)'))
            .controller!
            .text,
        '222',
      );

      // 4. Tap "+1" badge, tap food #5 row -> makes food #5 active & collapses, then jump back to food #1 -> still "222"!
      await tester.tap(find.byKey(const ValueKey('stacked_plus_more_badge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('expanded_food_row_${fiveItems[4].id}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('food_title_input_${fiveItems[4].id}')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('stacked_plus_more_badge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('expanded_food_row_${fiveItems[0].id}')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Grams eaten (g)'))
            .controller!
            .text,
        '222',
      );

      await tester.runAsync(db.close);
    });
  });

  group('Bug Hunt Regression Tests', () {
    test('comma after number splits items ("roti 2, susu") while "1,5 porsi" stays one item',
        () {
      final split = FoodInputParser.parse('roti 2, susu');
      expect(split.length, 2);
      expect(split[0].query.toLowerCase(), 'roti');
      expect(split[0].quantity, 2);
      expect(split[1].query.toLowerCase(), 'susu');

      final decimal = FoodInputParser.parse('1,5 porsi nasi goreng');
      expect(decimal.length, 1);
      expect(decimal.first.quantity, closeTo(1.5, 0.01));
      expect(decimal.first.unit, 'porsi');
      expect(decimal.first.query.toLowerCase(), 'nasi goreng');
    });

    test('exercise word matching: crunches != running, rowing != row', () {
      final crunches = ExerciseParser.parse('crunches 20x3', bodyWeightKg: 70);
      expect(crunches.length, 1);
      expect(crunches.first.metValue, 4.0);

      final rowing = ExerciseParser.parse('20 mins rowing', bodyWeightKg: 70);
      expect(rowing.length, 1);
      expect(rowing.first.metValue, 7.0);

      final rows = ExerciseParser.parse('rows 40kg 10x3', bodyWeightKg: 70);
      expect(rows.length, 1);
      expect(rows.first.metValue, 5.0);

      final commaEx = ExerciseParser.parse(
        'curls 6 kg 12x3, bench press 40 kg 3x10',
        bodyWeightKg: 70,
      );
      expect(commaEx.length, 2);
    });

    test('with Save foods OFF, newly logged foods do not appear in search or library',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = VertigoRepository(db);
      await repo.updateSettings(
        const UserSettingsCompanion(saveFoodsLocally: Value(false)),
      );

      await repo.saveCustomFood(
        name: 'Secret Unsaved Snack',
        kcalPer100g: 250,
      );

      final searchRes = await repo.searchFoods('Secret Unsaved');
      final allSaved = await repo.getAllFoods();
      expect(searchRes, isEmpty);
      expect(
        allSaved.where((f) => f.name == 'Secret Unsaved Snack'),
        isEmpty,
      );
    });

    test('strength exercise logged on another date keeps that date in Strength Progress',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = VertigoRepository(db);

      final parsed = ExerciseParser.parse('curls 8 kg 12x3', bodyWeightKg: 70);
      await repo.createExerciseEntry(
        entryDate: '2026-11-15',
        rawText: 'curls 8 kg 12x3',
        exercises: parsed,
      );

      final sets = await repo.getAllStrengthSets();
      expect(sets.length, 1);
      expect(sets.first.loggedAt.year, 2026);
      expect(sets.first.loggedAt.month, 11);
      expect(sets.first.loggedAt.day, 15);
    });

    test('BodyMetrics NaN guard, stage gap closure, and Gemini empty-parts safety',
        () {
      expect(
        BodyMetrics.fromBmiAndAge(bmi: double.nan, ageYears: 25),
        isNull,
      );
      expect(BodyMetrics.stagesForRange(13.995, 13.999), [1]);

      expect(
        () => FoodLookupService.parseGeminiNutritionResponse(
          '{"candidates":[{"content":{"parts":[]}}]}',
          fallbackName: 'Tempe',
        ),
        throwsA(isA<FoodLookupException>()),
      );
      expect(
        () => FoodLookupService.parseGeminiNutritionResponse(
          'not valid json',
          fallbackName: 'Tempe',
        ),
        throwsA(isA<FoodLookupException>()),
      );
    });

    testWidgets(
        'Diary bottom spacing: ~16px below last card on long day, exact snapRange on empty day, and gold pen tab',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const snapRange =
          RemahDateWheel.expandedHeight - RemahDateWheel.collapsedHeight;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      // 1. Empty day: maxScrollExtent equals snapRange (just enough to collapse header, no extra gap)
      final emptyDb = AppDatabase(NativeDatabase.memory());
      addTearDown(emptyDb.close);
      await tester.runAsync(() => seedStarterFoodsIfEmpty(emptyDb));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('empty_day_diary'),
              db: emptyDb,
              initialDate: today,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final emptyPos = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(emptyPos.maxScrollExtent, closeTo(snapRange, 1.5));

      // Verify gold pen tab with dark icon and subtle shadow
      final penTab = find.byKey(const ValueKey('today_plan_pen_tab'));
      expect(penTab, findsOneWidget);
      final penContainer = tester.widget<Container>(
        find.descendant(of: penTab, matching: find.byType(Container)),
      );
      final penDeco = penContainer.decoration as BoxDecoration;
      expect(penDeco.color, RemahColors.accent);
      expect(penDeco.boxShadow, isNotEmpty);

      // 2. Long day: scrolled to bottom leaves only ~16px below the last entry card
      final longDb = AppDatabase(NativeDatabase.memory());
      addTearDown(longDb.close);
      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(longDb);
        final repo = VertigoRepository(longDb);
        final foods = await repo.getAllFoods();
        for (var i = 0; i < 6; i++) {
          await repo.createFoodEntry(
            entryDate: todayKey,
            rawText: 'Meal entry #$i',
            items: [PendingFoodDraft.fromFood(foods[i % foods.length], grams: 120)],
          );
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('long_day_diary'),
              db: longDb,
              initialDate: today,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final scrollFinder = find.byType(CustomScrollView);
      final scrollState = tester.state<ScrollableState>(
        find.descendant(of: scrollFinder, matching: find.byType(Scrollable)).first,
      );
      scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
      await tester.pumpAndSettle();

      final viewportBottom = tester.getBottomLeft(scrollFinder).dy;
      final lastCardBottom = tester.getBottomLeft(find.byType(RemahSurfaceCard).last).dy;
      expect(viewportBottom - lastCardBottom, closeTo(16.0, 2.0));

      // 3. Small screen (320x640) + 1.4x font + past day with plan card: zero overflow & reaches Row mode
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.4),
          ),
          child: MaterialApp(
            theme: buildRemahTheme(),
            home: Scaffold(
              backgroundColor: RemahColors.bg,
              body: DiaryScreen(
                key: const ValueKey('small_past_diary'),
                db: emptyDb,
                initialDate: today.subtract(const Duration(days: 1)),
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final smallPos = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            ).first,
          )
          .position;
      expect(smallPos.maxScrollExtent, greaterThanOrEqualTo(snapRange - 1.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Diary DayPlanCard uses isPanel=false while Today slide-in panel uses isPanel=true and fits small screen with large font',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = today.add(const Duration(days: 1));
      final yesterday = today.subtract(const Duration(days: 1));

      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        final repo = VertigoRepository(db);
        final foods = await repo.getAllFoods();
        await repo.addPlannedMealItems(
          entryDate: todayKey,
          slot: 'Morning',
          items: [
            PendingFoodDraft.fromFood(
              foods.first,
              grams: 120,
            ),
            const PendingFoodDraft(
              name: 'Very Long Indonesian Breakfast Name With Extra Toppings',
              grams: 150,
              kcal: 240,
              carbs: 28,
              protein: 14,
              fat: 8,
            ),
          ],
        );
        final exItems = MealPlanEngine.autoGenerateExercisePlan(
          targetBurnKcal: 200,
          bodyWeightKg: 70,
        ).take(1).toList();
        await repo.addPlannedExercises(
          entryDate: todayKey,
          items: exItems,
        );
      });

      // 1. Future day in Diary -> DayPlanCard has isPanel == false and uses RemahSurfaceCard
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('panel_mode_future'),
              db: db,
              initialDate: tomorrow,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final futureCardFinder = find.byType(DayPlanCard);
      expect(futureCardFinder, findsOneWidget);
      expect(tester.widget<DayPlanCard>(futureCardFinder).isPanel, isFalse);
      expect(
        find.descendant(
          of: futureCardFinder,
          matching: find.byType(RemahSurfaceCard),
        ),
        findsOneWidget,
      );

      // 2. Past day in Diary -> DayPlanCard also has isPanel == false
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('panel_mode_past'),
              db: db,
              initialDate: yesterday,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final pastCardFinder = find.byType(DayPlanCard);
      expect(pastCardFinder, findsOneWidget);
      expect(tester.widget<DayPlanCard>(pastCardFinder).isPanel, isFalse);

      // 3. Slide-in Today panel on a small screen (320x640) with 1.35x font -> isPanel == true, no inner RemahSurfaceCard, width <= 300, zero overflow
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.35),
          ),
          child: MaterialApp(
            theme: buildRemahTheme(),
            home: Scaffold(
              backgroundColor: RemahColors.bg,
              body: DiaryScreen(
                key: const ValueKey('panel_mode_today_small'),
                db: db,
                initialDate: today,
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('today_plan_pen_tab')));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      final panelCardFinder = find.byKey(const ValueKey('today_plan_panel_card'));
      expect(panelCardFinder, findsOneWidget);
      expect(tester.widget<DayPlanCard>(panelCardFinder).isPanel, isTrue);
      expect(
        find.descendant(
          of: panelCardFinder,
          matching: find.byType(RemahSurfaceCard),
        ),
        findsNothing,
      );
      final panelBox = tester.getRect(panelCardFinder);
      expect(panelBox.width, lessThanOrEqualTo(300.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Checked plan meals & exercises appear in Diary as "From plan · ..." without double counting and Delete unchecks them',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      final repo = VertigoRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        // Add 2 items in Morning plan: 1 checked (200 kcal), 1 unchecked (350 kcal)
        await repo.addPlannedMealItems(
          entryDate: todayKey,
          slot: 'Morning',
          items: const [
            PendingFoodDraft(
              name: 'Checked Plan Oats',
              grams: 100,
              kcal: 200,
              carbs: 30,
              protein: 10,
              fat: 4,
            ),
            PendingFoodDraft(
              name: 'Unchecked Plan Toast',
              grams: 80,
              kcal: 350,
              carbs: 50,
              protein: 8,
              fat: 12,
            ),
          ],
        );
        final planned = await repo.getPlannedEntriesForDate(todayKey);
        final oats = planned.single.items
            .firstWhere((i) => i.name == 'Checked Plan Oats');
        await repo.togglePlannedMealItemCompleted(item: oats, completed: true);

        // Add 1 checked planned exercise (180 kcal) + 1 unchecked (120 kcal)
        await repo.addPlannedExercises(
          entryDate: todayKey,
          items: const [
            ParsedExerciseItem(
              exerciseName: 'Checked Plan Jogging',
              category: 'cardio',
              durationMinutes: 20,
              metValue: 7.0,
              estimatedKcal: 180,
            ),
            ParsedExerciseItem(
              exerciseName: 'Unchecked Plan Stretch',
              category: 'cardio',
              durationMinutes: 15,
              metValue: 3.0,
              estimatedKcal: 120,
            ),
          ],
        );
        final exs = await repo.getPlannedExercisesForDate(todayKey);
        await repo.togglePlannedExerciseCompleted(
          exs.firstWhere((e) => e.exerciseName == 'Checked Plan Jogging').id,
          true,
        );

        // Single source of truth: no duplicate non-planned entries, summary/wheel count once
        expect(await repo.getEntriesForDate(todayKey), isEmpty);
        final summary = await repo.getDailyTotalsRange(todayKey, todayKey);
        expect(summary.single.kcal, closeTo(200.0, 0.01));
        final labels = await repo.getDailySummaryLabels(calorieGoal: 2000);
        expect(labels[todayKey], '200 kcal');
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('checked_plan_diary'),
              db: db,
              initialDate: today,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // Partly checked meal shows ONLY the checked item, labeled "From plan · Morning"
      expect(find.text('From plan · Morning'), findsOneWidget);
      expect(find.text('Checked Plan Oats'), findsOneWidget);
      expect(find.text('Unchecked Plan Toast'), findsNothing);

      // Checked exercise appears labeled "From plan · Exercise", unchecked does not
      expect(find.text('From plan · Exercise'), findsOneWidget);
      expect(find.text('Checked Plan Jogging'), findsOneWidget);
      expect(find.text('Unchecked Plan Stretch'), findsNothing);

      // Calories card counts exactly once: Food=200, Exercise=180, Remaining=1,980
      expect(find.text('200'), findsOneWidget);
      expect(find.text('180'), findsOneWidget);
      expect(find.text('1,980'), findsOneWidget);

      // Tap Delete on "From plan · Morning" -> unchecks it (removes card, keeps item in plan)
      final deleteButtons = find.text('Delete');
      expect(deleteButtons, findsNWidgets(2));
      await tester.ensureVisible(deleteButtons.first);
      await tester.tap(deleteButtons.first);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      expect(find.text('From plan · Morning'), findsNothing);
      expect(find.text('Checked Plan Oats'), findsNothing);

      // Tap Delete on "From plan · Exercise" -> unchecks exercise (removes card, keeps in plan)
      await tester.ensureVisible(find.text('Delete').first);
      await tester.tap(find.text('Delete').first);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      expect(find.text('From plan · Exercise'), findsNothing);
      expect(find.text('Checked Plan Jogging'), findsNothing);

      // Verify items still exist in the plan (just unchecked) and totals are 0
      await tester.runAsync(() async {
        final planned = await repo.getPlannedEntriesForDate(todayKey);
        expect(planned.single.items.length, 2);
        expect(
          planned.single.items.every((i) => i.itemStatus == 'planned'),
          isTrue,
        );
        final exs = await repo.getPlannedExercisesForDate(todayKey);
        expect(exs.length, 2);
        expect(exs.every((e) => !e.isCompleted), isTrue);
      });
    });

    testWidgets(
        'auto_generated flag persists across app restart and resets when the day plan becomes empty',
        (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('vertigo_restart_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final dbFile = File('${tmpDir.path}/vertigo_test.sqlite');
      final now = DateTime.now();
      final tomorrow =
          DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
      final tmrwKey = DateFormat('yyyy-MM-dd').format(tomorrow);

      // Session 1: open DB, generate a plan & mark auto_generated = true, then close DB
      await tester.runAsync(() async {
        final db1 = AppDatabase(NativeDatabase(dbFile));
        await seedStarterFoodsIfEmpty(db1);
        final repo1 = VertigoRepository(db1);
        final foods = await repo1.getAllFoods();
        await repo1.addPlannedMealItems(
          entryDate: tmrwKey,
          slot: 'Morning',
          items: [PendingFoodDraft.fromFood(foods.first, grams: 120)],
        );
        await repo1.setDayAutoGenerated(tmrwKey, true);
        expect((await repo1.getDayTarget(tmrwKey)).autoGenerated, isTrue);
        await db1.close();
      });

      // Session 2 (simulated app restart): reopen a fresh AppDatabase on the same file
      final db2 = AppDatabase(NativeDatabase(dbFile));
      addTearDown(() async => tester.runAsync(db2.close));
      final repo2 = VertigoRepository(db2);

      final persisted = await tester.runAsync(() => repo2.getDayTarget(tmrwKey));
      expect(persisted!.autoGenerated, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: SingleChildScrollView(
              child: DayPlanCard(
                repo: repo2,
                date: tomorrow,
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      expect(find.text('Plan already generated'), findsOneWidget);
      expect(find.text('Generate again'), findsOneWidget);
      expect(find.text('Auto Day'), findsNothing);

      // Delete the only planned item -> plan is now completely empty -> auto_generated resets!
      await tester.runAsync(() async {
        final planned = await repo2.getPlannedEntriesForDate(tmrwKey);
        for (final p in planned) {
          for (final it in p.items) {
            await repo2.deletePlannedItem(it.id);
          }
        }
        final afterEmpty = await repo2.getDayTarget(tmrwKey);
        expect(afterEmpty.autoGenerated, isFalse);
      });
    });

    testWidgets(
        'Generate again asks first, replaces only unchecked items while keeping checked ones, and opens Today panel once',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      final repo = VertigoRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        await repo.addPlannedMealItems(
          entryDate: todayKey,
          slot: 'Morning',
          items: const [
            PendingFoodDraft(
              name: 'Keep Checked Oats',
              grams: 100,
              kcal: 210,
              carbs: 32,
              protein: 9,
              fat: 4,
            ),
            PendingFoodDraft(
              name: 'Drop Unchecked Pastry',
              grams: 80,
              kcal: 320,
              carbs: 40,
              protein: 5,
              fat: 15,
            ),
          ],
        );
        final planned = await repo.getPlannedEntriesForDate(todayKey);
        final oats = planned.single.items
            .firstWhere((i) => i.name == 'Keep Checked Oats');
        await repo.togglePlannedMealItemCompleted(item: oats, completed: true);

        await repo.addPlannedExercises(
          entryDate: todayKey,
          items: const [
            ParsedExerciseItem(
              exerciseName: 'Keep Checked Swim',
              category: 'cardio',
              durationMinutes: 25,
              metValue: 8.0,
              estimatedKcal: 230,
            ),
            ParsedExerciseItem(
              exerciseName: 'Drop Unchecked Walk',
              category: 'cardio',
              durationMinutes: 15,
              metValue: 3.5,
              estimatedKcal: 65,
            ),
          ],
        );
        final exs = await repo.getPlannedExercisesForDate(todayKey);
        await repo.togglePlannedExerciseCompleted(
          exs.firstWhere((e) => e.exerciseName == 'Keep Checked Swim').id,
          true,
        );
        await repo.setDayAutoGenerated(todayKey, true);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('regen_today_diary'),
              db: db,
              initialDate: today,
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // Open Today slide-in panel -> shows "Plan already generated" + "Generate again"
      await tester.tap(find.byKey(const ValueKey('today_plan_pen_tab')));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      expect(find.text('Plan already generated'), findsOneWidget);
      expect(find.text('Generate again'), findsOneWidget);

      // Tap "Generate again" -> confirmation dialog appears; Cancel does nothing
      await tester.tap(find.text('Generate again'));
      await tester.pumpAndSettle();
      expect(find.text('Generate plan again?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Drop Unchecked Pastry'), findsOneWidget);

      // Tap "Generate again" again -> Confirm -> Generate Day Plan
      await tester.tap(find.text('Generate again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate again').last);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Generate Day Plan'));
      await tester.tap(find.text('Generate Day Plan'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      // Only 1 Today panel is open (never 2!)
      expect(find.byKey(const ValueKey('today_plan_panel_card')), findsOneWidget);

      // Verify in DB: checked meal & checked exercise are KEPT, unchecked ones were REPLACED
      await tester.runAsync(() async {
        final planned = await repo.getPlannedEntriesForDate(todayKey);
        final allMealNames = planned
            .expand((e) => e.items)
            .map((i) => i.name)
            .toList();
        expect(allMealNames, contains('Keep Checked Oats'));
        expect(allMealNames, isNot(contains('Drop Unchecked Pastry')));

        final exs = await repo.getPlannedExercisesForDate(todayKey);
        final exNames = exs.map((e) => e.exerciseName).toList();
        expect(exNames, contains('Keep Checked Swim'));
        expect(exNames, isNot(contains('Drop Unchecked Walk')));
        expect((await repo.getDayTarget(todayKey)).autoGenerated, isTrue);
      });
    });

    test(
        'FoodInputParser preserves product names with numbers ("teh 2 in 1", "7up") and strict matching rejects extra variant words',
        () {
      final teh = FoodInputParser.parse('teh 2 in 1');
      expect(teh.single.query, 'teh 2 in 1');
      expect(teh.single.quantity, isNull);
      expect(teh.single.grams, isNull);

      final tehPack = FoodInputParser.parse('teh 2 in 1 1 bungkus');
      expect(tehPack.single.query, 'teh 2 in 1');
      expect(tehPack.single.quantity, 1.0);
      expect(tehPack.single.unit, 'bungkus');

      final sevenUp = FoodInputParser.parse('7up');
      expect(sevenUp.single.query, '7up');
      expect(sevenUp.single.quantity, isNull);

      final sevenUpBottle = FoodInputParser.parse('7up 1 botol');
      expect(sevenUpBottle.single.query, '7up');
      expect(sevenUpBottle.single.quantity, 1.0);
      expect(sevenUpBottle.single.unit, 'botol');

      final indomie = FoodInputParser.parse('indomie goreng 1 bungkus');
      expect(indomie.single.query, 'indomie goreng');
      expect(indomie.single.quantity, 1.0);
      expect(indomie.single.unit, 'bungkus');

      // Strict strong match rules
      expect(
        FoodLookupService.isStrongSavedMatch(
          'indomie goreng',
          'Indomie Goreng Rendang',
        ),
        isFalse,
      );
      expect(
        FoodLookupService.isStrongSavedMatch(
          'indomie goreng',
          'Indomie Goreng!',
        ),
        isTrue,
      );
      expect(
        FoodLookupService.isStrongSavedMatch(
          'nasi putih',
          'Nasi putih',
        ),
        isTrue,
      );
      expect(
        FoodLookupService.isStrongSavedMatch(
          'nasi',
          'Nasi putih',
          aliases: const ['nasi'],
        ),
        isTrue,
      );
    });

    testWidgets(
        'indomie goreng 1 bungkus: weak match not auto-picked, cancel keeps text, AI button skips saved foods with pack size, and Search instead replaces only that item',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      final repo = VertigoRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      late int rendangFoodId;
      await tester.runAsync(() async {
        await seedStarterFoodsIfEmpty(db);
        rendangFoodId = await db.into(db.foods).insert(
              FoodsCompanion.insert(
                name: 'Indomie Goreng Rendang',
                kcalPer100g: const Value(460),
                carbsPer100g: const Value(62),
                proteinPer100g: const Value(9),
                fatPer100g: const Value(19),
                isSavedToLibrary: const Value(true),
              ),
            );
        await db.into(db.foodPortions).insert(
              FoodPortionsCompanion.insert(
                foodId: rendangFoodId,
                label: '1 bungkus',
                grams: 91,
                isDefault: const Value(true),
              ),
            );
        await db.syncFoodFts(rendangFoodId);
      });

      var aiCalls = 0;
      final fakeLookup = _ControllableLookupService(
        onOffLookup: (_) async => const [],
        onAiLookup: (q) async {
          aiCalls++;
          if (aiCalls == 1) {
            return const RemoteFoodResult(
              name: 'Indomie Mi Goreng Original',
              source: 'gemini',
              isAiEstimate: true,
              kcalPer100g: 470,
              carbsPer100g: 64,
              proteinPer100g: 9.5,
              fatPer100g: 19.5,
              defaultPortionLabel: '1 bungkus',
              defaultPortionGrams: 85,
            );
          }
          return const RemoteFoodResult(
            name: 'Indomie Goreng',
            source: 'gemini',
            isAiEstimate: true,
            kcalPer100g: 450,
            carbsPer100g: 61,
            proteinPer100g: 9,
            fatPer100g: 18,
            defaultPortionLabel: '1 bungkus',
            defaultPortionGrams: 80,
          );
        },
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.4),
          ),
          child: MaterialApp(
            theme: buildRemahTheme(),
            home: Scaffold(
              backgroundColor: RemahColors.bg,
              body: DiaryScreen(
                key: const ValueKey('indomie_search_diary'),
                db: db,
                initialDate: today,
                lookupService: fakeLookup,
                loadAiConfig: () async => const AiConfig(
                  apiKey: 'AIzaFakeTestKey',
                  provider: AiProviderKind.gemini,
                  selectedModel: 'gemini-3.5-flash-lite',
                ),
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // Fits 320x640 at 1.4x font with zero overflow; no AI shortcut button
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('diary_ai_send_btn')), findsNothing);

      // Switch to normal viewport for comfortable bottom sheet interaction
      tester.view.physicalSize = const Size(412, 917);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('indomie_search_diary_normal'),
              db: db,
              initialDate: today,
              lookupService: fakeLookup,
              loadAiConfig: () async => const AiConfig(
                apiKey: 'AIzaFakeTestKey',
                provider: AiProviderKind.gemini,
                selectedModel: 'gemini-3.5-flash-lite',
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // Type "indomie goreng 1 bungkus" -> suggestions show weak match + Search instead
      await tester.enterText(find.byType(TextField), 'indomie goreng 1 bungkus');
      await tester.pump(const Duration(milliseconds: 180));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.text('Indomie Goreng Rendang'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('suggestion_search_instead_row')),
        findsOneWidget,
      );

      // Tap Send -> must NOT auto-pick "Indomie Goreng Rendang"; shows choice sheet
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const ValueKey('choice_search_instead_btn')),
        findsOneWidget,
      );

      // Cancel choice sheet -> logs nothing and keeps typed text!
      Navigator.of(tester.element(find.text('Closest saved foods'))).pop();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'indomie goreng 1 bungkus',
      );
      expect(await tester.runAsync(() => repo.getEntriesForDate(todayKey)), isEmpty);

      // Tap "Search 'indomie goreng' instead" in suggestions -> skips saved foods,
      // calls AI, opens Review with pack size 85g & AI estimate
      await tester
          .tap(find.byKey(const ValueKey('suggestion_search_instead_row')));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiCalls, 1);
      expect(find.text('AI estimate'), findsOneWidget);
      expect(find.text('85'), findsAtLeastNWidgets(1));

      await tester.ensureVisible(find.text('Confirm & add to Diary'));
      await tester.tap(find.text('Confirm & add to Diary'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      // Logged result differs from "indomie goreng" -> shows per-item Search instead button!
      final loggedAfterAi =
          await tester.runAsync(() => repo.getEntriesForDate(todayKey));
      expect(loggedAfterAi!.single.items.single.name, 'Indomie Mi Goreng Original');
      expect(loggedAfterAi.single.items.single.grams, closeTo(85.0, 0.1));
      final itemId = loggedAfterAi.single.items.single.id;
      final searchInsteadBtn = find.byKey(ValueKey('search_instead_item_$itemId'));
      expect(searchInsteadBtn, findsOneWidget);

      // Tap "Search 'indomie goreng' instead" on the logged card -> replaces ONLY this item
      await tester.ensureVisible(searchInsteadBtn);
      await tester.tap(searchInsteadBtn);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(aiCalls, 2);
      expect(find.text('80'), findsAtLeastNWidgets(1)); // new result's pack size (80g)!
      await tester.ensureVisible(find.text('Confirm & add to Diary'));
      await tester.tap(find.text('Confirm & add to Diary'));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      // Replaced item is now "Indomie Goreng" (80g), button is gone, old saved food untouched!
      final afterReplace =
          await tester.runAsync(() => repo.getEntriesForDate(todayKey));
      expect(afterReplace!.single.items.single.name, 'Indomie Goreng');
      expect(afterReplace.single.items.single.grams, closeTo(80.0, 0.1));
      expect(find.byKey(ValueKey('search_instead_item_$itemId')), findsNothing);

      final rendangRow = await tester.runAsync(
        () => (db.select(db.foods)..where((t) => t.id.equals(rendangFoodId)))
            .getSingle(),
      );
      expect(rendangRow!.name, 'Indomie Goreng Rendang');
      expect(rendangRow.kcalPer100g, 460);
    });

    testWidgets(
        'Exact saved match auto-logs without AI or choice sheet, and missing API key keeps text with Retry',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      final repo = VertigoRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final todayKey = DateFormat('yyyy-MM-dd').format(today);

      await tester.runAsync(() => seedStarterFoodsIfEmpty(db));

      var aiCalls = 0;
      final fakeLookup = _ControllableLookupService(
        onOffLookup: (_) async => const [],
        onAiLookup: (_) async {
          aiCalls++;
          throw const FoodLookupException(
            LookupFailureKind.offline,
            'Offline',
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildRemahTheme(),
          home: Scaffold(
            backgroundColor: RemahColors.bg,
            body: DiaryScreen(
              key: const ValueKey('exact_match_diary'),
              db: db,
              initialDate: today,
              lookupService: fakeLookup,
              loadAiConfig: () async => const AiConfig(
                apiKey: '',
                provider: AiProviderKind.gemini,
                selectedModel: 'gemini-3.5-flash-lite',
              ),
            ),
          ),
        ),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 140)));
      await tester.pumpAndSettle();

      // 1. Exact saved match: "nasi putih 150g" -> auto-logs immediately, 0 AI calls, no Search instead button
      await tester.enterText(find.byType(TextField), 'nasi putih 150g');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      expect(aiCalls, 0);
      final entries = await tester.runAsync(() => repo.getEntriesForDate(todayKey));
      expect(entries!.single.items.single.name, 'Nasi putih');
      expect(entries.single.items.single.grams, closeTo(150.0, 0.1));
      expect(
        find.byKey(ValueKey('search_instead_item_${entries.single.items.single.id}')),
        findsNothing,
      );

      // 2. No API key on unknown food -> dismiss Unknown sheet -> keeps typed text and shows Retry banner
      await tester.enterText(find.byType(TextField), 'soto banjar 1 mangkuk');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Dismiss unknown food sheet (Keep text / Cancel)
      Navigator.of(tester.element(find.textContaining('soto banjar').last)).pop();
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'soto banjar 1 mangkuk',
      );
      expect(find.byKey(const ValueKey('status_banner_retry_btn')), findsOneWidget);
    });

    testWidgets(
        'Dark mode toggle switches theme dynamically and white Quick Workout tab sits above gold Plan tab',
        (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async => AppThemeController.instance.setDark(false));

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async => tester.runAsync(db.close));
      await tester.runAsync(() => seedStarterFoodsIfEmpty(db));

      await tester.pumpWidget(
        RemahApp(db: db, skipOnboardingForTest: true),
      );
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 160)));
      await tester.pumpAndSettle();

      // Starts in light mode
      expect(AppThemeController.instance.isDark, isFalse);
      expect(RemahColors.bg, RemahColors.lightBg);

      // White Quick Workout tab sits directly above gold Plan pen tab on right edge
      final workoutTab = find.byKey(const ValueKey('diary_quick_workout_tab'));
      final planTab = find.byKey(const ValueKey('today_plan_pen_tab'));
      expect(workoutTab, findsOneWidget);
      expect(planTab, findsOneWidget);
      final workoutRect = tester.getRect(workoutTab);
      final planRect = tester.getRect(planTab);
      expect(workoutRect.bottom, lessThanOrEqualTo(planRect.top));
      expect(workoutRect.right, closeTo(planRect.right, 1.0));

      // Tap Dark Mode toggle in top right -> switches dynamically to dark olive palette
      final darkToggle = find.byKey(const ValueKey('diary_dark_mode_toggle'));
      expect(darkToggle, findsOneWidget);
      await tester.tap(darkToggle);
      await tester.pumpAndSettle();

      expect(AppThemeController.instance.isDark, isTrue);
      expect(RemahColors.bg, RemahColors.darkBg);
      expect(RemahColors.surface, RemahColors.darkSurface);

      // Toggle back to light mode
      await tester.tap(darkToggle);
      await tester.pumpAndSettle();
      expect(AppThemeController.instance.isDark, isFalse);
      expect(RemahColors.bg, RemahColors.lightBg);
    });
  });
}

class _ControllableLookupService extends FoodLookupService {
  _ControllableLookupService({
    this.onOffLookup,
    this.onAiLookup,
  });

  final Future<List<RemoteFoodResult>> Function(String query)? onOffLookup;
  final Future<RemoteFoodResult> Function(String query)? onAiLookup;

  @override
  Future<List<RemoteFoodResult>> searchOpenFoodFactsCandidates(
    String query,
  ) async {
    if (onOffLookup != null) return onOffLookup!(query);
    return const [];
  }

  @override
  Future<RemoteFoodResult> lookupWithAi({
    required String query,
    required AiConfig config,
    void Function(String message)? onStatus,
    bool Function()? isCancelled,
    int maxHighDemandRetries = 6,
  }) async {
    if (onAiLookup != null) return onAiLookup!(query);
    throw const FoodLookupException(LookupFailureKind.notFound, 'Not mocked');
  }
}
