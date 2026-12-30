import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/body_metrics.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/body_detail_screen.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class WeightScreen extends StatefulWidget {
  const WeightScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<WeightScreen> createState() => _WeightScreenState();
}

class _WeightScreenState extends State<WeightScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  int _rangeIndex = 1; // 0=Week, 1=Month, 2=Year, 3=All time
  List<Weight> _allWeights = [];
  UserSetting? _settings;
  Measurement? _latestMeasurement;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final weights = await _repo.getWeights();
    final settings = await widget.db.getSettings();
    final measurement = await _repo.getLatestMeasurement();
    if (!mounted) return;
    setState(() {
      _allWeights = weights;
      _settings = settings;
      _latestMeasurement = measurement;
    });
  }

  List<Weight> get _filteredWeights {
    if (_allWeights.isEmpty) return [];
    final now = DateTime.now();
    final cutoff = switch (_rangeIndex) {
      0 => now.subtract(const Duration(days: 7)),
      1 => now.subtract(const Duration(days: 30)),
      2 => now.subtract(const Duration(days: 365)),
      _ => DateTime(1970),
    };
    return _allWeights.where((w) => !w.recordedAt.isBefore(cutoff)).toList();
  }

  Future<void> _openAddOrEditWeight({Weight? existing}) async {
    final saved = await showModalBottomSheet<_WeightSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _WeightEntrySheet(
        initialWeight: existing?.weightKg ?? _allWeights.firstOrNull?.weightKg,
        initialDate: existing?.recordedAt ?? DateTime.now(),
        isEdit: existing != null,
      ),
    );
    if (saved == null) return;
    if (existing != null) {
      await _repo.updateWeight(existing.id, saved.weightKg, saved.recordedAt);
    } else {
      await _repo.addWeight(saved.weightKg, recordedAt: saved.recordedAt);
    }
    _load();
  }

  Future<void> _editTargetWeight() async {
    final saved = await showModalBottomSheet<_WeightSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _WeightEntrySheet(
        initialWeight: _settings?.targetWeightKg ?? 65.0,
        initialDate: DateTime.now(),
        isEdit: true,
        targetOnly: true,
      ),
    );
    if (saved == null) return;
    await _repo.updateSettings(
      UserSettingsCompanion(targetWeightKg: Value(saved.weightKg)),
    );
    _load();
  }

  String _kemenkesBand(double bmi) {
    if (bmi < 17.0) return 'Sangat kurus';
    if (bmi < 18.5) return 'Kurus';
    if (bmi <= 25.0) return 'Normal';
    if (bmi <= 27.0) return 'Gemuk';
    return 'Obesitas';
  }

  @override
  Widget build(BuildContext context) {
    final latest = _allWeights.firstOrNull;
    final target = _settings?.targetWeightKg;
    final heightCm = _settings?.heightCm;
    final filtered = _filteredWeights;

    // Delta over selected period
    String deltaText = '— kg';
    if (filtered.length >= 2) {
      final diff = filtered.first.weightKg - filtered.last.weightKg;
      final sign = diff > 0 ? '+' : '';
      deltaText = '$sign${diff.toStringAsFixed(1)} kg';
    }

    // Live BMI & body fat range for the Body card (Screen 30)
    String bodySubtitle = 'Add weight & height to see BMI & body fat';
    final bmi = BodyMetrics.calculateBmi(
      weightKg: latest?.weightKg,
      heightCm: heightCm,
    );
    if (bmi != null) {
      final bf = (_latestMeasurement != null && heightCm != null)
          ? BodyMetrics.usNavyMale(
              waistCm: _latestMeasurement!.waistCm,
              neckCm: _latestMeasurement!.neckCm,
              heightCm: heightCm,
            )
          : BodyMetrics.fromBmiAndAge(
              bmi: bmi,
              ageYears: BodyMetrics.ageFromBirthDate(_settings?.birthDate),
            );
      final bfPart = bf != null ? ' · Est. ${bf.rangeText}' : '';
      bodySubtitle =
          'BMI ${bmi.toStringAsFixed(1)} (${BodyMetrics.kemenkesCategory(bmi)})$bfPart';
    }

    return Column(
      children: [
        RemahPageHeader(
          title: 'Weight Tracker',
          showBack: false,
          trailing: RemahTapScale(
            onTap: () => _openAddOrEditWeight(),
            haptic: true,
            scale: 0.92,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: RemahColors.accent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 20,
                color: RemahColors.text,
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Current Weight',
                              style: RemahTypography.label),
                          const SizedBox(height: 4),
                          Text(
                            latest != null
                                ? '${latest.weightKg.toStringAsFixed(1)} kg'
                                : '— kg',
                            style: RemahTypography.display.copyWith(fontSize: 24),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RemahSurfaceCard(
                      onTap: _editTargetWeight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Target Weight',
                              style: RemahTypography.label),
                          const SizedBox(height: 4),
                          Text(
                            target != null
                                ? '${target.toStringAsFixed(1)} kg'
                                : 'Tap to set',
                            style: RemahTypography.display.copyWith(
                              fontSize: target != null ? 24 : 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Screen 30: Body card on Weight screen
              RemahSurfaceCard(
                onTap: () async {
                  await Navigator.of(context).push(
                    RemahPageRoute(
                      builder: (_) => BodyDetailScreen(db: widget.db),
                    ),
                  );
                  _load();
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Body', style: RemahTypography.bodyStrong),
                          const SizedBox(height: 4),
                          Text(bodySubtitle, style: RemahTypography.label),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: RemahColors.onSurface72,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              RemahSegmentedControl(
                options: const ['Week', 'Month', 'Year', 'All time'],
                selectedIndex: _rangeIndex,
                onSelect: (i) => setState(() => _rangeIndex = i),
              ),
              const SizedBox(height: 12),
              RemahSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          const [
                            'Last 7 days',
                            'Last 30 days',
                            'Last 12 months',
                            'All time',
                          ][_rangeIndex],
                          style: RemahTypography.bodyStrong,
                        ),
                        Text(deltaText, style: RemahTypography.label),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 168,
                      width: double.infinity,
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                'Log your first weigh-in to see your trend',
                                style: RemahTypography.label,
                              ),
                            )
                          : CustomPaint(
                              painter: _WeightChartPainter(
                                points: filtered.reversed.toList(),
                                targetKg: target,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Weight Entries',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.text,
                ),
              ),
              const SizedBox(height: 8),
              if (_allWeights.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No weight entries yet',
                      style: RemahTypography.label.copyWith(
                        color: RemahColors.text64,
                      ),
                    ),
                  ),
                )
              else
                ..._allWeights.map(
                  (w) => Dismissible(
                    key: ValueKey('weight-${w.id}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      decoration: BoxDecoration(
                        color: RemahColors.accent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: RemahColors.text,
                      ),
                    ),
                    onDismissed: (_) async {
                      setState(() {
                        _allWeights =
                            _allWeights.where((x) => x.id != w.id).toList();
                      });
                      await _repo.deleteWeight(w.id);
                      if (mounted) _load();
                    },
                    child: Column(
                      children: [
                        ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          title: Text(
                            '${w.weightKg.toStringAsFixed(1)} kg',
                            style: RemahTypography.number,
                          ),
                          subtitle: Text(
                            '${S.weekdayShort(w.recordedAt.weekday)}, ${DateFormat('d MMM · HH:mm').format(w.recordedAt)}',
                            style: RemahTypography.label.copyWith(
                              color: RemahColors.text64,
                            ),
                          ),
                          trailing: IconButton(
                            onPressed: () => _openAddOrEditWeight(existing: w),
                            icon: const Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: RemahColors.text64,
                            ),
                          ),
                        ),
                        const Divider(),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter({
    required this.points,
    this.targetKg,
  });

  final List<Weight> points;
  final double? targetKg;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 32.0;
    const rightPad = 8.0;
    const topPad = 12.0;
    const bottomPad = 22.0;

    final chartW = size.width - leftPad - rightPad;
    final chartH = size.height - topPad - bottomPad;

    final allVals = [
      ...points.map((p) => p.weightKg),
      ?targetKg,
    ];
    final minRaw = allVals.reduce(math.min);
    final maxRaw = allVals.reduce(math.max);
    final pad = math.max(1.0, (maxRaw - minRaw) * 0.25);
    final minY = (minRaw - pad).floorToDouble();
    final maxY = (maxRaw + pad).ceilToDouble();
    final spanY = math.max(1.0, maxY - minY);

    double yFor(double v) => topPad + chartH * (1 - ((v - minY) / spanY));

    // Faint horizontal grid lines + Y labels
    final gridPaint = Paint()
      ..color = RemahColors.onSurface10
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final val = minY + spanY * (i / 3);
      final y = yFor(val);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: val.round().toString(),
          style: RemahTypography.caption.copyWith(fontSize: 10.5),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    // Dashed Target line (#C7A74F)
    if (targetKg != null) {
      final ty = yFor(targetKg!);
      final targetPaint = Paint()
        ..color = RemahColors.accent
        ..strokeWidth = 1.4;
      for (double x = leftPad; x < size.width - rightPad; x += 10) {
        canvas.drawLine(
          Offset(x, ty),
          Offset(math.min(x + 5, size.width - rightPad), ty),
          targetPaint,
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: 'Target',
          style: RemahTypography.caption.copyWith(
            fontSize: 10.5,
            color: RemahColors.accent,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(size.width - rightPad - label.width, ty - label.height - 2),
      );
    }

    // Weight line (#F1EDD8) + 7px dots
    final linePaint = Paint()
      ..color = RemahColors.onSurface
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()..color = RemahColors.onSurface;

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1
          ? leftPad + chartW / 2
          : leftPad + chartW * (i / (points.length - 1));
      final y = yFor(points[i].weightKg);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (points.length >= 2) {
      canvas.drawPath(path, linePaint);
    }

    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1
          ? leftPad + chartW / 2
          : leftPad + chartW * (i / (points.length - 1));
      final y = yFor(points[i].weightKg);
      canvas.drawCircle(Offset(x, y), 3.5, dotPaint);
    }

    // First & last date labels on X axis
    if (points.isNotEmpty) {
      final firstLabel = DateFormat('d MMM').format(points.first.recordedAt);
      final tp1 = TextPainter(
        text: TextSpan(
          text: firstLabel,
          style: RemahTypography.caption.copyWith(fontSize: 10.5),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp1.paint(canvas, Offset(leftPad, size.height - tp1.height));

      if (points.length > 1) {
        final lastLabel = DateFormat('d MMM').format(points.last.recordedAt);
        final tp2 = TextPainter(
          text: TextSpan(
            text: lastLabel,
            style: RemahTypography.caption.copyWith(fontSize: 10.5),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp2.paint(
          canvas,
          Offset(size.width - rightPad - tp2.width, size.height - tp2.height),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WeightChartPainter old) =>
      old.points != points || old.targetKg != targetKg;
}

class _WeightSheetResult {
  const _WeightSheetResult({required this.weightKg, required this.recordedAt});

  final double weightKg;
  final DateTime recordedAt;
}

class _WeightEntrySheet extends StatefulWidget {
  const _WeightEntrySheet({
    this.initialWeight,
    required this.initialDate,
    this.isEdit = false,
    this.targetOnly = false,
  });

  final double? initialWeight;
  final DateTime initialDate;
  final bool isEdit;
  final bool targetOnly;

  @override
  State<_WeightEntrySheet> createState() => _WeightEntrySheetState();
}

class _WeightEntrySheetState extends State<_WeightEntrySheet> {
  late final TextEditingController _weightC = TextEditingController(
    text: widget.initialWeight != null
        ? widget.initialWeight!.toStringAsFixed(1)
        : '',
  );
  late DateTime _date = widget.initialDate;

  @override
  void dispose() {
    _weightC.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.targetOnly
        ? 'Target weight'
        : (widget.isEdit ? 'Edit weight' : 'Add weight');
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: RemahColors.onSurface10,
              borderRadius: BorderRadius.circular(14),
            ),
            child: TextField(
              controller: _weightC,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              style: RemahTypography.display.copyWith(fontSize: 24),
              cursorColor: RemahColors.accent,
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                labelText: 'Weight',
                labelStyle: RemahTypography.caption,
                suffixText: 'kg',
                suffixStyle: RemahTypography.bodyStrong,
              ),
            ),
          ),
          if (!widget.targetOnly) ...[
            const SizedBox(height: 10),
            RemahInputTile(
              label: 'Date',
              value: DateFormat('EEE, d MMM yyyy · HH:mm').format(_date),
              onTap: _pickDate,
            ),
          ],
          const SizedBox(height: 18),
          RemahPrimaryButton(
            label: 'Save',
            onPressed: () {
              final w =
                  double.tryParse(_weightC.text.trim().replaceAll(',', '.'));
              if (w != null && w > 0) {
                Navigator.of(context).pop(
                  _WeightSheetResult(weightKg: w, recordedAt: _date),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
