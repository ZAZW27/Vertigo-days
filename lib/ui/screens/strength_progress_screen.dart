import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class StrengthProgressScreen extends StatefulWidget {
  const StrengthProgressScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<StrengthProgressScreen> createState() => _StrengthProgressScreenState();
}

class _StrengthProgressScreenState extends State<StrengthProgressScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  List<ExerciseSet> _allSets = [];
  String? _selectedExercise;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sets = await _repo.getAllStrengthSets();
    if (!mounted) return;
    final names = sets.map((s) => s.exerciseName).toSet().toList();
    setState(() {
      _allSets = sets;
      _selectedExercise = names.isNotEmpty ? names.first : null;
    });
  }

  double _volume(ExerciseSet s) {
    final w = s.weightKg ?? 1.0;
    final reps = s.reps ?? 1;
    final sets = s.sets ?? 1;
    return w * reps * sets;
  }

  @override
  Widget build(BuildContext context) {
    final exerciseNames = _allSets.map((s) => s.exerciseName).toSet().toList();
    final filtered = _selectedExercise == null
        ? <ExerciseSet>[]
        : _allSets
            .where((s) => s.exerciseName == _selectedExercise)
            .toList();

    final latest = filtered.isNotEmpty ? filtered.last : null;
    final bestVolume = filtered.isEmpty
        ? 0.0
        : filtered.map(_volume).reduce(math.max);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Strength Progress'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (exerciseNames.isEmpty)
                    const RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'No strength workouts yet',
                            style: RemahTypography.bodyStrong,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Log strength workouts in Diary (e.g. "curls 6 kg 12x3") to track your weight and total volume (kg × reps × sets) over time.',
                            style: RemahTypography.label,
                          ),
                        ],
                      ),
                    )
                  else ...[
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: exerciseNames.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final name = exerciseNames[idx];
                          final active = name == _selectedExercise;
                          return GestureDetector(
                            onTap: () =>
                                setState(() => _selectedExercise = name),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? RemahColors.accent
                                    : RemahColors.dayFill,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                name,
                                style: RemahTypography.label.copyWith(
                                  color: RemahColors.text,
                                  fontWeight: active
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: RemahSurfaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Latest Load',
                                    style: RemahTypography.label),
                                const SizedBox(height: 4),
                                Text(
                                  latest?.weightKg != null
                                      ? '${latest!.weightKg!.toStringAsFixed(1)} kg'
                                      : 'Bodyweight',
                                  style: RemahTypography.display
                                      .copyWith(fontSize: 22),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RemahSurfaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Best Volume',
                                    style: RemahTypography.label),
                                const SizedBox(height: 4),
                                Text(
                                  '${bestVolume.round()} kg',
                                  style: RemahTypography.display
                                      .copyWith(fontSize: 22),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Volume trend (kg × reps × sets)',
                            style: RemahTypography.bodyStrong,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 110,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _VolumeChartPainter(
                                values: filtered.map(_volume).toList(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'History',
                      style: RemahTypography.bodyStrong
                          .copyWith(color: RemahColors.text),
                    ),
                    const SizedBox(height: 6),
                    ...filtered.reversed.map(
                      (s) => Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${s.weightKg != null ? '${s.weightKg!.toStringAsFixed(1)} kg · ' : ''}${s.reps ?? 0} reps × ${s.sets ?? 0} sets',
                              style: RemahTypography.bodyStrong
                                  .copyWith(color: RemahColors.text),
                            ),
                            subtitle: Text(
                              DateFormat('EEE, d MMM · HH:mm')
                                  .format(s.loggedAt),
                              style: RemahTypography.label
                                  .copyWith(color: RemahColors.text64),
                            ),
                            trailing: RemahNutrientChip(
                              label: 'Vol ${_volume(s).round()} kg',
                              highlighted: true,
                            ),
                          ),
                          const Divider(),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VolumeChartPainter extends CustomPainter {
  const _VolumeChartPainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = math.max(1.0, maxV - minV);

    final linePaint = Paint()
      ..color = RemahColors.accent
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()..color = RemahColors.onSurface;

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : 8 + (size.width - 16) * (i / (values.length - 1));
      final y = 10 + (size.height - 20) * (1 - (values[i] - minV) / span);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (values.length >= 2) {
      canvas.drawPath(path, linePaint);
    }
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : 8 + (size.width - 16) * (i / (values.length - 1));
      final y = 10 + (size.height - 20) * (1 - (values[i] - minV) / span);
      canvas.drawCircle(Offset(x, y), 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _VolumeChartPainter old) => old.values != values;
}
