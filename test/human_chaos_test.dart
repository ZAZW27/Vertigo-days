import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/body_metrics.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/services/food_input_parser.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/db/starter_foods_seed.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/main.dart';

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
  });
}
