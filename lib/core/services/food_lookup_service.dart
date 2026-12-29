import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

enum LookupFailureKind {
  offline,
  missingApiKey,
  invalidApiKey,
  quotaExceeded,
  notFound,
  invalidResponse,
}

class FoodLookupException implements Exception {
  const FoodLookupException(this.kind, this.message);

  final LookupFailureKind kind;
  final String message;

  @override
  String toString() => message;
}

class RemoteFoodResult {
  const RemoteFoodResult({
    required this.name,
    required this.source,
    this.sourceId,
    this.isAiEstimate = false,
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
    this.defaultPortionLabel,
    this.defaultPortionGrams,
  });

  final String name;
  final String source; // 'open_food_facts' | 'gemini'
  final String? sourceId;
  final bool isAiEstimate;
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
  final String? defaultPortionLabel;
  final double? defaultPortionGrams;
}

/// Online food lookup service:
///   1. Open Food Facts (free, no API key required; strict token matching to avoid false hits)
///   2. Google Gemini fallback (auto-supports both AI Studio `AIza...` and Vertex Express `AQ....` keys)
class FoodLookupService {
  FoodLookupService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const List<String> _fallbackModels = [
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash',
    'gemini-3-flash-preview',
    'gemini-3.5-flash',
  ];

  Future<RemoteFoodResult> lookupOnline({
    required String query,
    required String? geminiApiKey,
    required String geminiModel,
  }) async {
    // 1. Try Open Food Facts first (free, zero AI tokens, strict name match)
    try {
      final off = await searchOpenFoodFacts(query);
      if (off != null) return off;
    } on FoodLookupException catch (e) {
      if (e.kind == LookupFailureKind.offline) rethrow;
    }

    // 2. Fall back to Gemini if API key is configured
    if (geminiApiKey == null || geminiApiKey.trim().isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'Not found in Open Food Facts, and no Gemini API key is set in Settings.',
      );
    }

    return lookupWithGemini(
      query: query,
      apiKey: geminiApiKey,
      model: geminiModel,
    );
  }

  /// Checks that every significant word in the user's query appears in the product name,
  /// preventing loose false matches like "ikan bilis" -> "Perencah Ikan Bakar".
  static bool matchesProductName(String query, String productName) {
    final normalizedName = productName.toLowerCase();
    final tokens = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();
    if (tokens.isEmpty) return false;
    return tokens.every(normalizedName.contains);
  }

  /// Checks if an Open Food Facts product name is an exact match for the query.
  static bool isExactProductMatch(String query, String productName) {
    final q = query.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final p = productName.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    return q == p;
  }

  /// Returns up to 5 matching Open Food Facts products (no AI tokens).
  Future<List<RemoteFoodResult>> searchOpenFoodFactsCandidates(
      String query) async {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query,
      'search_simple': '1',
      'action': 'process',
      'json': '1',
      'page_size': '10',
      'fields': 'code,product_name,nutriments,serving_size',
    });

    http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: {'User-Agent': 'VertigoAndroid/1.0 (personal calorie tracker)'},
      ).timeout(const Duration(seconds: 6));
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'You appear to be offline.',
      );
    } on TimeoutException {
      return [];
    }

    if (response.statusCode != 200) return [];

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return [];
    final products = decoded['products'];
    if (products is! List || products.isEmpty) return [];

    final results = <RemoteFoodResult>[];
    final seenNames = <String>{};

    for (final raw in products) {
      if (raw is! Map) continue;
      final name = (raw['product_name'] ?? '').toString().trim();
      final nutriments = raw['nutriments'];
      if (name.isEmpty || nutriments is! Map) continue;
      if (!matchesProductName(query, name)) continue;
      final lowerName = name.toLowerCase();
      if (seenNames.contains(lowerName)) continue;

      final kcal = _numOrNull(nutriments['energy-kcal_100g']);
      final carbs = _numOrNull(nutriments['carbohydrates_100g']);
      final protein = _numOrNull(nutriments['proteins_100g']);
      final fat = _numOrNull(nutriments['fat_100g']);
      if (kcal == null && carbs == null && protein == null && fat == null) {
        continue;
      }

      seenNames.add(lowerName);
      final sodiumG = _numOrNull(nutriments['sodium_100g']);
      results.add(
        RemoteFoodResult(
          name: name,
          source: 'open_food_facts',
          sourceId: raw['code']?.toString(),
          isAiEstimate: false,
          kcalPer100g: _validRange(kcal, 0, 1000),
          carbsPer100g: _validRange(carbs, 0, 100),
          proteinPer100g: _validRange(protein, 0, 100),
          fatPer100g: _validRange(fat, 0, 100),
          fiberPer100g:
              _validRange(_numOrNull(nutriments['fiber_100g']), 0, 100),
          sugarPer100g:
              _validRange(_numOrNull(nutriments['sugars_100g']), 0, 100),
          sodiumMgPer100g:
              sodiumG != null ? _validRange(sodiumG * 1000, 0, 50000) : null,
        ),
      );
      if (results.length >= 5) break;
    }
    return results;
  }

  Future<RemoteFoodResult?> searchOpenFoodFacts(String query) async {
    final list = await searchOpenFoodFactsCandidates(query);
    return list.isEmpty ? null : list.first;
  }

  /// Builds the right Gemini REST endpoint for either:
  /// - Vertex AI Express Mode keys (`AQ....`) -> aiplatform.googleapis.com
  /// - Google AI Studio keys (`AIza...`) -> generativelanguage.googleapis.com
  static Uri buildGeminiUri({required String apiKey, required String model}) {
    final trimmedKey = apiKey.trim();
    final safeModel = model.trim().isEmpty ? 'gemini-2.5-flash' : model.trim();
    if (trimmedKey.startsWith('AQ.')) {
      return Uri.https(
        'aiplatform.googleapis.com',
        '/v1/publishers/google/models/$safeModel:generateContent',
      );
    }
    return Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$safeModel:generateContent',
    );
  }

  Future<RemoteFoodResult> lookupWithGemini({
    required String query,
    required String apiKey,
    required String model,
  }) async {
    final trimmedKey = apiKey.trim();
    final primaryModel =
        model.trim().isEmpty ? 'gemini-2.5-flash' : model.trim();

    // Try configured model first; if HTTP 404 (retired/unknown model), try fallback IDs
    final modelsToTry = <String>[
      primaryModel,
      ..._fallbackModels.where((m) => m != primaryModel),
    ];

    final prompt = '''
Estimate nutrition per 100g for the food: "$query" (Indonesian or international dish).
Return ONLY valid JSON with this exact schema (use null if unknown, never invent zeros for unknown):
{
  "name": "clean food name",
  "kcal_per_100g": number or null,
  "carbs_per_100g": number or null,
  "protein_per_100g": number or null,
  "fat_per_100g": number or null,
  "fiber_per_100g": number or null,
  "sugar_per_100g": number or null,
  "sodium_mg_per_100g": number or null,
  "vitamins": {"Vitamin C": "10 mg"} or null,
  "minerals": {"Iron": "1.5 mg"} or null,
  "benefit_note": "1 short plain sentence of health benefit",
  "default_portion_label": "e.g. 1 piring or 1 potong",
  "default_portion_grams": number or null
}
''';

    final requestBody = jsonEncode({
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      },
    });

    String? lastErrorDetail;

    for (final candidateModel in modelsToTry) {
      final uri = buildGeminiUri(apiKey: trimmedKey, model: candidateModel);
      http.Response response;
      try {
        response = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': trimmedKey,
              },
              body: requestBody,
            )
            .timeout(const Duration(seconds: 18));
      } on SocketException {
        throw const FoodLookupException(
          LookupFailureKind.offline,
          'No internet connection. Your text is kept — retry when online or save as Pending lookup.',
        );
      } on TimeoutException {
        throw const FoodLookupException(
          LookupFailureKind.offline,
          'Request timed out. Check your connection and retry.',
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return parseGeminiNutritionResponse(response.body, fallbackName: query);
      }

      lastErrorDetail = _extractApiErrorMessage(response.body);

      if (response.statusCode == 404) {
        // Model name not found on this endpoint — try next fallback model
        continue;
      }
      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        throw FoodLookupException(
          LookupFailureKind.invalidApiKey,
          'Gemini rejected your API key (${response.statusCode}): ${lastErrorDetail ?? 'Check Settings → Gemini AI.'}',
        );
      }
      if (response.statusCode == 429) {
        throw const FoodLookupException(
          LookupFailureKind.quotaExceeded,
          'Gemini free-tier quota limit reached. Wait a moment and retry, or enter manually.',
        );
      }
      throw FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Gemini returned HTTP ${response.statusCode}${lastErrorDetail != null ? ': $lastErrorDetail' : '.'}',
      );
    }

    throw FoodLookupException(
      LookupFailureKind.notFound,
      'Gemini model "$primaryModel" returned 404${lastErrorDetail != null ? ': $lastErrorDetail' : ''}. Update the model name in Settings → Gemini AI.',
    );
  }

  static String? _extractApiErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final msg = decoded['error']['message'];
        if (msg is String && msg.trim().isNotEmpty) return msg.trim();
      }
    } catch (_) {}
    return null;
  }

  /// Exposed for unit testing structured JSON parsing & validation.
  static RemoteFoodResult parseGeminiNutritionResponse(
    String rawBody, {
    required String fallbackName,
  }) {
    final outer = jsonDecode(rawBody);
    if (outer is! Map) {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Unexpected Gemini response format.',
      );
    }
    final candidates = outer['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.notFound,
        'Gemini returned no candidates.',
      );
    }
    final text = candidates.first['content']?['parts']?.first?['text'];
    if (text is! String || text.trim().isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Empty response from Gemini.',
      );
    }

    final cleaned = text
        .trim()
        .replaceAll(RegExp(r'^```json\s*'), '')
        .replaceAll(RegExp(r'\s*```$'), '');
    final data = jsonDecode(cleaned);
    if (data is! Map<String, dynamic>) {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Gemini did not return a JSON object.',
      );
    }

    final name = (data['name'] ?? fallbackName).toString().trim();
    final vitamins = data['vitamins'];
    final minerals = data['minerals'];

    return RemoteFoodResult(
      name: name.isEmpty ? fallbackName : name,
      source: 'gemini',
      isAiEstimate: true,
      kcalPer100g: _validRange(_numOrNull(data['kcal_per_100g']), 0, 1000),
      carbsPer100g: _validRange(_numOrNull(data['carbs_per_100g']), 0, 100),
      proteinPer100g: _validRange(_numOrNull(data['protein_per_100g']), 0, 100),
      fatPer100g: _validRange(_numOrNull(data['fat_per_100g']), 0, 100),
      fiberPer100g: _validRange(_numOrNull(data['fiber_per_100g']), 0, 100),
      sugarPer100g: _validRange(_numOrNull(data['sugar_per_100g']), 0, 100),
      sodiumMgPer100g:
          _validRange(_numOrNull(data['sodium_mg_per_100g']), 0, 50000),
      vitaminsJson: vitamins is Map && vitamins.isNotEmpty
          ? jsonEncode(vitamins)
          : null,
      mineralsJson: minerals is Map && minerals.isNotEmpty
          ? jsonEncode(minerals)
          : null,
      benefitNote: data['benefit_note']?.toString().trim(),
      defaultPortionLabel: data['default_portion_label']?.toString().trim(),
      defaultPortionGrams:
          _validRange(_numOrNull(data['default_portion_grams']), 1, 2000),
    );
  }

  static double? _numOrNull(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim().replaceAll(',', '.'));
    return null;
  }

  static double? _validRange(double? v, double min, double max) {
    if (v == null || v.isNaN || v.isInfinite) return null;
    if (v < min || v > max) return null;
    return v;
  }
}
