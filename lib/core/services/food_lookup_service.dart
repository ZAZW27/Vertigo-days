import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:remah/core/services/ai_provider_config.dart';

enum LookupFailureKind {
  offline,
  missingApiKey,
  invalidApiKey,
  quotaExceeded,
  highDemand,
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
    this.didYouMean = const [],
  });

  final String name;
  final String source; // 'open_food_facts' | provider name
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
  final List<String> didYouMean;
}

/// Online food lookup & dynamic AI model discovery service:
///   1. Open Food Facts (free, no API key required; strict token matching)
///   2. Universal AI fallback: Google Gemini, Anthropic Claude, OpenAI GPT,
///      Groq, OpenRouter, xAI Grok, or any Custom OpenAI-compatible host.
class FoodLookupService {
  FoodLookupService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String defaultModel = 'gemini-3.5-flash-lite';

  // --- Open Food Facts ---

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

  static String normalizeForMatch(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Strict saved-food match: true ONLY if [query] equals [foodName] or one of
  /// [aliases] after ignoring case, spacing, and punctuation. Extra variant
  /// words (e.g. "indomie goreng" vs "indomie goreng rendang") return false.
  static bool isStrongSavedMatch(
    String query,
    String foodName, {
    Iterable<String> aliases = const [],
  }) {
    final q = normalizeForMatch(query);
    if (q.isEmpty) return false;
    if (q == normalizeForMatch(foodName)) return true;
    for (final a in aliases) {
      if (q == normalizeForMatch(a)) return true;
    }
    return false;
  }

  static bool isExactProductMatch(String query, String productName) {
    final q = normalizeForMatch(query);
    final p = normalizeForMatch(productName);
    return q.isNotEmpty && q == p;
  }

  Future<List<RemoteFoodResult>> searchOpenFoodFactsCandidates(
    String query,
  ) async {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query,
      'search_simple': '1',
      'action': 'process',
      'json': '1',
      'page_size': '10',
      'fields': 'code,product_name,nutriments,serving_size,serving_quantity',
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
      final servingQty = _validRange(_numOrNull(raw['serving_quantity']), 1, 2000);
      final servingSizeStr = raw['serving_size']?.toString().trim();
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
          defaultPortionLabel:
              (servingSizeStr != null && servingSizeStr.isNotEmpty)
                  ? servingSizeStr
                  : null,
          defaultPortionGrams: servingQty,
        ),
      );
      if (results.length >= 5) break;
    }
    return results;
  }

  // --- Dynamic Model Discovery (cached in AiConfigStore) ---

  static bool isUsableChatModelId(String id) {
    final lower = id.toLowerCase();
    const blocked = [
      'tts',
      'image',
      'imagen',
      'veo',
      'lyria',
      'transcribe',
      'whisper',
      'dall-e',
      'embedding',
      'embed',
      'moderation',
      'guard',
      'audio',
      'realtime',
      'sora',
      'robotics',
      'computer-use',
      'aqa',
      'thinking',
      'reasoner',
      'deep-research',
      'deepseek-r1',
      'qwq',
      'o1-',
      'o3-',
      'o4-',
      'babbage',
      'davinci',
      'search-preview',
      'codex',
      'customtools',
      'antigravity',
    ];
    if (lower == 'o1' || lower == 'o3' || lower == 'o4') return false;
    for (final b in blocked) {
      if (lower.contains(b)) return false;
    }
    // Retired Gemini 2.5 models for new keys
    if (lower == 'gemini-2.5-flash' || lower == 'gemini-2.5-pro') return false;
    return true;
  }

  static bool inferCameraSupport(
    AiProviderKind provider,
    String modelId, {
    String? modality,
  }) {
    if (modality != null && modality.toLowerCase().contains('image')) {
      return true;
    }
    final lower = modelId.toLowerCase();
    return switch (provider) {
      AiProviderKind.gemini =>
        lower.contains('gemini') || lower.contains('gemma-4'),
      AiProviderKind.anthropic => lower.contains('claude'),
      AiProviderKind.openai => lower.contains('gpt-4o') ||
          lower.contains('gpt-4.1') ||
          lower.contains('gpt-4.5') ||
          lower.contains('gpt-5') ||
          lower.contains('vision'),
      AiProviderKind.xai => lower.contains('vision') ||
          lower.contains('grok-3') ||
          lower.contains('grok-4'),
      AiProviderKind.groq ||
      AiProviderKind.openrouter ||
      AiProviderKind.custom =>
        lower.contains('vision') ||
            lower.contains('-vl') ||
            lower.contains('llama-4') ||
            lower.contains('pixtral') ||
            lower.contains('llava') ||
            lower.contains('gpt-4o') ||
            lower.contains('gpt-4.1') ||
            lower.contains('gpt-5') ||
            lower.contains('claude-3') ||
            lower.contains('claude-4') ||
            lower.contains('gemini'),
    };
  }

  /// Fetches and filters usable models for the given API key & provider.
  Future<List<AiModelInfo>> discoverModels(AiConfig config) async {
    final key = config.apiKey?.trim();
    if (key == null || key.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'Enter an API key first.',
      );
    }

    try {
      if (config.provider == AiProviderKind.gemini) {
        return await _discoverGeminiModels(key);
      }
      if (config.provider == AiProviderKind.anthropic) {
        return await _discoverAnthropicModels(key);
      }
      if (!AiConfig.isSafeBaseUrl(config.effectiveBaseUrl)) {
        throw const FoodLookupException(
          LookupFailureKind.invalidApiKey,
          'Custom AI base URL must use https:// (or http://localhost for local models).',
        );
      }
      return await _discoverOpenAiCompatibleModels(
        apiKey: key,
        baseUrl: config.effectiveBaseUrl,
        provider: config.provider,
      );
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'No internet connection while checking models.',
      );
    } on TimeoutException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Timed out while fetching models.',
      );
    }
  }

  Future<List<AiModelInfo>> _discoverGeminiModels(String apiKey) async {
    final uri =
        Uri.https('generativelanguage.googleapis.com', '/v1beta/models');
    final resp = await _client
        .get(uri, headers: {'x-goog-api-key': apiKey})
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode == 400 ||
        resp.statusCode == 401 ||
        resp.statusCode == 403) {
      throw FoodLookupException(
        LookupFailureKind.invalidApiKey,
        _extractApiErrorMessage(resp.body) ?? 'Invalid Gemini API key.',
      );
    }
    if (resp.statusCode != 200) {
      throw FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Could not list Gemini models (HTTP ${resp.statusCode}).',
      );
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['models'] is! List) return [];

    final preferred = <AiModelInfo>[];
    final others = <AiModelInfo>[];
    for (final m in decoded['models'] as List) {
      if (m is! Map) continue;
      final methods = m['supportedGenerationMethods'];
      if (methods is! List || !methods.contains('generateContent')) continue;
      final rawName = (m['name'] ?? '').toString();
      final id = rawName.startsWith('models/')
          ? rawName.substring('models/'.length)
          : rawName;
      if (id.isEmpty || !isUsableChatModelId(id)) continue;

      final info = AiModelInfo(
        id: id,
        supportsCamera: inferCameraSupport(AiProviderKind.gemini, id),
      );
      if (id == 'gemini-3.5-flash-lite') {
        preferred.insert(0, info);
      } else if (id.contains('flash-lite') || id.contains('flash')) {
        preferred.add(info);
      } else {
        others.add(info);
      }
    }
    return [...preferred, ...others];
  }

  Future<List<AiModelInfo>> _discoverAnthropicModels(String apiKey) async {
    final uri = Uri.https('api.anthropic.com', '/v1/models');
    final resp = await _client.get(
      uri,
      headers: {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      },
    ).timeout(const Duration(seconds: 12));

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw FoodLookupException(
        LookupFailureKind.invalidApiKey,
        _extractApiErrorMessage(resp.body) ?? 'Invalid Anthropic API key.',
      );
    }
    if (resp.statusCode != 200) {
      throw FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Could not list Claude models (HTTP ${resp.statusCode}).',
      );
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['data'] is! List) return [];

    final models = <AiModelInfo>[];
    for (final m in decoded['data'] as List) {
      if (m is! Map) continue;
      final id = (m['id'] ?? '').toString().trim();
      if (id.isEmpty || !isUsableChatModelId(id)) continue;
      models.add(
        AiModelInfo(
          id: id,
          supportsCamera: inferCameraSupport(AiProviderKind.anthropic, id),
        ),
      );
    }
    return models;
  }

  Future<List<AiModelInfo>> _discoverOpenAiCompatibleModels({
    required String apiKey,
    required String baseUrl,
    required AiProviderKind provider,
  }) async {
    if (baseUrl.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.invalidApiKey,
        'Please enter the provider Base URL (e.g. https://api.example.com/v1).',
      );
    }
    final uri = Uri.parse('$baseUrl/models');
    final resp = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $apiKey'},
    ).timeout(const Duration(seconds: 12));

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw FoodLookupException(
        LookupFailureKind.invalidApiKey,
        _extractApiErrorMessage(resp.body) ?? 'API key rejected.',
      );
    }
    if (resp.statusCode != 200) {
      throw FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Could not list models (HTTP ${resp.statusCode}).',
      );
    }

    final decoded = jsonDecode(resp.body);
    final rawList = decoded is Map ? decoded['data'] : decoded;
    if (rawList is! List) return [];

    final freeOrFast = <AiModelInfo>[];
    final rest = <AiModelInfo>[];

    for (final m in rawList) {
      if (m is! Map) continue;
      final id = (m['id'] ?? '').toString().trim();
      if (id.isEmpty || !isUsableChatModelId(id)) continue;
      if (provider == AiProviderKind.openai &&
          !id.toLowerCase().contains('gpt')) {
        continue;
      }

      String? modality;
      if (m['architecture'] is Map) {
        modality = m['architecture']['modality']?.toString();
      }
      final info = AiModelInfo(
        id: id,
        supportsCamera: inferCameraSupport(provider, id, modality: modality),
      );
      if (id.endsWith(':free') ||
          id.contains('mini') ||
          id.contains('flash') ||
          id.contains('instant')) {
        freeOrFast.add(info);
      } else {
        rest.add(info);
      }
    }

    return [...freeOrFast, ...rest].take(40).toList();
  }

  // --- Universal AI Nutrition Lookup ---

  static Uri buildGeminiUri({
    required String model,
    bool vertexExpress = false,
  }) {
    final safeModel = model.trim().isEmpty ? defaultModel : model.trim();
    if (vertexExpress) {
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

  String _nutritionPrompt(String query) => '''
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
  "default_portion_label": "ALWAYS 1 single piece/unit if countable (e.g. 1 keping, 1 biji, 1 potong, 1 butir, 1 bungkus) or 1 piring/1 gelas",
  "default_portion_grams": grams for that 1 single unit (number or null),
  "did_you_mean": ["Corrected Name 1", "Corrected Name 2"] or null (ONLY if the user input looks like a typo or ambiguous brand spelling; otherwise null)
}
''';

  /// Sends a tiny ping to verify the currently selected model + API key actually work.
  /// Returns elapsed milliseconds on success, or throws [FoodLookupException].
  Future<int> testSelectedModel(AiConfig config) async {
    final key = config.apiKey?.trim();
    if (key == null || key.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'Add an API key first.',
      );
    }

    final sw = Stopwatch()..start();
    http.Response response;
    try {
      if (config.provider == AiProviderKind.gemini) {
        final model = config.selectedModel.trim().isEmpty
            ? defaultModel
            : config.selectedModel.trim();
        response = await _client
            .post(
              buildGeminiUri(model: model),
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': key,
              },
              body: jsonEncode({
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {'text': 'Reply with OK'},
                    ],
                  },
                ],
                'generationConfig': {'maxOutputTokens': 8},
              }),
            )
            .timeout(const Duration(seconds: 12));
      } else if (config.provider == AiProviderKind.anthropic) {
        response = await _client
            .post(
              Uri.https('api.anthropic.com', '/v1/messages'),
              headers: {
                'Content-Type': 'application/json',
                'x-api-key': key,
                'anthropic-version': '2023-06-01',
              },
              body: jsonEncode({
                'model': config.selectedModel,
                'max_tokens': 8,
                'messages': [
                  {'role': 'user', 'content': 'Reply with OK'},
                ],
              }),
            )
            .timeout(const Duration(seconds: 12));
      } else {
        if (!AiConfig.isSafeBaseUrl(config.effectiveBaseUrl)) {
          throw const FoodLookupException(
            LookupFailureKind.invalidApiKey,
            'Custom AI base URL must use https:// (or http://localhost for local models).',
          );
        }
        response = await _client
            .post(
              Uri.parse('${config.effectiveBaseUrl}/chat/completions'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $key',
              },
              body: jsonEncode({
                'model': config.selectedModel,
                'max_tokens': 8,
                'messages': [
                  {'role': 'user', 'content': 'Reply with OK'},
                ],
              }),
            )
            .timeout(const Duration(seconds: 12));
      }
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'No internet connection.',
      );
    } on TimeoutException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Timed out waiting for response.',
      );
    }

    sw.stop();
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return sw.elapsedMilliseconds;
    }
    _throwHttpError(config.providerDisplayName, response);
  }

  Future<RemoteFoodResult> lookupWithAi({
    required String query,
    required AiConfig config,
    void Function(String message)? onStatus,
    bool Function()? isCancelled,
    int maxHighDemandRetries = 6,
  }) async {
    final key = config.apiKey?.trim();
    if (key == null || key.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'No AI API key is set in Settings.',
      );
    }

    for (var attempt = 1; attempt <= maxHighDemandRetries + 1; attempt++) {
      if (isCancelled?.call() == true) {
        throw const FoodLookupException(
          LookupFailureKind.notFound,
          'Lookup cancelled.',
        );
      }

      try {
        if (config.provider == AiProviderKind.gemini) {
          return await _lookupWithGemini(
            query: query,
            apiKey: key,
            model: config.selectedModel,
          );
        }
        if (config.provider == AiProviderKind.anthropic) {
          return await _lookupWithAnthropic(
            query: query,
            apiKey: key,
            model: config.selectedModel,
          );
        }
        if (!AiConfig.isSafeBaseUrl(config.effectiveBaseUrl)) {
          throw const FoodLookupException(
            LookupFailureKind.invalidApiKey,
            'Custom AI base URL must use https:// (or http://localhost for local models).',
          );
        }
        return await _lookupWithOpenAiCompatible(
          query: query,
          apiKey: key,
          baseUrl: config.effectiveBaseUrl,
          model: config.selectedModel,
          sourceName: config.providerDisplayName,
        );
      } on FoodLookupException catch (e) {
        if (e.kind == LookupFailureKind.highDemand &&
            attempt <= maxHighDemandRetries) {
          final waitSec = (attempt + 1).clamp(2, 6);
          onStatus?.call(
            '${config.providerDisplayName} is in high demand — retrying automatically (attempt ${attempt + 1})...',
          );
          await Future<void>.delayed(Duration(seconds: waitSec));
          continue;
        }
        rethrow;
      }
    }

    throw const FoodLookupException(
      LookupFailureKind.highDemand,
      'Model is still in high demand. Please try again in a moment.',
    );
  }

  Future<RemoteFoodResult> _lookupWithGemini({
    required String query,
    required String apiKey,
    required String model,
  }) async {
    final primaryModel =
        (model.trim().isEmpty || model.trim() == 'gemini-2.5-flash')
            ? defaultModel
            : model.trim();

    final requestBody = jsonEncode({
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': _nutritionPrompt(query)},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      },
    });

    http.Response response;
    try {
      response = await _client
          .post(
            buildGeminiUri(model: primaryModel),
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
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
    _throwHttpError('Gemini', response);
  }

  Future<RemoteFoodResult> _lookupWithAnthropic({
    required String query,
    required String apiKey,
    required String model,
  }) async {
    final uri = Uri.https('api.anthropic.com', '/v1/messages');
    http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': apiKey,
              'anthropic-version': '2023-06-01',
            },
            body: jsonEncode({
              'model': model,
              'max_tokens': 512,
              'messages': [
                {'role': 'user', 'content': _nutritionPrompt(query)},
              ],
            }),
          )
          .timeout(const Duration(seconds: 18));
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'No internet connection. Your text is kept — retry or save as Pending lookup.',
      );
    } on TimeoutException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Request timed out. Check your connection and retry.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwHttpError('Claude', response);
    }

    final outer = jsonDecode(response.body);
    String? text;
    if (outer is Map &&
        outer['content'] is List &&
        (outer['content'] as List).isNotEmpty) {
      final first = (outer['content'] as List).first;
      if (first is Map) text = first['text']?.toString();
    }
    if (text == null || text.trim().isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Empty response from Claude.',
      );
    }
    return parseJsonTextToFood(
      text,
      fallbackName: query,
      source: 'Anthropic Claude',
    );
  }

  Future<RemoteFoodResult> _lookupWithOpenAiCompatible({
    required String query,
    required String apiKey,
    required String baseUrl,
    required String model,
    required String sourceName,
  }) async {
    final uri = Uri.parse('$baseUrl/chat/completions');
    http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': model,
              'temperature': 0.2,
              'messages': [
                {
                  'role': 'system',
                  'content':
                      'You are a nutrition database assistant. Always reply with valid JSON only.',
                },
                {'role': 'user', 'content': _nutritionPrompt(query)},
              ],
            }),
          )
          .timeout(const Duration(seconds: 18));
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'No internet connection. Your text is kept — retry or save as Pending lookup.',
      );
    } on TimeoutException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Request timed out. Check your connection and retry.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwHttpError(sourceName, response);
    }

    final outer = jsonDecode(response.body);
    String? text;
    if (outer is Map &&
        outer['choices'] is List &&
        (outer['choices'] as List).isNotEmpty) {
      final first = (outer['choices'] as List).first;
      if (first is Map && first['message'] is Map) {
        text = first['message']['content']?.toString();
      }
    }
    if (text == null || text.trim().isEmpty) {
      throw FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Empty response from $sourceName.',
      );
    }
    return parseJsonTextToFood(
      text,
      fallbackName: query,
      source: sourceName,
    );
  }

  Never _throwHttpError(String providerName, http.Response response) {
    final detail = _extractApiErrorMessage(response.body);
    if (response.statusCode == 400 ||
        response.statusCode == 401 ||
        response.statusCode == 403) {
      throw FoodLookupException(
        LookupFailureKind.invalidApiKey,
        '$providerName rejected your API key (${response.statusCode}): ${detail ?? 'Check Settings → AI.'}',
      );
    }
    if (response.statusCode == 502 ||
        response.statusCode == 503 ||
        response.statusCode == 504 ||
        (detail != null &&
            (detail.toLowerCase().contains('high demand') ||
                detail.toLowerCase().contains('overloaded')))) {
      throw FoodLookupException(
        LookupFailureKind.highDemand,
        '$providerName is currently in high demand. Retrying...',
      );
    }
    if (response.statusCode == 429) {
      throw FoodLookupException(
        LookupFailureKind.quotaExceeded,
        '$providerName rate limit reached. Wait a moment and retry, or enter manually.',
      );
    }
    throw FoodLookupException(
      LookupFailureKind.invalidResponse,
      '$providerName returned HTTP ${response.statusCode}${detail != null ? ': $detail' : '.'}',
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

  static RemoteFoodResult parseGeminiNutritionResponse(
    String rawBody, {
    required String fallbackName,
  }) {
    dynamic outer;
    try {
      outer = jsonDecode(rawBody);
    } on FormatException {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Unexpected Gemini JSON response.',
      );
    }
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
    final firstCandidate = candidates.first;
    final content = firstCandidate is Map ? firstCandidate['content'] : null;
    final parts = content is Map ? content['parts'] : null;
    final firstPart = (parts is List && parts.isNotEmpty) ? parts.first : null;
    final text = firstPart is Map ? firstPart['text'] : null;
    if (text is! String || text.trim().isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'Empty response from Gemini.',
      );
    }
    return parseJsonTextToFood(
      text,
      fallbackName: fallbackName,
      source: 'gemini',
    );
  }

  static RemoteFoodResult parseJsonTextToFood(
    String rawText, {
    required String fallbackName,
    required String source,
  }) {
    var cleaned = rawText
        .trim()
        .replaceAll(RegExp(r'^```json\s*'), '')
        .replaceAll(RegExp(r'^```\s*'), '')
        .replaceAll(RegExp(r'\s*```$'), '');

    // Extract JSON block if model included any prose around it
    final startObj = cleaned.indexOf('{');
    final endObj = cleaned.lastIndexOf('}');
    if (startObj != -1 && endObj > startObj && !cleaned.startsWith('[')) {
      cleaned = cleaned.substring(startObj, endObj + 1);
    }

    final decoded = jsonDecode(cleaned);
    final Map<String, dynamic> data;
    if (decoded is Map<String, dynamic>) {
      data = decoded;
    } else if (decoded is List &&
        decoded.isNotEmpty &&
        decoded.first is Map<String, dynamic>) {
      data = decoded.first as Map<String, dynamic>;
    } else {
      throw const FoodLookupException(
        LookupFailureKind.invalidResponse,
        'AI did not return a JSON object.',
      );
    }

    final name = (data['name'] ?? fallbackName).toString().trim();
    final vitamins = data['vitamins'];
    final minerals = data['minerals'];
    final rawSuggestions = data['did_you_mean'];
    final suggestions = <String>[];
    if (rawSuggestions is List) {
      for (final s in rawSuggestions) {
        final str = s.toString().trim();
        if (str.isNotEmpty) suggestions.add(str);
      }
    }

    return RemoteFoodResult(
      name: name.isEmpty ? fallbackName : name,
      source: source,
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
      didYouMean: suggestions,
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

  /// Multimodal meal photo analysis using the user's configured AI provider.
  /// Returns a list of editable [RemoteFoodResult] + estimated grams.
  Future<List<({RemoteFoodResult food, double grams})>> analyzeMealPhoto({
    required Uint8List imageBytes,
    required AiConfig config,
    String mimeType = 'image/jpeg',
  }) async {
    final key = config.apiKey?.trim() ?? '';
    if (key.isEmpty) {
      throw const FoodLookupException(
        LookupFailureKind.missingApiKey,
        'No AI API key set. Add your API key in Settings first.',
      );
    }
    if (config.provider != AiProviderKind.gemini &&
        config.provider != AiProviderKind.anthropic &&
        !AiConfig.isSafeBaseUrl(config.effectiveBaseUrl)) {
      throw const FoodLookupException(
        LookupFailureKind.invalidApiKey,
        'Custom AI base URL must use https:// (or http://localhost for local models).',
      );
    }

    final b64 = await compute(base64Encode, imageBytes);
    const prompt =
        'Identify every distinct food or drink visible in this meal photo. '
        'Return ONLY valid JSON with this exact shape (no markdown, no explanation):\n'
        '{"items":[{"name":"string","estimated_grams":number,"kcal_per_100g":number|null,'
        '"carbs_per_100g":number|null,"protein_per_100g":number|null,"fat_per_100g":number|null,'
        '"fiber_per_100g":number|null,"sugar_per_100g":number|null,"benefit_note":"short 1-line note"}]}\n'
        'Use null for unknown nutrients, never 0. Be realistic with portion grams.';

    try {
      http.Response response;
      if (config.provider == AiProviderKind.gemini) {
        final uri = buildGeminiUri(model: config.selectedModel);
        response = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': key,
              },
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                      {
                        'inline_data': {
                          'mime_type': mimeType,
                          'data': b64,
                        },
                      },
                    ],
                  },
                ],
                'generationConfig': {
                  'temperature': 0.2,
                  'responseMimeType': 'application/json',
                },
              }),
            )
            .timeout(const Duration(seconds: 30));
      } else if (config.provider == AiProviderKind.anthropic) {
        response = await _client
            .post(
              Uri.parse('https://api.anthropic.com/v1/messages'),
              headers: {
                'Content-Type': 'application/json',
                'x-api-key': key,
                'anthropic-version': '2023-06-01',
              },
              body: jsonEncode({
                'model': config.selectedModel,
                'max_tokens': 800,
                'messages': [
                  {
                    'role': 'user',
                    'content': [
                      {
                        'type': 'image',
                        'source': {
                          'type': 'base64',
                          'media_type': mimeType,
                          'data': b64,
                        },
                      },
                      {'type': 'text', 'text': prompt},
                    ],
                  },
                ],
              }),
            )
            .timeout(const Duration(seconds: 30));
      } else {
        response = await _client
            .post(
              Uri.parse('${config.effectiveBaseUrl}/chat/completions'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $key',
              },
              body: jsonEncode({
                'model': config.selectedModel,
                'temperature': 0.2,
                'messages': [
                  {
                    'role': 'user',
                    'content': [
                      {'type': 'text', 'text': prompt},
                      {
                        'type': 'image_url',
                        'image_url': {'url': 'data:$mimeType;base64,$b64'},
                      },
                    ],
                  },
                ],
              }),
            )
            .timeout(const Duration(seconds: 30));
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw FoodLookupException(
          LookupFailureKind.invalidApiKey,
          '${config.providerDisplayName} rejected your API key (${response.statusCode}).',
        );
      }
      if (response.statusCode == 429) {
        throw FoodLookupException(
          LookupFailureKind.quotaExceeded,
          '${config.providerDisplayName} quota exceeded (429). Try again later.',
        );
      }
      if (response.statusCode == 502 ||
          response.statusCode == 503 ||
          response.statusCode == 504) {
        throw FoodLookupException(
          LookupFailureKind.highDemand,
          '${config.providerDisplayName} is currently in high demand (${response.statusCode}). Try again in a moment.',
        );
      }
      if (response.statusCode != 200) {
        throw FoodLookupException(
          LookupFailureKind.invalidResponse,
          '${config.providerDisplayName} returned HTTP ${response.statusCode}. Make sure your selected model supports (+ camera).',
        );
      }

      final decoded = jsonDecode(response.body);
      String? rawText;
      if (config.provider == AiProviderKind.gemini) {
        final candidates = decoded['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final parts = candidates.first['content']?['parts'];
          if (parts is List && parts.isNotEmpty) {
            rawText = parts.first['text']?.toString();
          }
        }
      } else if (config.provider == AiProviderKind.anthropic) {
        final content = decoded['content'];
        if (content is List && content.isNotEmpty) {
          rawText = content.first['text']?.toString();
        }
      } else {
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          rawText = choices.first['message']?['content']?.toString();
        }
      }

      if (rawText == null || rawText.trim().isEmpty) {
        throw const FoodLookupException(
          LookupFailureKind.invalidResponse,
          'AI returned an empty response for this photo.',
        );
      }

      var cleaned = rawText.trim();
      if (cleaned.startsWith('```')) {
        cleaned = cleaned
            .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
            .replaceFirst(RegExp(r'\s*```$'), '')
            .trim();
      }
      final parsed = jsonDecode(cleaned);
      final List<dynamic> itemsList = parsed is Map && parsed['items'] is List
          ? parsed['items'] as List
          : (parsed is List ? parsed : const []);

      final results = <({RemoteFoodResult food, double grams})>[];
      for (final raw in itemsList) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final grams =
            _validRange(_numOrNull(raw['estimated_grams']), 1, 3000) ?? 100.0;
        final food = RemoteFoodResult(
          name: name,
          source: config.provider.name,
          isAiEstimate: true,
          kcalPer100g: _validRange(_numOrNull(raw['kcal_per_100g']), 0, 1000),
          carbsPer100g: _validRange(_numOrNull(raw['carbs_per_100g']), 0, 100),
          proteinPer100g:
              _validRange(_numOrNull(raw['protein_per_100g']), 0, 100),
          fatPer100g: _validRange(_numOrNull(raw['fat_per_100g']), 0, 100),
          fiberPer100g: _validRange(_numOrNull(raw['fiber_per_100g']), 0, 100),
          sugarPer100g: _validRange(_numOrNull(raw['sugar_per_100g']), 0, 100),
          benefitNote: raw['benefit_note']?.toString().trim(),
        );
        results.add((food: food, grams: grams));
      }

      if (results.isEmpty) {
        throw const FoodLookupException(
          LookupFailureKind.notFound,
          'No recognizable foods detected in this photo.',
        );
      }
      return results;
    } on SocketException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Photo logging requires an internet connection.',
      );
    } on TimeoutException {
      throw const FoodLookupException(
        LookupFailureKind.offline,
        'Photo analysis timed out. Please try again.',
      );
    }
  }
}
