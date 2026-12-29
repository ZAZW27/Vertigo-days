/// 100% local, offline exercise parser & MET calorie estimator (zero AI).
///
/// Supports both cardio ("30 mins running and 15 mins stretching", "45 menit lari")
/// and strength ("curls 6 kg 12x3", "bench press 40kg 3x10").
class ParsedExerciseItem {
  const ParsedExerciseItem({
    required this.exerciseName,
    required this.category, // 'cardio' | 'strength'
    required this.durationMinutes,
    required this.metValue,
    required this.estimatedKcal,
    this.weightKg,
    this.sets,
    this.reps,
  });

  final String exerciseName;
  final String category;
  final double durationMinutes;
  final double metValue;
  final double estimatedKcal;
  final double? weightKg;
  final int? sets;
  final int? reps;
}

abstract final class ExerciseParser {
  static final RegExp _splitRegex = RegExp(
    r'\s*(?:,|\+|&|\band\b|\bdan\b)\s*',
    caseSensitive: false,
  );

  // Matches "30 mins running", "15 min stretching", "1 hour cycling", "45 menit lari"
  static final RegExp _durationRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(min|mins|minute|minutes|menit|hr|hrs|hour|hours|jam)\b',
    caseSensitive: false,
  );

  // Matches strength notation like "12x3" or "3x12" or "3 sets of 12"
  static final RegExp _setsRepsRegex = RegExp(
    r'(\d+)\s*[x×]\s*(\d+)',
    caseSensitive: false,
  );

  static final RegExp _weightRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(kg|lbs|lb)\b',
    caseSensitive: false,
  );

  /// Local MET table (Compendium of Physical Activities, English + Indonesian).
  static const Map<String, double> metTable = {
    'running': 9.8,
    'run': 9.8,
    'lari': 9.8,
    'jogging': 7.0,
    'jog': 7.0,
    'walking': 3.5,
    'walk': 3.5,
    'jalan': 3.5,
    'jalan kaki': 3.5,
    'cycling': 7.5,
    'bike': 7.5,
    'sepeda': 7.5,
    'bersepeda': 7.5,
    'swimming': 8.0,
    'swim': 8.0,
    'renang': 8.0,
    'berenang': 8.0,
    'stretching': 2.3,
    'stretch': 2.3,
    'peregangan': 2.3,
    'yoga': 3.0,
    'hiit': 8.5,
    'jump rope': 11.0,
    'skipping': 11.0,
    'badminton': 5.5,
    'bulutangkis': 5.5,
    'futsal': 8.0,
    'football': 8.0,
    'soccer': 8.0,
    'basketball': 6.5,
    'basket': 6.5,
    'push up': 5.0,
    'pushup': 5.0,
    'pull up': 6.0,
    'pullup': 6.0,
    'plank': 3.8,
    'squat': 5.0,
    'deadlift': 6.0,
    'bench press': 5.0,
    'curl': 4.5,
    'curls': 4.5,
    'bicep curl': 4.5,
    'dumbbell': 5.0,
    'weightlifting': 5.0,
    'gym': 5.0,
    'workout': 5.0,
    'latihan': 5.0,
  };

  /// Returns true if the input clearly looks like an exercise/workout log
  /// rather than a food log.
  static bool looksLikeExercise(String input) {
    final lower = input.toLowerCase();
    if (_setsRepsRegex.hasMatch(lower)) return true;
    if (_durationRegex.hasMatch(lower)) {
      for (final key in metTable.keys) {
        if (lower.contains(key)) return true;
      }
    }
    return false;
  }

  /// Parses an exercise string into one or more [ParsedExerciseItem]s.
  /// Formula: kcal = MET * bodyWeightKg * (durationMinutes / 60).
  static List<ParsedExerciseItem> parse(
    String input, {
    required double bodyWeightKg,
  }) {
    final safeWeight = bodyWeightKg > 20 ? bodyWeightKg : 70.0;
    final segments = input
        .split(_splitRegex)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final results = <ParsedExerciseItem>[];
    for (final seg in segments) {
      final item = _parseSegment(seg, safeWeight);
      if (item != null) results.add(item);
    }
    return results;
  }

  static ParsedExerciseItem? _parseSegment(String segment, double bodyKg) {
    var working = segment;
    final srMatch = _setsRepsRegex.firstMatch(working);

    if (srMatch != null) {
      final a = int.parse(srMatch.group(1)!);
      final b = int.parse(srMatch.group(2)!);
      // Convention: "12x3" -> 12 reps x 3 sets; "3x12" -> 3 sets x 12 reps
      final int reps = a >= b ? a : b;
      final int sets = a >= b ? b : a;
      working = working.replaceRange(srMatch.start, srMatch.end, ' ');

      double? loadKg;
      final wMatch = _weightRegex.firstMatch(working);
      if (wMatch != null) {
        final raw = double.tryParse(wMatch.group(1)!.replaceAll(',', '.'));
        final unit = wMatch.group(2)!.toLowerCase();
        if (raw != null) {
          loadKg = (unit == 'lb' || unit == 'lbs') ? raw / 2.20462 : raw;
        }
        working = working.replaceRange(wMatch.start, wMatch.end, ' ');
      }

      final name = _cleanName(working, fallback: 'Strength training');
      final met = _lookupMet(name, fallback: 5.0);
      // Estimate duration: ~3s per rep + 60s rest per set
      final estMinutes = ((sets * reps * 3.0) + (sets * 60.0)) / 60.0;
      final kcal = met * bodyKg * (estMinutes / 60.0);

      return ParsedExerciseItem(
        exerciseName: name,
        category: 'strength',
        durationMinutes: estMinutes,
        metValue: met,
        estimatedKcal: kcal,
        weightKg: loadKg,
        sets: sets,
        reps: reps,
      );
    }

    final dMatch = _durationRegex.firstMatch(working);
    if (dMatch != null) {
      final rawDur =
          double.tryParse(dMatch.group(1)!.replaceAll(',', '.')) ?? 0;
      final unit = dMatch.group(2)!.toLowerCase();
      final minutes =
          (unit.startsWith('h') || unit == 'jam') ? rawDur * 60.0 : rawDur;
      working = working.replaceRange(dMatch.start, dMatch.end, ' ');
      final name = _cleanName(working, fallback: 'Exercise');
      final met = _lookupMet(name, fallback: 4.5);
      final kcal = met * bodyKg * (minutes / 60.0);

      return ParsedExerciseItem(
        exerciseName: name,
        category: 'cardio',
        durationMinutes: minutes,
        metValue: met,
        estimatedKcal: kcal,
      );
    }

    return null;
  }

  static double _lookupMet(String name, {required double fallback}) {
    final lower = name.toLowerCase();
    for (final entry in metTable.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return fallback;
  }

  static String _cleanName(String raw, {required String fallback}) {
    final cleaned = raw
        .replaceAll(RegExp(r'\b(of|for|with|dengan|selama)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}
