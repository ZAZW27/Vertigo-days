import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:remah/core/services/body_metrics.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/strength_progress_screen.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// ACE-aligned 5-stage male body fat reference ranges.
class BodyFatStage {
  const BodyFatStage({
    required this.stage,
    required this.label,
    required this.rangeText,
    required this.assetPath,
  });

  final int stage;
  final String label;
  final String rangeText;
  final String assetPath;
}

const List<BodyFatStage> kMaleBodyFatStages = [
  BodyFatStage(
    stage: 1,
    label: 'Stage 1',
    rangeText: '<14%',
    assetPath: 'assets/body_figures/male_stage_1.svg',
  ),
  BodyFatStage(
    stage: 2,
    label: 'Stage 2',
    rangeText: '14–17%',
    assetPath: 'assets/body_figures/male_stage_2.svg',
  ),
  BodyFatStage(
    stage: 3,
    label: 'Stage 3',
    rangeText: '18–24%',
    assetPath: 'assets/body_figures/male_stage_3.svg',
  ),
  BodyFatStage(
    stage: 4,
    label: 'Stage 4',
    rangeText: '25–29%',
    assetPath: 'assets/body_figures/male_stage_4.svg',
  ),
  BodyFatStage(
    stage: 5,
    label: 'Stage 5',
    rangeText: '≥30%',
    assetPath: 'assets/body_figures/male_stage_5.svg',
  ),
];

class BodyDetailScreen extends StatefulWidget {
  const BodyDetailScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<BodyDetailScreen> createState() => _BodyDetailScreenState();
}

class _BodyDetailScreenState extends State<BodyDetailScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  late final PageController _pageController;
  int _focusedStageIndex = 2; // Stage 3 default

  UserSetting? _settings;
  List<Weight> _weights = [];
  List<Measurement> _measurements = [];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      initialPage: _focusedStageIndex,
      viewportFraction: 0.38,
    );
    _load();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final weights = await _repo.getWeights();
    final measurements = await _repo.getMeasurements();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _weights = weights;
      _measurements = measurements;
    });

    // Center the carousel on the first covered stage
    final bf = _currentBodyFat;
    if (bf != null) {
      final stages = BodyMetrics.stagesForRange(bf.low, bf.high);
      final targetIdx = (stages.first - 1).clamp(0, 4);
      if (targetIdx != _focusedStageIndex && _pageController.hasClients) {
        setState(() => _focusedStageIndex = targetIdx);
        _pageController.animateToPage(
          targetIdx,
          duration: RemahMotion.medium,
          curve: RemahMotion.easeOut,
        );
      }
    }
  }

  double? get _currentBmi => BodyMetrics.calculateBmi(
        weightKg: _weights.firstOrNull?.weightKg,
        heightCm: _settings?.heightCm,
      );

  BodyFatEstimate? get _currentBodyFat {
    final latestM = _measurements.firstOrNull;
    final h = _settings?.heightCm;
    if (latestM != null && h != null && h > 0) {
      final navy = BodyMetrics.usNavyMale(
        waistCm: latestM.waistCm,
        neckCm: latestM.neckCm,
        heightCm: h,
      );
      if (navy != null) return navy;
    }
    return BodyMetrics.fromBmiAndAge(
      bmi: _currentBmi,
      ageYears: BodyMetrics.ageFromBirthDate(_settings?.birthDate),
    );
  }

  Future<void> _openMeasurementsSheet({
    double? presetWaist,
    double? presetNeck,
    String? presetNote,
  }) async {
    final latest = _measurements.firstOrNull;
    final result = await showModalBottomSheet<({double waist, double neck})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MeasurementsSheet(
        initialWaist: presetWaist ?? latest?.waistCm,
        initialNeck: presetNeck ?? latest?.neckCm,
        presetNote: presetNote,
      ),
    );
    if (result != null) {
      await _repo.addMeasurement(
        waistCm: result.waist,
        neckCm: result.neck,
      );
      await _load();
    }
  }

  Future<void> _estimateFromFocusedStage(BodyFatStage stage) async {
    final heightCm = _settings?.heightCm ?? 170.0;
    final est = BodyMetrics.estimateMeasurementsForStage(
      stage: stage.stage,
      heightCm: heightCm,
    );
    await _openMeasurementsSheet(
      presetWaist: est.waistCm,
      presetNeck: est.neckCm,
      presetNote:
          'Estimated from ${stage.label} (${stage.rangeText}) at ${heightCm.round()} cm — adjust if you measure later.',
    );
  }

  Future<void> _quickEditHeight() async {
    final result = await showDialog<double>(
      context: context,
      builder: (_) => _QuickHeightDialog(
        initialHeight: _settings?.heightCm ?? 170,
      ),
    );
    if (result != null && result > 0) {
      await _repo.updateSettings(
        UserSettingsCompanion(heightCm: Value(result)),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final focused = kMaleBodyFatStages[_focusedStageIndex];
    final bmi = _currentBmi;
    final bf = _currentBodyFat;
    final coveredStages = bf != null
        ? BodyMetrics.stagesForRange(bf.low, bf.high)
        : <int>[];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: 'Body',
              trailing: TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    RemahPageRoute(
                      builder: (_) => StrengthProgressScreen(db: widget.db),
                    ),
                  );
                },
                child: Text(
                  'Strength',
                  style: RemahTypography.bodyStrong.copyWith(
                    color: RemahColors.text,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  _buildBmiCard(bmi),
                  const SizedBox(height: 8),
                  _buildBodyFatCard(focused, bf, coveredStages),
                  const SizedBox(height: 8),
                  _buildTrendsCard(),
                  const SizedBox(height: 14),
                  RemahPrimaryButton(
                    label: _measurements.isEmpty
                        ? 'Add measurements'
                        : 'Update measurements',
                    onPressed: _openMeasurementsSheet,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBmiCard(double? bmi) {
    final w = _weights.firstOrNull?.weightKg;
    final h = _settings?.heightCm;
    final activeBand = bmi != null ? BodyMetrics.kemenkesBandIndex(bmi) : -1;
    final markerFrac =
        bmi != null ? BodyMetrics.bmiScaleMarkerFraction(bmi) : null;

    return RemahSurfaceCard(
      onTap: _quickEditHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('BMI', style: RemahTypography.bodyStrong),
              Text(
                '${w != null ? '${w.toStringAsFixed(1)} kg' : '— kg'} · ${h != null ? '${h.round()} cm' : '— cm'}',
                style: RemahTypography.label,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                bmi != null ? bmi.toStringAsFixed(1) : '—',
                style: RemahTypography.display,
              ),
              const SizedBox(width: 8),
              RemahNutrientChip(
                label: bmi != null
                    ? BodyMetrics.kemenkesCategory(bmi)
                    : 'Add height & weight',
                highlighted: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Kemenkes 5-band BMI scale with live marker bar
          LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Row(
                    children: [
                      _BmiBand(
                        flex: 16,
                        label: 'Sangat\nkurus',
                        range: '<17',
                        active: activeBand == 0,
                      ),
                      const SizedBox(width: 3),
                      _BmiBand(
                        flex: 16,
                        label: 'Kurus',
                        range: '17–18.4',
                        active: activeBand == 1,
                      ),
                      const SizedBox(width: 3),
                      _BmiBand(
                        flex: 33,
                        label: 'Normal',
                        range: '18.5–25',
                        active: activeBand == 2,
                      ),
                      const SizedBox(width: 3),
                      _BmiBand(
                        flex: 16,
                        label: 'Gemuk',
                        range: '25.1–27',
                        active: activeBand == 3,
                      ),
                      const SizedBox(width: 3),
                      _BmiBand(
                        flex: 15,
                        label: 'Obesitas',
                        range: '>27',
                        active: activeBand == 4,
                      ),
                    ],
                  ),
                  if (markerFrac != null)
                    Positioned(
                      left: (constraints.maxWidth * markerFrac - 2)
                          .clamp(0.0, constraints.maxWidth - 4),
                      top: -4,
                      child: Container(
                        width: 4,
                        height: 16,
                        decoration: BoxDecoration(
                          color: RemahColors.onSurface,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBodyFatCard(
    BodyFatStage focused,
    BodyFatEstimate? bf,
    List<int> coveredStages,
  ) {
    final sourceLabel = bf == null
        ? 'No data yet'
        : (bf.fromMeasurements ? 'From measurements' : 'From BMI & age');

    final stageHint = coveredStages.isEmpty
        ? 'Swipe to compare. Add waist & neck measurements for a tighter range.'
        : coveredStages.length == 1
            ? 'Swipe to compare. Your range matches stage ${coveredStages.first}.'
            : 'Swipe to compare. Your range covers stages ${coveredStages.first} and ${coveredStages.last}.';

    return RemahSurfaceCard(
      onTap: _quickEditHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Estimated body fat',
                  style: RemahTypography.bodyStrong),
              Text(sourceLabel, style: RemahTypography.label),
            ],
          ),
          const SizedBox(height: 8),
          Text(bf?.rangeText ?? '—%', style: RemahTypography.display),
          const SizedBox(height: 10),
          // 5% to 40% range bar
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              double? leftPx;
              double? barW;
              if (bf != null) {
                final fLow = ((bf.low - 5.0) / 35.0).clamp(0.0, 1.0);
                final fHigh = ((bf.high - 5.0) / 35.0).clamp(0.0, 1.0);
                leftPx = w * fLow;
                barW = math.max(10.0, w * (fHigh - fLow));
              }
              return Container(
                height: 8,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: RemahColors.onSurface14,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: (leftPx != null && barW != null)
                    ? Stack(
                        children: [
                          Positioned(
                            left: leftPx,
                            top: 0,
                            bottom: 0,
                            width: barW.clamp(0.0, w - leftPx),
                            child: Container(
                              decoration: BoxDecoration(
                                color: RemahColors.accent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              );
            },
          ),
          const SizedBox(height: 4),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('5%', style: RemahTypography.caption),
              Text('40%', style: RemahTypography.caption),
            ],
          ),
          const SizedBox(height: 12),
          // 5 male SVG figures: stages covered by user's range stay bright; others dimmed
          SizedBox(
            height: 250,
            child: PageView.builder(
              controller: _pageController,
              itemCount: kMaleBodyFatStages.length,
              onPageChanged: (index) =>
                  setState(() => _focusedStageIndex = index),
              itemBuilder: (context, index) {
                final stage = kMaleBodyFatStages[index];
                final isCovered = coveredStages.contains(stage.stage);
                final isFocused = index == _focusedStageIndex;
                final opacity = coveredStages.isEmpty
                    ? (isFocused ? 1.0 : 0.42)
                    : (isCovered ? 1.0 : (isFocused ? 0.65 : 0.30));
                return AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: opacity,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 180),
                    scale: isFocused ? 1.0 : 0.88,
                    alignment: Alignment.bottomCenter,
                    child: SvgPicture.asset(
                      stage.assetPath,
                      fit: BoxFit.contain,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: RemahFadeSlideSwitcher(
              vertical: true,
              child: Text(
                '${focused.label} · ${focused.rangeText}',
                key: ValueKey(focused.stage),
                style: RemahTypography.bodyStrong,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: RemahTapScale(
              onTap: () => _estimateFromFocusedStage(focused),
              haptic: true,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: RemahColors.onSurface10,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: RemahColors.accent32),
                ),
                child: Text(
                  'Use ${focused.label} to estimate waist & neck',
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              stageHint,
              textAlign: TextAlign.center,
              style: RemahTypography.caption,
            ),
          ),
          const SizedBox(height: 6),
          const Center(
            child: Text(
              'Estimate, not medical advice',
              style: RemahTypography.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendsCard() {
    final h = _settings?.heightCm;
    final bmiPoints = (h != null && h > 0)
        ? _weights
            .take(6)
            .toList()
            .reversed
            .map((w) => BodyMetrics.calculateBmi(weightKg: w.weightKg, heightCm: h))
            .whereType<double>()
            .toList()
        : <double>[];

    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Trends', style: RemahTypography.bodyStrong),
              Text('Recent logs', style: RemahTypography.label),
            ],
          ),
          const SizedBox(height: 10),
          if (bmiPoints.length < 2)
            const Text(
              'Log at least 2 weigh-ins to see your BMI trend over time.',
              style: RemahTypography.label,
            )
          else ...[
            const Text('BMI', style: RemahTypography.caption),
            const SizedBox(height: 6),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: CustomPaint(
                painter: _MiniTrendPainter(values: bmiPoints),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(bmiPoints.first.toStringAsFixed(1),
                    style: RemahTypography.caption),
                Text(bmiPoints.last.toStringAsFixed(1),
                    style: RemahTypography.caption),
              ],
            ),
          ],
          if (_measurements.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Latest tape: Waist ${_measurements.first.waistCm.toStringAsFixed(1)} cm · Neck ${_measurements.first.neckCm.toStringAsFixed(1)} cm',
              style: RemahTypography.caption,
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniTrendPainter extends CustomPainter {
  const _MiniTrendPainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = math.max(0.5, maxV - minV);

    final linePaint = Paint()
      ..color = RemahColors.accent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()..color = RemahColors.onSurface;

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = 6 + (size.width - 12) * (i / (values.length - 1));
      final y = 6 + (size.height - 12) * (1 - (values[i] - minV) / span);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, linePaint);
    for (var i = 0; i < values.length; i++) {
      final x = 6 + (size.width - 12) * (i / (values.length - 1));
      final y = 6 + (size.height - 12) * (1 - (values[i] - minV) / span);
      canvas.drawCircle(Offset(x, y), 3, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniTrendPainter old) => old.values != values;
}

class _BmiBand extends StatelessWidget {
  const _BmiBand({
    required this.flex,
    required this.label,
    required this.range,
    this.active = false,
  });

  final int flex;
  final String label;
  final String range;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Column(
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: active ? RemahColors.accent : RemahColors.onSurface14,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            style: RemahTypography.caption.copyWith(
              fontSize: 10,
              color: active ? RemahColors.onSurface : RemahColors.onSurface72,
            ),
          ),
          Text(
            range,
            textAlign: TextAlign.center,
            style: RemahTypography.caption.copyWith(fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}

/// Measurements bottom sheet (male only: waist & neck; hints placed above Save).
class _MeasurementsSheet extends StatefulWidget {
  const _MeasurementsSheet({
    this.initialWaist,
    this.initialNeck,
    this.presetNote,
  });

  final double? initialWaist;
  final double? initialNeck;
  final String? presetNote;

  @override
  State<_MeasurementsSheet> createState() => _MeasurementsSheetState();
}

class _MeasurementsSheetState extends State<_MeasurementsSheet> {
  late final TextEditingController _waistC = TextEditingController(
    text: widget.initialWaist?.toStringAsFixed(1) ?? '',
  );
  late final TextEditingController _neckC = TextEditingController(
    text: widget.initialNeck?.toStringAsFixed(1) ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _waistC.dispose();
    _neckC.dispose();
    super.dispose();
  }

  void _save() {
    final waist = double.tryParse(_waistC.text.trim().replaceAll(',', '.'));
    final neck = double.tryParse(_neckC.text.trim().replaceAll(',', '.'));
    if (waist == null || neck == null || waist <= 0 || neck <= 0) {
      setState(() => _error = 'Enter both waist and neck in cm.');
      return;
    }
    if (waist <= neck) {
      setState(() => _error = 'Waist must be larger than neck.');
      return;
    }
    Navigator.of(context).pop((waist: waist, neck: neck));
  }

  Widget _field(String label, TextEditingController c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(14),
      ),
      child: TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.bodyStrong.copyWith(fontSize: 16),
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          labelText: label,
          labelStyle: RemahTypography.caption,
          suffixText: 'cm',
          suffixStyle: RemahTypography.label,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
            'Measurements',
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          if (widget.presetNote != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.presetNote!,
              style:
                  RemahTypography.caption.copyWith(color: RemahColors.accent),
            ),
          ],
          const SizedBox(height: 14),
          _field('Waist', _waistC),
          const SizedBox(height: 10),
          _field('Neck', _neckC),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style:
                  RemahTypography.caption.copyWith(color: RemahColors.accent),
            ),
          ],
          const SizedBox(height: 12),
          // Hints placed above Save per handoff instructions
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: RemahColors.onSurface10,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('How to measure', style: RemahTypography.bodyStrong),
                SizedBox(height: 4),
                Text(
                  '• Waist: horizontal at navel level, relaxed.\n'
                  '• Neck: just below the larynx, tape level.',
                  style: RemahTypography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          RemahPrimaryButton(label: 'Save', onPressed: _save),
        ],
      ),
    );
  }
}

class _QuickHeightDialog extends StatefulWidget {
  const _QuickHeightDialog({required this.initialHeight});

  final double initialHeight;

  @override
  State<_QuickHeightDialog> createState() => _QuickHeightDialogState();
}

class _QuickHeightDialogState extends State<_QuickHeightDialog> {
  late final TextEditingController _c = TextEditingController(
    text: widget.initialHeight.round().toString(),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        'Height (cm)',
        style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
      ),
      content: TextField(
        controller: _c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        cursorColor: RemahColors.accent,
        decoration: const InputDecoration(
          suffixText: 'cm',
          suffixStyle: RemahTypography.label,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: () {
            final v = double.tryParse(_c.text.trim().replaceAll(',', '.'));
            if (v != null && v > 0) Navigator.of(context).pop(v);
          },
          child: Text(
            'Save',
            style:
                RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}
