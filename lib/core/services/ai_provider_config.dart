import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Live notifier for the "Photo food logging" toggle (OFF by default for low-end devices).
final ValueNotifier<bool> photoLoggingEnabledNotifier = ValueNotifier<bool>(false);

enum AiProviderKind {
  gemini,
  openai,
  anthropic,
  groq,
  openrouter,
  xai,
  custom,
}

class AiModelInfo {
  const AiModelInfo({
    required this.id,
    required this.supportsCamera,
  });

  final String id;
  final bool supportsCamera;

  String get displayName => supportsCamera ? '$id (+ camera)' : id;

  Map<String, dynamic> toJson() => {
        'id': id,
        'supportsCamera': supportsCamera,
      };

  factory AiModelInfo.fromJson(Map<String, dynamic> json) => AiModelInfo(
        id: (json['id'] ?? '').toString(),
        supportsCamera: json['supportsCamera'] == true,
      );
}

class AiConfig {
  const AiConfig({
    this.apiKey,
    this.provider = AiProviderKind.gemini,
    this.customProviderName,
    this.customBaseUrl,
    this.selectedModel = 'gemini-3.5-flash-lite',
    this.cachedModels = const [],
  });

  final String? apiKey;
  final AiProviderKind provider;
  final String? customProviderName;
  final String? customBaseUrl;
  final String selectedModel;
  final List<AiModelInfo> cachedModels;

  bool get hasKey => apiKey != null && apiKey!.trim().isNotEmpty;

  String get providerDisplayName {
    if (provider == AiProviderKind.custom) {
      final name = customProviderName?.trim();
      return (name != null && name.isNotEmpty) ? name : 'Custom AI';
    }
    return defaultProviderName(provider);
  }

  String get effectiveBaseUrl {
    if (provider == AiProviderKind.custom &&
        customBaseUrl != null &&
        customBaseUrl!.trim().isNotEmpty) {
      return customBaseUrl!.trim().replaceAll(RegExp(r'/+$'), '');
    }
    return defaultBaseUrl(provider);
  }

  /// Ensures API keys are only ever sent over HTTPS (or local loopback for
  /// self-hosted models like Ollama on localhost / 127.0.0.1 / 10.0.2.2).
  static bool isSafeBaseUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return true;
    if (scheme == 'http') {
      final host = uri.host.toLowerCase();
      return host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2';
    }
    return false;
  }

  AiModelInfo? get selectedModelInfo =>
      cachedModels.where((m) => m.id == selectedModel).firstOrNull;

  String get selectedModelDisplay =>
      selectedModelInfo?.displayName ?? selectedModel;

  static AiProviderKind detectProvider(String rawKey) {
    final k = rawKey.trim();
    if (k.startsWith('AIza') || k.startsWith('AQ.')) {
      return AiProviderKind.gemini;
    }
    if (k.startsWith('sk-ant-')) return AiProviderKind.anthropic;
    if (k.startsWith('gsk_')) return AiProviderKind.groq;
    if (k.startsWith('sk-or-')) return AiProviderKind.openrouter;
    if (k.startsWith('xai-')) return AiProviderKind.xai;
    if (k.startsWith('sk-')) return AiProviderKind.openai;
    return AiProviderKind.custom;
  }

  static String defaultProviderName(AiProviderKind kind) {
    return switch (kind) {
      AiProviderKind.gemini => 'Google Gemini',
      AiProviderKind.openai => 'OpenAI (GPT)',
      AiProviderKind.anthropic => 'Anthropic Claude',
      AiProviderKind.groq => 'Groq',
      AiProviderKind.openrouter => 'OpenRouter',
      AiProviderKind.xai => 'xAI Grok',
      AiProviderKind.custom => 'Custom',
    };
  }

  static String defaultBaseUrl(AiProviderKind kind) {
    return switch (kind) {
      AiProviderKind.gemini =>
        'https://generativelanguage.googleapis.com/v1beta',
      AiProviderKind.openai => 'https://api.openai.com/v1',
      AiProviderKind.anthropic => 'https://api.anthropic.com/v1',
      AiProviderKind.groq => 'https://api.groq.com/openai/v1',
      AiProviderKind.openrouter => 'https://openrouter.ai/api/v1',
      AiProviderKind.xai => 'https://api.x.ai/v1',
      AiProviderKind.custom => '',
    };
  }

  static String maskKey(String? key) {
    if (key == null || key.trim().isEmpty) return 'Not set';
    final k = key.trim();
    if (k.length <= 8) return '••••••••';
    return '${k.substring(0, 4)}••••${k.substring(k.length - 4)}';
  }
}

/// Persists API key + detected provider + cached models securely on device.
class AiConfigStore {
  AiConfigStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const _kApiKey = 'vertigo_gemini_api_key'; // keeps existing saved key!
  static const _kProvider = 'vertigo_ai_provider';
  static const _kCustomName = 'vertigo_ai_custom_name';
  static const _kCustomUrl = 'vertigo_ai_custom_url';
  static const _kSelectedModel = 'vertigo_ai_selected_model';
  static const _kCachedModels = 'vertigo_ai_cached_models';
  static const _kPhotoLoggingEnabled = 'vertigo_photo_logging_enabled';

  final FlutterSecureStorage _storage;

  Future<AiConfig> load() async {
    try {
      final apiKey = await _storage.read(key: _kApiKey);
      final rawProvider = await _storage.read(key: _kProvider);
      final customName = await _storage.read(key: _kCustomName);
      final customUrl = await _storage.read(key: _kCustomUrl);
      final selectedModel = await _storage.read(key: _kSelectedModel);
      final rawModels = await _storage.read(key: _kCachedModels);
      final photoFlag = await _storage.read(key: _kPhotoLoggingEnabled);
      photoLoggingEnabledNotifier.value = photoFlag == 'true';

      final provider = rawProvider != null
          ? AiProviderKind.values.firstWhere(
              (p) => p.name == rawProvider,
              orElse: () => apiKey != null
                  ? AiConfig.detectProvider(apiKey)
                  : AiProviderKind.gemini,
            )
          : (apiKey != null && apiKey.trim().isNotEmpty
              ? AiConfig.detectProvider(apiKey)
              : AiProviderKind.gemini);

      final models = <AiModelInfo>[];
      if (rawModels != null && rawModels.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawModels);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                models.add(AiModelInfo.fromJson(item));
              }
            }
          }
        } catch (_) {
          // Ignore corrupt model cache without discarding a valid API key.
        }
      }

      return AiConfig(
        apiKey: (apiKey != null && apiKey.trim().isNotEmpty)
            ? apiKey.trim()
            : null,
        provider: provider,
        customProviderName: customName,
        customBaseUrl: customUrl,
        selectedModel: (selectedModel != null && selectedModel.isNotEmpty)
            ? selectedModel
            : (models.isNotEmpty ? models.first.id : 'gemini-3.5-flash-lite'),
        cachedModels: models,
      );
    } catch (_) {
      return const AiConfig();
    }
  }

  Future<void> save(AiConfig config) async {
    if (config.apiKey == null || config.apiKey!.trim().isEmpty) {
      await _storage.delete(key: _kApiKey);
      await _storage.delete(key: _kCachedModels);
      await _storage.delete(key: _kSelectedModel);
      await _storage.delete(key: _kProvider);
      await _storage.delete(key: _kCustomName);
      await _storage.delete(key: _kCustomUrl);
      return;
    }
    await _storage.write(key: _kApiKey, value: config.apiKey!.trim());
    await _storage.write(key: _kProvider, value: config.provider.name);
    if (config.customProviderName != null &&
        config.customProviderName!.trim().isNotEmpty) {
      await _storage.write(
        key: _kCustomName,
        value: config.customProviderName!.trim(),
      );
    } else {
      await _storage.delete(key: _kCustomName);
    }
    if (config.customBaseUrl != null &&
        config.customBaseUrl!.trim().isNotEmpty) {
      await _storage.write(
        key: _kCustomUrl,
        value: config.customBaseUrl!.trim(),
      );
    } else {
      await _storage.delete(key: _kCustomUrl);
    }
    await _storage.write(key: _kSelectedModel, value: config.selectedModel);
    await _storage.write(
      key: _kCachedModels,
      value: jsonEncode(config.cachedModels.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> setPhotoLoggingEnabled(bool enabled) async {
    photoLoggingEnabledNotifier.value = enabled;
    await _storage.write(
      key: _kPhotoLoggingEnabled,
      value: enabled ? 'true' : 'false',
    );
  }
}
