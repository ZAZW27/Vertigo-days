/// Classification of a diary chat sentence so food names containing exercise
/// words (e.g. "pre-workout drink", "isotonic for running") are never forced
/// into exercise, and ambiguous sentences prompt the user.
enum ExerciseIntent {
  food,
  exercise,
  ambiguous,
}

class DistanceActivityOption {
  const DistanceActivityOption({
    required this.name,
    required this.met,
    required this.defaultSpeedKmh,
  });

  final String name;
  final double met;
  final double defaultSpeedKmh;
}

/// 100% local, offline exercise parser & MET calorie estimator (zero AI).
///
/// Supports both cardio ("30 mins running and 15 mins stretching", "cycling 35km")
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
    this.distanceKm,
    this.speedKmh,
    this.needsClarification = false,
  });

  final String exerciseName;
  final String category;
  final double durationMinutes;
  final double metValue;
  final double estimatedKcal;
  final double? weightKg;
  final int? sets;
  final int? reps;
  final double? distanceKm;
  final double? speedKmh;
  final bool needsClarification;

  bool get isDistanceBased => distanceKm != null && distanceKm! > 0;
}

abstract final class ExerciseParser {
  static final RegExp _splitRegex = RegExp(
    r'\s*(?:(?<!\d),|,(?!\d)|\+|&|\band\b|\bdan\b|\bserta\b|\bthen\b)\s*',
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

  static const List<DistanceActivityOption> distanceActivities = [
    DistanceActivityOption(name: 'Running', met: 9.8, defaultSpeedKmh: 10.0),
    DistanceActivityOption(name: 'Cycling', met: 7.5, defaultSpeedKmh: 20.0),
    DistanceActivityOption(name: 'Walking', met: 3.5, defaultSpeedKmh: 5.0),
    DistanceActivityOption(name: 'Jogging', met: 7.0, defaultSpeedKmh: 8.0),
    DistanceActivityOption(name: 'Hiking', met: 6.0, defaultSpeedKmh: 4.0),
    DistanceActivityOption(name: 'Swimming', met: 8.0, defaultSpeedKmh: 2.4),
  ];

  static final RegExp _foodProductCueRegex = RegExp(
    r'\b(pre[\s-]?workout|post[\s-]?workout|drink|drinks|minuman|isotonic|isotonik|'
    r'electrolyte|elektrolit|shake|smoothie|juice|jus|tea|teh|coffee|kopi|milk|susu|'
    r'bar|bars|gel|gels|snack|powder|bubuk|capsule|kapsul|supplement|suplemen|'
    r'vitamin|protein|whey|creatine|bcaa|oat|oats|bread|roti|rice|nasi|meal|makanan|food)\b',
    caseSensitive: false,
  );

  static final RegExp _casualExerciseVerbRegex = RegExp(
    r'\b(did|went|finished|worked\s+out|exercised|ran|jogged|walked|cycled|biked|swam|'
    r'cardio|kardio|olahraga|latihan|gym|workout)\b',
    caseSensitive: false,
  );

  static const Map<String, String> _canonicalNames = {
    'running': 'Running',
    'run': 'Running',
    'ran': 'Running',
    'lari': 'Running',
    'jogging': 'Jogging',
    'jogged': 'Jogging',
    'jog': 'Jogging',
    'walking': 'Walking',
    'walked': 'Walking',
    'walk': 'Walking',
    'jalan kaki': 'Walking',
    'jalan': 'Walking',
    'cycling': 'Cycling',
    'cycled': 'Cycling',
    'biked': 'Cycling',
    'bike': 'Cycling',
    'bersepeda': 'Cycling',
    'sepeda': 'Cycling',
    'swimming': 'Swimming',
    'swam': 'Swimming',
    'swim': 'Swimming',
    'berenang': 'Swimming',
    'renang': 'Swimming',
    'stretching': 'Stretching',
    'stretch': 'Stretching',
    'peregangan': 'Stretching',
    'yoga': 'Yoga',
    'hiit': 'HIIT',
    'jump rope': 'Jump rope',
    'skipping': 'Jump rope',
    'badminton': 'Badminton',
    'bulutangkis': 'Badminton',
    'futsal': 'Futsal',
    'football': 'Football',
    'soccer': 'Football',
    'basketball': 'Basketball',
    'basket': 'Basketball',
    'push ups': 'Push up',
    'push up': 'Push up',
    'pushups': 'Push up',
    'pushup': 'Push up',
    'pull ups': 'Pull up',
    'pull up': 'Pull up',
    'pullups': 'Pull up',
    'pullup': 'Pull up',
    'chin ups': 'Chin up',
    'chin up': 'Chin up',
    'chinups': 'Chin up',
    'lateral raises': 'Lateral raises',
    'lateral raise': 'Lateral raises',
    'laterals': 'Lateral raises',
    'shoulder press': 'Shoulder press',
    'overhead press': 'Overhead press',
    'dips': 'Dips',
    'lunges': 'Lunges',
    'sit ups': 'Sit up',
    'sit up': 'Sit up',
    'situps': 'Sit up',
    'crunches': 'Crunches',
    'plank': 'Plank',
    'squats': 'Squat',
    'squat': 'Squat',
    'deadlift': 'Deadlift',
    'deadlifts': 'Deadlift',
    'bench press': 'Bench press',
    'rows': 'Row',
    'row': 'Row',
    'bicep curls': 'Bicep curls',
    'bicep curl': 'Bicep curls',
    'tricep': 'Tricep',
    'curls': 'Curls',
    'curl': 'Curls',
    'dumbbell': 'Dumbbell',
    'barbell': 'Barbell',
    'weightlifting': 'Weightlifting',
    'gym': 'Gym',
    'workout': 'Workout',
    'latihan': 'Workout',
    'cardio': 'Cardio',
    'kardio': 'Cardio',
    'exercise': 'Exercise',
    'olahraga': 'Exercise',
    'treadmill': 'Treadmill',
    'elliptical': 'Elliptical',
    'rowing': 'Rowing',
    'hiking': 'Hiking',
    'hike': 'Hiking',
    'sprint': 'Sprint',
    'sprinting': 'Sprint',
    'boxing': 'Boxing',
    'muay thai': 'Muay Thai',
    'pilates': 'Pilates',
    'zumba': 'Zumba',
    'aerobics': 'Aerobics',
    'calisthenics': 'Calisthenics',
    'burpees': 'Burpees',
    'jumping jacks': 'Jumping jacks',
    'stairs': 'Stairs',
    'stairmaster': 'Stairmaster',
  };

  /// Precompiled whole-word MET matchers sorted longest-key-first so
  /// "crunches" never matches "run" and "rowing" never matches "row".
  static final List<({String key, double met, RegExp regex})> _metMatchers = () {
    final entries = metTable.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    return entries
        .map(
          (e) => (
            key: e.key,
            met: e.value,
            regex: RegExp(
              r'\b' + RegExp.escape(e.key) + r'\b',
              caseSensitive: false,
            ),
          ),
        )
        .toList(growable: false);
  }();

  static final RegExp _distWalkRegex =
      RegExp(r'\b(walk\w*|jalan(\s+kaki)?)\b', caseSensitive: false);
  static final RegExp _distCycleRegex =
      RegExp(r'\b(cycl\w*|bik\w*|bersepeda|sepeda)\b', caseSensitive: false);
  static final RegExp _distSwimRegex =
      RegExp(r'\b(swim\w*|swam|berenang|renang)\b', caseSensitive: false);
  static final RegExp _distJogRegex =
      RegExp(r'\b(jog\w*)\b', caseSensitive: false);
  static final RegExp _distHikeRegex =
      RegExp(r'\b(hik\w*)\b', caseSensitive: false);
  static final RegExp _distRunRegex =
      RegExp(r'\b(run|running|ran|lari|sprint\w*)\b', caseSensitive: false);

  static bool _hasExerciseKeyword(String text) {
    // Strip supplement names like "pre-workout" / "post-workout" before checking
    final cleaned = text
        .toLowerCase()
        .replaceAll(RegExp(r'\b(pre|post)[\s-]?workout\b'), ' ');
    for (final m in _metMatchers) {
      if (m.regex.hasMatch(cleaned)) {
        return true;
      }
    }
    return false;
  }

  /// Classifies a free-form diary input as food, exercise, or ambiguous.
  static ExerciseIntent classifyIntent(String input) {
    final lower = input.toLowerCase();
    final hasFoodCue = _foodProductCueRegex.hasMatch(lower);
    final hasExerciseWord = _hasExerciseKeyword(lower);
    final hasSetsReps = _setsRepsRegex.hasMatch(lower);
    final hasDuration = _durationRegex.hasMatch(lower);

    final distMatch = _distanceRegex.firstMatch(lower);
    bool hasKmOrMiles = false;
    bool hasMetersWithExercise = false;
    if (distMatch != null) {
      final unit = distMatch.group(2)!.toLowerCase();
      if (unit.startsWith('km') ||
          unit.startsWith('kilo') ||
          unit.startsWith('mi')) {
        hasKmOrMiles = true;
      } else if (hasExerciseWord) {
        hasMetersWithExercise = true;
      }
    }

    if (hasFoodCue) {
      // Pure food/supplement names like "pre-workout drink" -> food
      if (!hasExerciseWord && !hasSetsReps && !hasKmOrMiles && !hasDuration) {
        return ExerciseIntent.food;
      }
      // Contains both a food cue and an exercise signal (e.g. "isotonic for running")
      if (hasExerciseWord || hasSetsReps || hasKmOrMiles || hasDuration) {
        return ExerciseIntent.ambiguous;
      }
      return ExerciseIntent.food;
    }

    if (hasSetsReps ||
        hasKmOrMiles ||
        hasMetersWithExercise ||
        (hasDuration && hasExerciseWord)) {
      return ExerciseIntent.exercise;
    }

    if (hasExerciseWord && _casualExerciseVerbRegex.hasMatch(lower)) {
      return ExerciseIntent.exercise;
    }

    return ExerciseIntent.food;
  }

  /// Returns true if the input clearly looks like an exercise/workout log
  /// rather than a food log.
  static bool looksLikeExercise(String input) =>
      classifyIntent(input) == ExerciseIntent.exercise;

  /// Recomputes a distance-based exercise using an explicit activity and speed (km/h).
  static ParsedExerciseItem buildDistanceItem({
    required String activityName,
    required double distanceKm,
    required double speedKmh,
    required double bodyWeightKg,
    double? metOverride,
  }) {
    final safeKg = bodyWeightKg > 20 ? bodyWeightKg : 70.0;
    final safeSpeed = speedKmh > 0.5 ? speedKmh : 10.0;
    final hours = distanceKm / safeSpeed;
    final minutes = hours * 60.0;
    final met = metOverride ?? _lookupMet(activityName, fallback: 7.0);
    final kcal = (met * safeKg * hours).roundToDouble();
    return ParsedExerciseItem(
      exerciseName: activityName,
      category: 'cardio',
      durationMinutes: minutes,
      metValue: met,
      estimatedKcal: kcal,
      distanceKm: distanceKm,
      speedKmh: safeSpeed,
      needsClarification: false,
    );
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

    final results = parsedSlots.whereType<ParsedExerciseItem>().toList();
    if (results.isEmpty &&
        !_distanceRegex.hasMatch(input) &&
        !_durationRegex.hasMatch(input) &&
        !_setsRepsRegex.hasMatch(input) &&
        classifyIntent(input) == ExerciseIntent.exercise) {
      final fallbackName = _cleanName(input, fallback: 'Cardio');
      final met = _lookupMet(fallbackName, fallback: 6.0);
      results.add(
        ParsedExerciseItem(
          exerciseName: fallbackName,
          category: 'cardio',
          durationMinutes: 30,
          metValue: met,
          estimatedKcal: (met * safeWeight * 0.5).roundToDouble(),
          needsClarification: true,
        ),
      );
    }
    return results;
  }

  static bool _looksLikeKnownExerciseName(String text) =>
      _hasExerciseKeyword(text);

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
      final lowerName = name.toLowerCase();
      final isGeneric = lowerName == 'exercise' ||
          lowerName.contains('cardio') ||
          lowerName.contains('kardio') ||
          lowerName.contains('workout') ||
          lowerName.contains('olahraga') ||
          lowerName.contains('latihan');
      final met = _lookupMet(name, fallback: 5.0);
      final kcal = (met * bodyKg * (minutes / 60.0)).roundToDouble();

      return ParsedExerciseItem(
        exerciseName: name,
        category: 'cardio',
        durationMinutes: minutes,
        metValue: met,
        estimatedKcal: kcal,
        needsClarification: isGeneric,
      );
    }

    // Distance-based cardio (e.g. "cycling 35km", "ran 5km", "I did cardio for 50km today")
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
        final rawName = _cleanName(working, fallback: 'Cardio');
        final lowerName = rawName.toLowerCase();

        final double speedKmh;
        final String displayActivity;
        bool unclear = false;

        if (_distWalkRegex.hasMatch(lowerName)) {
          speedKmh = 5.0;
          displayActivity = 'Walking';
        } else if (_distCycleRegex.hasMatch(lowerName)) {
          speedKmh = 20.0;
          displayActivity = 'Cycling';
        } else if (_distSwimRegex.hasMatch(lowerName)) {
          speedKmh = 2.4;
          displayActivity = 'Swimming';
        } else if (_distJogRegex.hasMatch(lowerName)) {
          speedKmh = 8.0;
          displayActivity = 'Jogging';
        } else if (_distHikeRegex.hasMatch(lowerName)) {
          speedKmh = 4.0;
          displayActivity = 'Hiking';
        } else if (_distRunRegex.hasMatch(lowerName)) {
          speedKmh = 10.0;
          displayActivity = 'Running';
        } else {
          // Generic/unclear distance activity (e.g. "I did cardio for 50km today", "50km")
          speedKmh = 8.0;
          displayActivity = 'Cardio';
          unclear = true;
        }

        final hours = km / speedKmh;
        final minutes = hours * 60.0;
        final met = _lookupMet(displayActivity, fallback: 7.0);
        final kcal = (met * bodyKg * hours).roundToDouble();

        return ParsedExerciseItem(
          exerciseName: displayActivity,
          category: 'cardio',
          durationMinutes: minutes,
          metValue: met,
          estimatedKcal: kcal,
          distanceKm: km,
          speedKmh: speedKmh,
          needsClarification: unclear,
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
    for (final m in _metMatchers) {
      if (m.regex.hasMatch(lower)) return m.met;
    }
    return fallback;
  }

  static String _cleanName(String raw, {required String fallback}) {
    final lower = raw.toLowerCase();
    for (final m in _metMatchers) {
      if (m.regex.hasMatch(lower)) {
        return _canonicalNames[m.key] ?? fallback;
      }
    }
    final cleaned = raw
        .replaceAll(
          RegExp(
            r'\b(in\s+the\s+morning|in\s+the\s+afternoon|in\s+the\s+evening|at\s+night|'
            r'this\s+morning|this\s+afternoon|this\s+evening|tonight|today|yesterday|'
            r'tadi\s+pagi|tadi\s+siang|tadi\s+sore|tadi\s+malam|hari\s+ini|tadi|'
            r'i\s+did|melakukan|sebanyak|serta|dan|and|'
            r'another|also|then|did|more|some|lagi|baru\s+aja|aku|saya|gue|gw|i|'
            r'of|for|with|dengan|selama)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[,.;:!?]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}
