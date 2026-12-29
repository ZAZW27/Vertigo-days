import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:remah/core/services/ai_provider_config.dart';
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
        MealSlot.morning => 0.30,
        MealSlot.noon => 0.40,
        MealSlot.night => 0.30,
      };
}

class RecommendedSplit {
  const RecommendedSplit({
    required this.recommended,
    required this.others,
  });

  final List<Food> recommended;
  final List<Food> others;
}

/// Offline-first meal recommender & portion calculator, with optional AI generation.
abstract final class MealPlanEngine {
  static const List<String> _morningKeywords = [
    'oat',
    'yogurt',
    'yoghurt',
    'granola',
    'telur',
    'egg',
    'roti',
    'bread',
    'toast',
    'sandwich',
    'susu',
    'milk',
    'kopi',
    'coffee',
    'pisang',
    'banana',
    'buah',
    'berry',
    'blueberr',
    'apple',
    'apel',
    'madu',
    'honey',
    'bubur',
    'porridge',
    'cereal',
    'pancake',
    'keju',
    'cheese',
    'kedelai',
    'soy',
  ];

  static const List<String> _noonKeywords = [
    'nasi',
    'rice',
    'ayam',
    'chicken',
    'tempe',
    'tahu',
    'tofu',
    'ikan',
    'fish',
    'daging',
    'beef',
    'sapi',
    'soto',
    'bakso',
    'mie',
    'mi ',
    'noodle',
    'rendang',
    'gado',
    'pecel',
    'sayur',
    'sate',
    'sosis',
    'sausage',
    'udang',
    'shrimp',
    'salmon',
    'tuna',
    'pasta',
    'kentang',
    'potato',
  ];

  static const List<String> _nightKeywords = [
    'ayam',
    'chicken',
    'ikan',
    'fish',
    'tempe',
    'tahu',
    'tofu',
    'telur',
    'egg',
    'soto',
    'sup',
    'soup',
    'sayur',
    'salad',
    'brokoli',
    'bayam',
    'nasi',
    'rice',
    'daging',
    'beef',
    'salmon',
    'tuna',
    'udang',
    'susu',
    'milk',
    'yogurt',
  ];

  static List<String> _keywordsFor(MealSlot slot) => switch (slot) {
        MealSlot.morning => _morningKeywords,
        MealSlot.noon => _noonKeywords,
        MealSlot.night => _nightKeywords,
      };

  static bool matchesSlot(Food food, MealSlot slot) {
    final lower = food.name.toLowerCase();
    for (final kw in _keywordsFor(slot)) {
      if (lower.contains(kw)) return true;
    }
    return false;
  }

  /// Splits [allFoods] into `recommended` (for [slot], ranked by favorites &
  /// frequent logs) and `others` (retaining every remaining food).
  static RecommendedSplit splitBySlot({
    required List<Food> allFoods,
    required MealSlot slot,
    required Set<int> favoriteFoodIds,
    required Map<int, int> logCounts,
  }) {
    final rec = <Food>[];
    final others = <Food>[];

    for (final f in allFoods) {
      if (matchesSlot(f, slot)) {
        rec.add(f);
      } else {
        others.add(f);
      }
    }

    int score(Food f) {
      var s = 0;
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

    // If a user's library has no keyword matches for this slot, promote their
    // top 3 favorites/most-logged foods so Recommended is never empty.
    if (rec.isEmpty && others.isNotEmpty) {
      final take = others.length < 3 ? others.length : 3;
      rec.addAll(others.sublist(0, take));
      others.removeRange(0, take);
    }

    return RecommendedSplit(recommended: rec, others: others);
  }

  /// Computes an adequate gram portion for [food] to hit ~[targetKcal] cleanly.
  static double adequateGramsForTarget(Food food, {required double targetKcal}) {
    final kcal100 = food.kcalPer100g;
    if (kcal100 == null || kcal100 <= 10) return 100.0;
    final raw = (targetKcal / kcal100) * 100.0;
    final clamped = raw.clamp(30.0, 400.0);
    return (clamped / 10.0).round() * 10.0;
  }

  /// 100% offline auto-generator: picks 2–3 foods suited for [slot] from the
  /// user's library and scales their grams to match [dailyCalorieGoal].
  static List<PendingFoodDraft> autoGenerateSlotOffline({
    required MealSlot slot,
    required List<Food> allFoods,
    required Set<int> favoriteFoodIds,
    required Map<int, int> logCounts,
    required int dailyCalorieGoal,
  }) {
    final split = splitBySlot(
      allFoods: allFoods,
      slot: slot,
      favoriteFoodIds: favoriteFoodIds,
      logCounts: logCounts,
    );
    final pool = [
      ...split.recommended.where((f) => (f.kcalPer100g ?? 0) > 10),
      ...split.others.where((f) => (f.kcalPer100g ?? 0) > 10),
    ];
    if (pool.isEmpty) return [];

    final slotTargetKcal = (dailyCalorieGoal * slot.calorieShare).clamp(250.0, 1200.0);
    final chosen = pool.take(pool.length >= 2 ? 2 : 1).toList();
    final shares = chosen.length == 2 ? [0.6, 0.4] : [1.0];

    final drafts = <PendingFoodDraft>[];
    for (var i = 0; i < chosen.length; i++) {
      final food = chosen[i];
      final grams = adequateGramsForTarget(
        food,
        targetKcal: slotTargetKcal * shares[i],
      );
      drafts.add(PendingFoodDraft.fromFood(food, grams: grams));
    }
    return drafts;
  }

  /// Optional AI meal suggestion using the user's own saved foods + goals.
  static Future<List<PendingFoodDraft>> autoGenerateSlotWithAi({
    required MealSlot slot,
    required List<Food> allFoods,
    required int dailyCalorieGoal,
    required AiConfig config,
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
    final foodList = allFoods
        .take(35)
        .map((f) => '${f.name} (${f.kcalPer100g?.round() ?? 150} kcal/100g)')
        .join(', ');

    final prompt =
        'Suggest a balanced ${slot.mealType} (${slot.label}) meal targeting ~$slotTargetKcal kcal. '
        'Prefer picking 2-3 items from this user\'s known foods when possible: [$foodList]. '
        'Return ONLY valid JSON: {"items":[{"name":"string","grams":number,"kcal_per_100g":number,"carbs_per_100g":number,"protein_per_100g":number,"fat_per_100g":number}]}';

    final client = http.Client();
    try {
      http.Response response;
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
                  'temperature': 0.4,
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
                'temperature': 0.4,
                'messages': [
                  {'role': 'user', 'content': prompt},
                ],
              }),
            )
            .timeout(const Duration(seconds: 20));
      }

      if (response.statusCode != 200) {
        throw FoodLookupException(
          LookupFailureKind.invalidResponse,
          '${config.providerDisplayName} returned HTTP ${response.statusCode}.',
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
            .clamp(20.0, 1000.0);
        final matched = foodByLower[name.toLowerCase()];
        if (matched != null) {
          drafts.add(PendingFoodDraft.fromFood(matched, grams: grams));
        } else {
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
}
