import 'dart:convert';

import 'package:drift/native.dart';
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

void main() {
  test('FoodInputParser splits Indonesian & English items and amounts', () {
    final items = FoodInputParser.parse(
      'yogurt 150g, 2 butir telur rebus dan 1 sdm madu',
    );
    expect(items.length, 3);
    expect(items[0].query, 'yogurt');
    expect(items[0].grams, 150);
    expect(items[1].query, 'telur rebus');
    expect(items[1].quantity, 2);
    expect(items[1].unit, 'butir');
    expect(items[2].query, 'madu');
    expect(items[2].quantity, 1);
    expect(items[2].unit, 'sdm');

    // Indonesian conversational phrasing + fractions ("seperempat ... 1 liter" -> 250g)
    final milk = FoodInputParser.parse(
      'kayaknya aku baru aja minum seperempat susu ultramilk coklat 1 liter deh',
    );
    expect(milk.length, 1);
    expect(milk.first.query, 'susu ultramilk coklat');
    expect(milk.first.grams, 250);

    // Other fraction forms
    final halfRice = FoodInputParser.parse('setengah piring nasi putih');
    expect(halfRice.first.query, 'nasi putih');
    expect(halfRice.first.quantity, 0.5);
    expect(halfRice.first.unit, 'piring');

    final quarterLiter = FoodInputParser.parse('1/4 liter susu');
    expect(quarterLiter.first.query, 'susu');
    expect(quarterLiter.first.grams, 250);

    final halfCoke = FoodInputParser.parse('i just drank half of a 500ml coke');
    expect(halfCoke.first.query, 'coke');
    expect(halfCoke.first.grams, 250);

    // Bare trailing count ("susu kedelai dan sosis so nice 10")
    final sosis = FoodInputParser.parse('susu kedelai dan sosis so nice 10');
    expect(sosis.length, 2);
    expect(sosis[0].query, 'susu kedelai');
    expect(sosis[1].query, 'sosis so nice');
    expect(sosis[1].quantity, 10);
  });

  test('FTS5 autocomplete, vague variants, and snapshot-safe diary logging',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedStarterFoodsIfEmpty(db);
    final repo = VertigoRepository(db);

    // Offline FTS5 prefix search (including FTS5 reserved operators safely)
    final matches = await repo.searchFoods('nasi gor');
    expect(matches.length, greaterThanOrEqualTo(3));
    expect(() => repo.searchFoods('bread OR rice'), returnsNormally);
    expect(() => repo.searchFoods('NOT milk AND NEAR'), returnsNormally);
    await repo.searchFoods('bread OR rice');
    await repo.searchFoods('NOT milk AND NEAR');

    // Vague food detection
    final variants = await repo.findVariantsForVagueQuery('nasi goreng');
    expect(variants.length, greaterThanOrEqualTo(3));

    // Log a food entry, then delete the food from library -> diary snapshot stays intact
    final tempe = (await repo.searchFoods('tempe')).first;
    final entryId = await repo.createFoodEntry(
      entryDate: '2026-12-29',
      rawText: '100g tempe',
      items: [PendingFoodDraft.fromFood(tempe, grams: 100)],
    );

    await repo.deleteFood(tempe.id);
    final entries = await repo.getEntriesForDate('2026-12-29');
    expect(entries.length, 1);
    expect(entries.first.entry.id, entryId);
    expect(entries.first.items.first.name, tempe.name);
    expect(entries.first.totalKcal.round(), 225);

    // Edit grams -> totals scale proportionally
    await repo.updateEntryItemGrams(entries.first.items.first, 200);
    final updated = await repo.getEntriesForDate('2026-12-29');
    expect(updated.first.totalKcal.round(), 450);

    // Delete entry
    await repo.deleteEntry(entryId);
    expect(await repo.getEntriesForDate('2026-12-29'), isEmpty);
  });

  test('Gemini structured JSON parser validates ranges and preserves nulls', () {
    final body = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'name': 'Soto ayam',
                  'kcal_per_100g': 95,
                  'carbs_per_100g': 6.5,
                  'protein_per_100g': 8.2,
                  'fat_per_100g': 3.5,
                  'fiber_per_100g': null,
                  'sugar_per_100g': 9999, // out of sensible range -> null
                  'benefit_note': 'Warm, protein-rich broth.',
                  'default_portion_label': '1 mangkuk',
                  'default_portion_grams': 300,
                }),
              },
            ],
          },
        },
      ],
    });

    final result = FoodLookupService.parseGeminiNutritionResponse(
      body,
      fallbackName: 'soto',
    );
    expect(result.name, 'Soto ayam');
    expect(result.isAiEstimate, isTrue);
    expect(result.kcalPer100g, 95);
    expect(result.fiberPer100g, isNull);
    expect(result.sugarPer100g, isNull);
    expect(result.defaultPortionGrams, 300);

    // Strict Open Food Facts matching & AQ/AIza endpoint routing
    expect(
      FoodLookupService.matchesProductName('ikan bilis', 'Perencah Ikan Bakar'),
      isFalse,
    );
    expect(
      FoodLookupService.matchesProductName('oreo', 'OREO ORIGINAL'),
      isTrue,
    );
    expect(
      FoodLookupService.buildGeminiUri(
        model: 'gemini-2.5-flash',
      ).host,
      'generativelanguage.googleapis.com',
    );
    expect(
      FoodLookupService.buildGeminiUri(
        model: 'gemini-2.5-flash',
        vertexExpress: true,
      ).host,
      'aiplatform.googleapis.com',
    );

    // Provider auto-detection, model filtering, and (+ camera) tagging
    expect(AiConfig.detectProvider('AQ.Abc123'), AiProviderKind.gemini);
    expect(AiConfig.detectProvider('AIzaSy123'), AiProviderKind.gemini);
    expect(AiConfig.detectProvider('sk-ant-api03-123'), AiProviderKind.anthropic);
    expect(AiConfig.detectProvider('gsk_abc123'), AiProviderKind.groq);
    expect(AiConfig.detectProvider('sk-or-v1-abc'), AiProviderKind.openrouter);
    expect(AiConfig.detectProvider('xai-abc123'), AiProviderKind.xai);
    expect(AiConfig.detectProvider('sk-proj-abc'), AiProviderKind.openai);
    expect(AiConfig.detectProvider('custom-host-key'), AiProviderKind.custom);

    // Base URL HTTPS enforcement (blocks cleartext HTTP for remote hosts)
    expect(AiConfig.isSafeBaseUrl('https://api.example.com/v1'), isTrue);
    expect(AiConfig.isSafeBaseUrl('http://localhost:11434/v1'), isTrue);
    expect(AiConfig.isSafeBaseUrl('http://127.0.0.1:8080/v1'), isTrue);
    expect(AiConfig.isSafeBaseUrl('http://evil.example.com/v1'), isFalse);

    expect(FoodLookupService.isUsableChatModelId('gemini-3.5-flash-lite'), isTrue);
    expect(FoodLookupService.isUsableChatModelId('gemini-2.5-flash-preview-tts'), isFalse);
    expect(FoodLookupService.isUsableChatModelId('deepseek-r1'), isFalse);
    expect(FoodLookupService.isUsableChatModelId('o3-mini'), isFalse);

    expect(
      const AiModelInfo(id: 'gemini-3.5-flash-lite', supportsCamera: true)
          .displayName,
      'gemini-3.5-flash-lite (+ camera)',
    );
    expect(
      const AiModelInfo(id: 'llama-3.3-70b-versatile', supportsCamera: false)
          .displayName,
      'llama-3.3-70b-versatile',
    );
  });

  test('Pending lookup items are excluded from totals until resolved',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = VertigoRepository(db);

    await repo.createFoodEntry(
      entryDate: '2026-12-29',
      rawText: 'rendang padang',
      items: const [
        PendingFoodDraft(
          name: 'rendang padang',
          grams: 100,
          itemStatus: 'pending',
        ),
      ],
    );

    final before = await repo.getEntriesForDate('2026-12-29');
    expect(before.first.entry.status, 'pending');
    expect(before.first.totalKcal, 0);

    await repo.resolvePendingEntryItem(
      pendingItem: before.first.items.first,
      resolved: const PendingFoodDraft(
        name: 'Rendang sapi',
        grams: 100,
        kcal: 193,
        protein: 22.6,
        carbs: 7.8,
        fat: 7.9,
        source: 'gemini',
        isAiEstimate: true,
      ),
    );

    final after = await repo.getEntriesForDate('2026-12-29');
    expect(after.first.entry.status, 'ready');
    expect(after.first.totalKcal, 193);
  });

  test('ExerciseParser handles cardio and strength (MET * kg * hours)', () {
    expect(
      ExerciseParser.looksLikeExercise('30 mins running and 15 mins stretching'),
      isTrue,
    );
    final cardio = ExerciseParser.parse(
      '30 mins running and 15 mins stretching',
      bodyWeightKg: 70,
    );
    expect(cardio.length, 2);
    expect(cardio[0].durationMinutes, 30);
    expect(cardio[0].estimatedKcal.round(), (9.8 * 70 * 0.5).round());
    expect(cardio[1].durationMinutes, 15);

    expect(ExerciseParser.looksLikeExercise('curls 6 kg 12x3'), isTrue);
    final strength =
        ExerciseParser.parse('curls 6 kg 12x3', bodyWeightKg: 70);
    expect(strength.length, 1);
    expect(strength.first.category, 'strength');
    expect(strength.first.weightKg, 6);
    expect(strength.first.reps, 12);
    expect(strength.first.sets, 3);
    expect(strength.first.estimatedKcal, greaterThan(0));

    // Distance cardio + shared sets×reps across comma-separated sibling exercises
    expect(ExerciseParser.looksLikeExercise('ran 5km'), isTrue);
    final mixed = ExerciseParser.parse(
      'ran 5km in the afternoon, another 20×10 push ups, pull ups, laterals',
      bodyWeightKg: 95,
    );
    expect(mixed.length, 4);
    expect(mixed[0].exerciseName, 'Running');
    expect(mixed[0].category, 'cardio');
    expect(mixed[0].durationMinutes, 30);
    expect(mixed[1].exerciseName, 'Push up');
    expect(mixed[1].reps, 20);
    expect(mixed[1].sets, 10);
    expect(mixed[2].exerciseName, 'Pull up');
    expect(mixed[2].reps, 20);
    expect(mixed[2].sets, 10);
    expect(mixed[3].exerciseName, 'Lateral raises');
    expect(mixed[3].reps, 20);
    expect(mixed[3].sets, 10);

    // Generic cardio + km distance -> exercise with clarification prompt
    expect(
      ExerciseParser.classifyIntent('I did cardio for 50km today'),
      ExerciseIntent.exercise,
    );
    final cardio50 = ExerciseParser.parse(
      'I did cardio for 50km today',
      bodyWeightKg: 95,
    );
    expect(cardio50.length, 1);
    expect(cardio50.first.distanceKm, 50);
    expect(cardio50.first.needsClarification, isTrue);
    expect(cardio50.first.estimatedKcal, greaterThan(1000));

    // Distance cycling ("cycling 35km") -> realistic speed-based duration & kcal
    expect(
      ExerciseParser.classifyIntent('cycling 35km'),
      ExerciseIntent.exercise,
    );
    final cycle35 = ExerciseParser.parse('cycling 35km', bodyWeightKg: 70);
    expect(cycle35.length, 1);
    expect(cycle35.first.exerciseName, 'Cycling');
    expect(cycle35.first.distanceKm, 35);
    expect(cycle35.first.speedKmh, 20.0);
    expect(cycle35.first.durationMinutes, closeTo(105.0, 0.1)); // 35 / 20 * 60
    expect(cycle35.first.needsClarification, isFalse);
    expect(cycle35.first.estimatedKcal, (7.5 * 70 * (35 / 20)).roundToDouble());

    // Editable speed recalculation (e.g. faster cycling at 25 km/h)
    final fasterCycle = ExerciseParser.buildDistanceItem(
      activityName: 'Cycling',
      distanceKm: 35,
      speedKmh: 25,
      bodyWeightKg: 70,
    );
    expect(fasterCycle.durationMinutes, closeTo(84.0, 0.1));
    expect(fasterCycle.estimatedKcal, (7.5 * 70 * (35 / 25)).roundToDouble());

    // Indonesian & English natural exercise sentences return clean canonical names
    // without leftover filler words, while keeping unknown exercise names minus filler.
    final idSentence = ExerciseParser.parse(
      'aku lari sebanyak 10 km hari ini, dan melakukan sit up sebanyak 12x4, serta push ups sebanyak 16x5',
      bodyWeightKg: 70,
    );
    expect(idSentence.length, 3);
    expect(idSentence[0].exerciseName, 'Running');
    expect(idSentence[0].distanceKm, 10);
    expect(idSentence[1].exerciseName, 'Sit up');
    expect(idSentence[1].reps, 12);
    expect(idSentence[1].sets, 4);
    expect(idSentence[2].exerciseName, 'Push up');
    expect(idSentence[2].reps, 16);
    expect(idSentence[2].sets, 5);

    final enSentence = ExerciseParser.parse(
      'I did running 10 km today, then also did sit ups 12x4 and push ups 16x5',
      bodyWeightKg: 70,
    );
    expect(enSentence.length, 3);
    expect(enSentence[0].exerciseName, 'Running');
    expect(enSentence[1].exerciseName, 'Sit up');
    expect(enSentence[2].exerciseName, 'Push up');

    final unknownEx = ExerciseParser.parse(
      'aku melakukan kettlebell swing sebanyak 15x3 hari ini',
      bodyWeightKg: 70,
    );
    expect(unknownEx.length, 1);
    expect(unknownEx.first.exerciseName, 'Kettlebell swing');

    // Food names with exercise words are NOT forced into exercise
    expect(
      ExerciseParser.classifyIntent('pre-workout drink'),
      ExerciseIntent.food,
    );
    expect(
      ExerciseParser.classifyIntent('isotonic for running'),
      ExerciseIntent.ambiguous,
    );
    expect(
      ExerciseParser.classifyIntent('nasi goreng 200g'),
      ExerciseIntent.food,
    );
  });

  test('Weight CRUD and Water add/undo persist in SQLite', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = VertigoRepository(db);

    final id = await repo.addWeight(68.4);
    expect((await repo.getLatestWeight())?.weightKg, 68.4);
    await repo.deleteWeight(id);
    expect(await repo.getWeights(), isEmpty);

    await repo.addWaterGlass('2026-12-29');
    await repo.addWaterGlass('2026-12-29');
    expect(await repo.getWaterGlassesForDate('2026-12-29'), 2);
    await repo.undoLastWaterGlass('2026-12-29');
    expect(await repo.getWaterGlassesForDate('2026-12-29'), 1);
  });

  test('BodyMetrics calculates Kemenkes BMI, US Navy BF%, BMI fallback, and stages',
      () {
    // Kemenkes BMI categories
    final bmi = BodyMetrics.calculateBmi(weightKg: 68.4, heightCm: 170)!;
    expect(bmi, closeTo(23.67, 0.05));
    expect(BodyMetrics.kemenkesCategory(bmi), 'Normal');
    expect(BodyMetrics.kemenkesCategory(16.5), 'Sangat kurus');
    expect(BodyMetrics.kemenkesCategory(18.0), 'Kurus');
    expect(BodyMetrics.kemenkesCategory(26.0), 'Gemuk');
    expect(BodyMetrics.kemenkesCategory(29.0), 'Obesitas');

    // US Navy male formula (85cm waist, 38cm neck, 175cm height -> ~16-17% ±3)
    final navy = BodyMetrics.usNavyMale(
      waistCm: 85,
      neckCm: 38,
      heightCm: 175,
    )!;
    expect(navy.fromMeasurements, isTrue);
    expect(navy.midpoint, closeTo(16.5, 1.5));
    expect(navy.high - navy.low, closeTo(6.0, 0.5));

    // Reject waist <= neck
    expect(
      BodyMetrics.usNavyMale(waistCm: 38, neckCm: 38, heightCm: 175),
      isNull,
    );

    // BMI + age fallback (±5 points)
    final fallback = BodyMetrics.fromBmiAndAge(bmi: 23.7, ageYears: 25)!;
    expect(fallback.fromMeasurements, isFalse);
    expect(fallback.high - fallback.low, closeTo(10.0, 0.5));

    // ACE stages covered by 18-26% -> stages 3 (18-24) and 4 (25-29)
    expect(BodyMetrics.stagesForRange(18, 26), [3, 4]);

    // Reverse stage -> estimated waist/neck round-trips back to the chosen stage
    final estStage4 = BodyMetrics.estimateMeasurementsForStage(
      stage: 4,
      heightCm: 175,
    );
    expect(estStage4.waistCm, greaterThan(estStage4.neckCm));
    final roundTrip = BodyMetrics.usNavyMale(
      waistCm: estStage4.waistCm,
      neckCm: estStage4.neckCm,
      heightCm: 175,
    )!;
    expect(roundTrip.midpoint, closeTo(27.0, 0.5));
    expect(BodyMetrics.stagesForRange(roundTrip.low, roundTrip.high), contains(4));
  });

  testWidgets('Vertigo shell renders all 5 tabs', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    await tester.runAsync(() async {
      await seedStarterFoodsIfEmpty(db);
      await db.getSettings();
    });

    await tester.pumpWidget(RemahApp(db: db, skipOnboardingForTest: true));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Foods'), findsOneWidget);
    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Calories'), findsOneWidget);

    // Scroll MID up on an empty day -> reaches Row mode without overflow
    await tester.drag(find.text('Calories'), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(find.text('Calories'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(db.close);
  });
}
