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

  // Matches distance cardio like "5km", "5 km", "2.5 miles", "1500m"
  static final RegExp _distanceRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(km|kilometer|kilometers|kilometre|kilometres|mi|mile|miles|m|meter|meters)\b',
    caseSensitive: false,
  );

  // Matches strength notation like "12x3" or "3x12"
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
    'ran': 9.8,
    'lari': 9.8,
    'jogging': 7.0,
    'jogged': 7.0,
    'jog': 7.0,
    'walking': 3.5,
    'walked': 3.5,
    'walk': 3.5,
    'jalan kaki': 3.5,
    'jalan': 3.5,
    'cycling': 7.5,
    'cycled': 7.5,
    'biked': 7.5,
    'bike': 7.5,
    'bersepeda': 7.5,
    'sepeda': 7.5,
    'swimming': 8.0,
    'swam': 8.0,
    'swim': 8.0,
    'berenang': 8.0,
    'renang': 8.0,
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
    'push ups': 5.0,
    'push up': 5.0,
    'pushups': 5.0,
    'pushup': 5.0,
    'pull ups': 6.0,
    'pull up': 6.0,
    'pullups': 6.0,
    'pullup': 6.0,
    'chin ups': 6.0,
    'chin up': 6.0,
    'chinups': 6.0,
    'lateral raises': 4.5,
    'lateral raise': 4.5,
    'laterals': 4.5,
    'shoulder press': 5.0,
    'overhead press': 5.0,
    'dips': 5.5,
    'lunges': 5.0,
    'sit ups': 4.5,
    'sit up': 4.5,
    'situps': 4.5,
    'crunches': 4.0,
    'plank': 3.8,
    'squats': 5.0,
    'squat': 5.0,
    'deadlift': 6.0,
    'deadlifts': 6.0,
    'bench press': 5.0,
    'rows': 5.0,
    'row': 5.0,
    'bicep curls': 4.5,
    'bicep curl': 4.5,
    'tricep': 4.5,
    'curls': 4.5,
    'curl': 4.5,
    'dumbbell': 5.0,
    'barbell': 5.5,
    'weightlifting': 5.0,
    'gym': 5.0,
    'workout': 5.0,
    'latihan': 5.0,
    'cardio': 7.0,
    'kardio': 7.0,
    'exercise': 5.0,
    'olahraga': 5.0,
    'treadmill': 8.0,
    'elliptical': 5.5,
    'rowing': 7.0,
    'hiking': 6.0,
    'hike': 6.0,
    'sprint': 11.5,
    'sprinting': 11.5,
    'boxing': 7.8,
    'muay thai': 8.0,
    'pilates': 3.5,
    'zumba': 6.5,
    'aerobics': 6.5,
    'calisthenics': 5.5,
    'burpees': 8.0,
    'jumping jacks': 8.0,
    'stairs': 8.0,
    'stairmaster': 8.0,
  };

  /// Returns true if the input clearly looks like an exercise/workout log
  /// rather than a food log.
  static bool looksLikeExercise(String input) {
    final lower = input.toLowerCase();
    if (_setsRepsRegex.hasMatch(lower)) return true;
    final distMatch = _distanceRegex.firstMatch(lower);
    if (distMatch != null) {
      final unit = distMatch.group(2)!.toLowerCase();
      // km / miles are never food units
      if (unit.startsWith('km') ||
          unit.startsWith('kilo') ||
          unit.startsWith('mi')) {
        return true;
      }
      for (final key in metTable.keys) {
        if (lower.contains(key)) return true;
      }
    }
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

    final parsedSlots = List<ParsedExerciseItem?>.filled(segments.length, null);
    ParsedExerciseItem? lastStrength;

    // Pass 1: parse explicit strength, duration, or distance segments,
    // carrying forward sets/reps to trailing sibling exercises (e.g. "20x10 push ups, pull ups, laterals").
    for (var i = 0; i < segments.length; i++) {
      final item = _parseSegment(
        segments[i],
        safeWeight,
        inheritedStrength: lastStrength,
      );
      parsedSlots[i] = item;
      if (item != null && item.category == 'strength') {
        lastStrength = item;
      }
    }

    // Pass 2: if an unparsed segment preceded a strength segment (e.g. "push ups, pull ups 12x4"),
    // allow it to inherit from the next strength segment if it matches a known exercise.
    for (var i = segments.length - 1; i >= 0; i--) {
      if (parsedSlots[i] != null) continue;
      ParsedExerciseItem? nextStrength;
      for (var j = i + 1; j < segments.length; j++) {
        if (parsedSlots[j]?.category == 'strength') {
          nextStrength = parsedSlots[j];
          break;
        }
      }
      if (nextStrength != null && _looksLikeKnownExerciseName(segments[i])) {
        parsedSlots[i] = _parseSegment(
          segments[i],
          safeWeight,
          inheritedStrength: nextStrength,
        );
      }
    }

    return parsedSlots.whereType<ParsedExerciseItem>().toList();
  }

  static bool _looksLikeKnownExerciseName(String text) {
    final lower = text.toLowerCase();
    for (final key in metTable.keys) {
      if (lower.contains(key)) return true;
    }
    return false;
  }

  static ParsedExerciseItem? _parseSegment(
    String segment,
    double bodyKg, {
    ParsedExerciseItem? inheritedStrength,
  }) {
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
      final kcal = (met * bodyKg * (estMinutes / 60.0)).roundToDouble();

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
      final kcal = (met * bodyKg * (minutes / 60.0)).roundToDouble();

      return ParsedExerciseItem(
        exerciseName: name,
        category: 'cardio',
        durationMinutes: minutes,
        metValue: met,
        estimatedKcal: kcal,
      );
    }

    // Distance-based cardio (e.g. "ran 5km in the afternoon", "walked 3 miles", "swam 1000m")
    final distMatch = _distanceRegex.firstMatch(working);
    if (distMatch != null) {
      final rawDist =
          double.tryParse(distMatch.group(1)!.replaceAll(',', '.')) ?? 0;
      final unit = distMatch.group(2)!.toLowerCase();
      if (rawDist > 0) {
        final double km = switch (unit) {
          'm' || 'meter' || 'meters' => rawDist / 1000.0,
          'mi' || 'mile' || 'miles' => rawDist * 1.60934,
          _ => rawDist,
        };
        working = working.replaceRange(distMatch.start, distMatch.end, ' ');
        final rawName = _cleanName(working, fallback: 'Running');
        final lowerName = rawName.toLowerCase();
        final double minPerKm;
        final String displayActivity;
        if (lowerName.contains('walk') || lowerName.contains('jalan')) {
          minPerKm = 12.0; // ~5 km/h
          displayActivity = 'Walking';
        } else if (lowerName.contains('cycl') ||
            lowerName.contains('bike') ||
            lowerName.contains('sepeda')) {
          minPerKm = 3.0; // ~20 km/h
          displayActivity = 'Cycling';
        } else if (lowerName.contains('swim') ||
            lowerName.contains('swam') ||
            lowerName.contains('renang')) {
          minPerKm = 25.0; // ~2.4 km/h
          displayActivity = 'Swimming';
        } else if (lowerName.contains('jog')) {
          minPerKm = 7.5; // ~8 km/h
          displayActivity = 'Jogging';
        } else if (lowerName.contains('hike') || lowerName.contains('hiking')) {
          minPerKm = 15.0; // ~4 km/h
          displayActivity = 'Hiking';
        } else if (lowerName.contains('cardio') || lowerName.contains('kardio')) {
          minPerKm = 7.5; // ~8 km/h general cardio pace
          displayActivity = 'Cardio';
        } else {
          minPerKm = 6.0; // ~10 km/h running
          displayActivity = 'Running';
        }
        final minutes = km * minPerKm;
        final met = _lookupMet(displayActivity, fallback: 9.8);
        final kcal = (met * bodyKg * (minutes / 60.0)).roundToDouble();
        final distLabel =
            km == km.roundToDouble() ? '${km.round()} km' : '${km.toStringAsFixed(1)} km';

        return ParsedExerciseItem(
          exerciseName: '$displayActivity ($distLabel)',
          category: 'cardio',
          durationMinutes: minutes,
          metValue: met,
          estimatedKcal: kcal,
        );
      }
    }

    // Sibling strength exercise inheriting sets×reps from a previous segment
    // (e.g. "20x10 push ups, pull ups, laterals")
    if (inheritedStrength != null &&
        inheritedStrength.sets != null &&
        inheritedStrength.reps != null) {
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
      final name = _cleanName(working, fallback: '');
      if (name.isNotEmpty) {
        final sets = inheritedStrength.sets!;
        final reps = inheritedStrength.reps!;
        final met = _lookupMet(name, fallback: 5.0);
        final estMinutes = ((sets * reps * 3.0) + (sets * 60.0)) / 60.0;
        final kcal = (met * bodyKg * (estMinutes / 60.0)).roundToDouble();
        return ParsedExerciseItem(
          exerciseName: name,
          category: 'strength',
          durationMinutes: estMinutes,
          metValue: met,
          estimatedKcal: kcal,
          weightKg: loadKg ?? inheritedStrength.weightKg,
          sets: sets,
          reps: reps,
        );
      }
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
        .replaceAll(
          RegExp(
            r'\b(in\s+the\s+morning|in\s+the\s+afternoon|in\s+the\s+evening|at\s+night|'
            r'this\s+morning|this\s+afternoon|this\s+evening|tonight|today|yesterday|'
            r'tadi\s+pagi|tadi\s+siang|tadi\s+sore|tadi\s+malam|tadi|'
            r'another|also|then|did|more|some|lagi|baru\s+aja|aku|saya|'
            r'of|for|with|dengan|selama)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}
