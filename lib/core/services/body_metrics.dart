import 'dart:math' as math;

class BodyFatEstimate {
  const BodyFatEstimate({
    required this.midpoint,
    required this.low,
    required this.high,
    required this.fromMeasurements,
  });

  final double midpoint;
  final double low;
  final double high;
  final bool fromMeasurements;

  String get rangeText => '${low.round()}–${high.round()}%';
}

/// Deterministic, male-only body math (runs 100% locally on the phone).
abstract final class BodyMetrics {
  static double? calculateBmi({
    required double? weightKg,
    required double? heightCm,
  }) {
    if (weightKg == null || heightCm == null || weightKg <= 0 || heightCm <= 0) {
      return null;
    }
    final m = heightCm / 100.0;
    return weightKg / (m * m);
  }

  /// Indonesian Kemenkes BMI categories.
  static String kemenkesCategory(double bmi) {
    if (bmi < 17.0) return 'Sangat kurus';
    if (bmi <= 18.4) return 'Kurus';
    if (bmi <= 25.0) return 'Normal';
    if (bmi <= 27.0) return 'Gemuk';
    return 'Obesitas';
  }

  /// Returns 0..4 index matching the 5 Kemenkes bands.
  static int kemenkesBandIndex(double bmi) {
    if (bmi < 17.0) return 0;
    if (bmi <= 18.4) return 1;
    if (bmi <= 25.0) return 2;
    if (bmi <= 27.0) return 3;
    return 4;
  }

  /// Normalized 0..1 marker position along the 5-band Kemenkes BMI scale (14..32).
  static double bmiScaleMarkerFraction(double bmi) {
    return ((bmi - 14.0) / (32.0 - 14.0)).clamp(0.0, 1.0);
  }

  /// US Navy male body fat formula (all inputs in cm), shown as ±3 points.
  /// Returns null if waist <= neck or any input is invalid.
  static BodyFatEstimate? usNavyMale({
    required double waistCm,
    required double neckCm,
    required double heightCm,
  }) {
    if (waistCm <= neckCm || heightCm <= 0 || neckCm <= 0) return null;
    final logDiff = math.log(waistCm - neckCm) / math.ln10;
    final logHeight = math.log(heightCm) / math.ln10;
    final denom = 1.0324 - 0.19077 * logDiff + 0.15456 * logHeight;
    if (denom <= 0) return null;
    final bf = (495.0 / denom) - 450.0;
    if (bf.isNaN || bf.isInfinite) return null;

    final clampedMid = bf.clamp(3.0, 50.0);
    return BodyFatEstimate(
      midpoint: clampedMid,
      low: (clampedMid - 3.0).clamp(3.0, 48.0),
      high: (clampedMid + 3.0).clamp(5.0, 52.0),
      fromMeasurements: true,
    );
  }

  /// Fallback male body fat estimate from BMI + age (when no measurements exist),
  /// shown as a wider ±5 point range.
  static BodyFatEstimate? fromBmiAndAge({
    required double? bmi,
    required int? ageYears,
  }) {
    if (bmi == null ||
        !bmi.isFinite ||
        bmi <= 0 ||
        ageYears == null ||
        ageYears <= 0) {
      return null;
    }
    final bf = (1.20 * bmi) + (0.23 * ageYears) - 16.2;
    final clampedMid = bf.clamp(5.0, 50.0);
    return BodyFatEstimate(
      midpoint: clampedMid,
      low: (clampedMid - 5.0).clamp(3.0, 46.0),
      high: (clampedMid + 5.0).clamp(8.0, 55.0),
      fromMeasurements: false,
    );
  }

  static int? ageFromBirthDate(String? birthDateIso) {
    if (birthDateIso == null || birthDateIso.isEmpty) return null;
    final dob = DateTime.tryParse(birthDateIso);
    if (dob == null) return null;
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age > 0 ? age : null;
  }

  /// ACE-aligned 5 male body fat stages:
  ///   Stage 1: <14%
  ///   Stage 2: 14–17%
  ///   Stage 3: 18–24%
  ///   Stage 4: 25–29%
  ///   Stage 5: >=30%
  /// Returns 1-based stage numbers overlapping [low, high].
  static List<int> stagesForRange(double low, double high) {
    if (!low.isFinite || !high.isFinite) return [3];
    const bounds = <(int, double, double)>[
      (1, 0, 14.0),
      (2, 14.0, 18.0),
      (3, 18.0, 25.0),
      (4, 25.0, 30.0),
      (5, 30.0, 100.0),
    ];
    final covered = <int>[];
    for (final (stage, minB, maxB) in bounds) {
      final overlaps = stage == 5
          ? (high >= minB && low <= maxB)
          : (high >= minB && low < maxB);
      if (overlaps) {
        covered.add(stage);
      }
    }
    return covered.isEmpty ? [3] : covered;
  }

  /// Reverse-estimates typical male waist & neck (cm) for a chosen visual stage (1..5)
  /// when the user doesn't have a measuring tape handy.
  /// Solved directly from the US Navy male formula so saving them reproduces the stage range.
  static ({double waistCm, double neckCm}) estimateMeasurementsForStage({
    required int stage,
    required double heightCm,
  }) {
    final safeHeight = heightCm > 100 ? heightCm : 170.0;
    const midpoints = <int, double>{
      1: 11.0,
      2: 15.5,
      3: 21.0,
      4: 27.0,
      5: 34.0,
    };
    final targetBf = midpoints[stage.clamp(1, 5)] ?? 21.0;
    final neckCm = (0.215 * safeHeight + (stage - 2) * 1.1).clamp(32.0, 48.0);
    final logH = math.log(safeHeight) / math.ln10;
    final logDiff =
        (1.0324 + 0.15456 * logH - (495.0 / (targetBf + 450.0))) / 0.19077;
    final diff = math.pow(10.0, logDiff).toDouble().clamp(15.0, 120.0);
    final waistCm = neckCm + diff;
    return (
      waistCm: double.parse(waistCm.toStringAsFixed(1)),
      neckCm: double.parse(neckCm.toStringAsFixed(1)),
    );
  }
}
