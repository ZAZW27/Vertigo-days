import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Pushes today's calories, macros, and water to the native Android Home Screen Widget.
abstract final class HomeWidgetSync {
  static const MethodChannel _channel = MethodChannel('com.remah.remah/widget');

  static Future<void> update({
    required int remainingKcal,
    required int foodKcal,
    required int exerciseKcal,
    required int goalKcal,
    required int carbsG,
    required int proteinG,
    required int fatG,
    required int waterGlasses,
    required int waterGoal,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('updateWidget', {
        'remainingKcal': remainingKcal,
        'foodKcal': foodKcal,
        'exerciseKcal': exerciseKcal,
        'goalKcal': goalKcal,
        'carbsG': carbsG,
        'proteinG': proteinG,
        'fatG': fatG,
        'waterGlasses': waterGlasses,
        'waterGoal': waterGoal,
      });
    } catch (_) {
      // Safe no-op in tests or if widget isn't pinned yet
    }
  }
}
