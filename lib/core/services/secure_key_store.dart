import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the user's Gemini API key in Android Keystore via flutter_secure_storage.
/// Never written to SQLite, logs, or git.
class SecureKeyStore {
  SecureKeyStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _geminiKeyName = 'vertigo_gemini_api_key';
  final FlutterSecureStorage _storage;

  Future<String?> getGeminiApiKey() async {
    try {
      final raw = await _storage.read(key: _geminiKeyName);
      if (raw == null || raw.trim().isEmpty) return null;
      return raw.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> setGeminiApiKey(String? key) async {
    if (key == null || key.trim().isEmpty) {
      await _storage.delete(key: _geminiKeyName);
      return;
    }
    await _storage.write(key: _geminiKeyName, value: key.trim());
  }

  static String maskKey(String? key) {
    if (key == null || key.isEmpty) return 'Not set';
    if (key.length <= 8) return '••••••••';
    return '${key.substring(0, 4)}••••${key.substring(key.length - 4)}';
  }
}
