import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// 4-step minimalist onboarding:
/// Step 1: Date of Birth (3-column Month / Day / Year wheel, no box clutter)
/// Step 2: Select Height (large number + cm pill + vertical interactive ruler)
/// Step 3: Select Weight (large number + kg pill + horizontal interactive ruler)
/// Step 4: Daily Goals (auto-suggested from Steps 1-3) + "Save foods on this phone"
class FirstLaunchScreen extends StatefulWidget {
  const FirstLaunchScreen({
    super.key,
    required this.db,
    this.isInitialFlow = false,
    this.onCompleted,
  });

  final AppDatabase db;
  final bool isInitialFlow;
  final VoidCallback? onCompleted;

  @override
  State<FirstLaunchScreen> createState() => _FirstLaunchScreenState();
}

class _FirstLaunchScreenState extends State<FirstLaunchScreen> {
  static const int _totalSteps = 4;
  static const int _minYear = 1940;
  static const List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final _pageController = PageController();
  int _step = 0;

  // Step 1: DOB wheel state (default 22 yrs ago)
  late final int _maxYear = DateTime.now().year - 10;
  late int _selectedMonth = 3; // 1..12
  late int _selectedDay = 13; // 1..31
  late int _selectedYear = DateTime.now().year - 22;

  late final FixedExtentScrollController _monthCtrl =
      FixedExtentScrollController(initialItem: _selectedMonth - 1);
  late final FixedExtentScrollController _dayCtrl =
      FixedExtentScrollController(initialItem: _selectedDay - 1);
  late final FixedExtentScrollController _yearCtrl =
      FixedExtentScrollController(initialItem: _selectedYear - _minYear);

  // Step 2: Height (cm)
  double _heightCm = 170;

  // Step 3: Weight (kg)
  double _weightKg = 68.0;

  // Step 4: Goals & Storage
  final _kcalController = TextEditingController(text: '2000');
  final _carbsController = TextEditingController(text: '250');
  final _proteinController = TextEditingController(text: '100');
  final _fatController = TextEditingController(text: '65');
  bool _saveLocally = true;
  bool _saving = false;

  @override
  void dispose() {
    _pageController.dispose();
    _monthCtrl.dispose();
    _dayCtrl.dispose();
    _yearCtrl.dispose();
    _kcalController.dispose();
    _carbsController.dispose();
    _proteinController.dispose();
    _fatController.dispose();
    super.dispose();
  }

  int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  DateTime get _birthDate {
    final maxD = _daysInMonth(_selectedYear, _selectedMonth);
    final safeDay = _selectedDay.clamp(1, maxD);
    return DateTime(_selectedYear, _selectedMonth, safeDay);
  }

  int get _ageYears {
    final dob = _birthDate;
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age.clamp(10, 100);
  }

  void _prefillSuggestedGoals() {
    final bmr = (10 * _weightKg) + (6.25 * _heightCm) - (5 * _ageYears) + 5;
    final suggested = (bmr * 1.375).round().clamp(1500, 4500);
    final protein = (_weightKg * 1.6).round().clamp(60, 220);
    final fat = ((suggested * 0.25) / 9).round().clamp(40, 130);
    final carbs =
        ((suggested - protein * 4 - fat * 9) / 4).round().clamp(80, 500);
    _kcalController.text = suggested.toString();
    _proteinController.text = protein.toString();
    _fatController.text = fat.toString();
    _carbsController.text = carbs.toString();
  }

  void _goToStep(int next) {
    if (next == 3) _prefillSuggestedGoals();
    setState(() => _step = next);
    _pageController.animateToPage(
      next,
      duration: RemahMotion.medium,
      curve: RemahMotion.easeOut,
    );
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    final repo = VertigoRepository(widget.db);
    await repo.completeFirstLaunch(
      calorieGoal: int.tryParse(_kcalController.text.trim()) ?? 2000,
      carbsGoalG: int.tryParse(_carbsController.text.trim()) ?? 250,
      proteinGoalG: int.tryParse(_proteinController.text.trim()) ?? 100,
      fatGoalG: int.tryParse(_fatController.text.trim()) ?? 65,
      saveFoodsLocally: _saveLocally,
      initialWeightKg: _weightKg,
      heightCm: _heightCm,
      birthDate: DateFormat('yyyy-MM-dd').format(_birthDate),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (widget.onCompleted != null) {
      widget.onCompleted!();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: 'Vertigo',
              showBack: !widget.isInitialFlow,
              trailing: Text(
                '${_step + 1} / $_totalSteps',
                style: RemahTypography.label.copyWith(
                  color: RemahColors.text64,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  duration: RemahMotion.medium,
                  curve: RemahMotion.easeOut,
                  tween: Tween(begin: 0, end: (_step + 1) / _totalSteps),
                  builder: (context, value, _) => LinearProgressIndicator(
                    value: value,
                    minHeight: 4,
                    backgroundColor: RemahColors.dayFill,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      RemahColors.accent,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildDobWheelStep(),
                  _buildHeightRulerStep(),
                  _buildWeightRulerStep(),
                  _buildGoalsStep(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: RemahTapScale(
                        onTap: () => _goToStep(_step - 1),
                        haptic: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          decoration: BoxDecoration(
                            color: RemahColors.dayFill,
                            borderRadius: BorderRadius.circular(
                              RemahSpacing.buttonRadius,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Prev',
                            style: RemahTypography.bodyStrong.copyWith(
                              color: RemahColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: _step > 0 ? 1 : 2,
                    child: RemahPrimaryButton(
                      label: _step < _totalSteps - 1
                          ? 'Next'
                          : (_saving ? 'Saving...' : 'Get started'),
                      onPressed: _saving
                          ? null
                          : () {
                              if (_step < _totalSteps - 1) {
                                _goToStep(_step + 1);
                              } else {
                                _submit();
                              }
                            },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- STEP 1: Clean 3-column wheel date picker (Month | Day | Year) ---

  Widget _buildDobWheelStep() {
    final yearsCount = _maxYear - _minYear + 1;
    final maxDays = _daysInMonth(_selectedYear, _selectedMonth);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Date of Birth',
            style: RemahTypography.title.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 6),
          Text(
            '$_ageYears years old',
            style: RemahTypography.bodyStrong.copyWith(
              color: RemahColors.text64,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            height: 220,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Single subtle selection highlight bar across all 3 wheels
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: RemahColors.dayFill,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                Row(
                  children: [
                    // Month wheel
                    Expanded(
                      flex: 5,
                      child: CupertinoPicker(
                        scrollController: _monthCtrl,
                        itemExtent: 44,
                        diameterRatio: 1.4,
                        squeeze: 1.1,
                        selectionOverlay: const SizedBox.shrink(),
                        onSelectedItemChanged: (idx) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedMonth = idx + 1);
                        },
                        children: _months
                            .map(
                              (m) => Center(
                                child: Text(
                                  m,
                                  style: RemahTypography.title.copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    // Day wheel
                    Expanded(
                      flex: 2,
                      child: CupertinoPicker(
                        scrollController: _dayCtrl,
                        itemExtent: 44,
                        diameterRatio: 1.4,
                        squeeze: 1.1,
                        selectionOverlay: const SizedBox.shrink(),
                        onSelectedItemChanged: (idx) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedDay = idx + 1);
                        },
                        children: List.generate(
                          maxDays,
                          (i) => Center(
                            child: Text(
                              '${i + 1}',
                              style: RemahTypography.title.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Year wheel
                    Expanded(
                      flex: 3,
                      child: CupertinoPicker(
                        scrollController: _yearCtrl,
                        itemExtent: 44,
                        diameterRatio: 1.4,
                        squeeze: 1.1,
                        selectionOverlay: const SizedBox.shrink(),
                        onSelectedItemChanged: (idx) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedYear = _minYear + idx);
                        },
                        children: List.generate(
                          yearsCount,
                          (i) => Center(
                            child: Text(
                              '${_minYear + i}',
                              style: RemahTypography.title.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- STEP 2: Select Height (vertical ruler + big clean number) ---

  Widget _buildHeightRulerStep() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Select Height',
                  style: RemahTypography.title.copyWith(
                    fontSize: 18,
                    color: RemahColors.text64,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _heightCm.round().toString(),
                  style: RemahTypography.display.copyWith(
                    fontSize: 56,
                    height: 1.05,
                    fontWeight: FontWeight.w600,
                    color: RemahColors.text,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                    color: RemahColors.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    'cm',
                    style: RemahTypography.bodyStrong.copyWith(
                      fontSize: 15,
                      color: RemahColors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          _VerticalRulerSlider(
            min: 130,
            max: 220,
            value: _heightCm,
            onChanged: (v) {
              if (v.round() != _heightCm.round()) {
                HapticFeedback.selectionClick();
              }
              setState(() => _heightCm = v.roundToDouble());
            },
          ),
        ],
      ),
    );
  }

  // --- STEP 3: Select Weight (horizontal ruler + big clean number) ---

  Widget _buildWeightRulerStep() {
    final formatted = _weightKg == _weightKg.roundToDouble()
        ? _weightKg.round().toString()
        : _weightKg.toStringAsFixed(1);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Select Weight',
            style: RemahTypography.title.copyWith(
              fontSize: 18,
              color: RemahColors.text64,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            formatted,
            style: RemahTypography.display.copyWith(
              fontSize: 60,
              height: 1.05,
              fontWeight: FontWeight.w600,
              color: RemahColors.text,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              color: RemahColors.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              'Kilogram',
              style: RemahTypography.bodyStrong.copyWith(
                fontSize: 15,
                color: RemahColors.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 36),
          _HorizontalRulerSlider(
            min: 35,
            max: 160,
            value: _weightKg,
            onChanged: (v) {
              final snapped = (v * 2).round() / 2.0; // 0.5 kg steps
              if (snapped != _weightKg) {
                HapticFeedback.selectionClick();
                setState(() => _weightKg = snapped);
              }
            },
          ),
        ],
      ),
    );
  }

  // --- STEP 4: Daily Goals & Offline Storage ---

  Widget _buildGoalsStep() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      children: [
        Text(
          'Your daily goals',
          style: RemahTypography.title.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 6),
        Text(
          'Suggested from your age, height, and weight (estimate). Edit anytime.',
          style: RemahTypography.label.copyWith(color: RemahColors.text64),
        ),
        const SizedBox(height: 16),
        RemahSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _goalField('Calorie goal', _kcalController, 'kcal'),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _goalField('Carbs', _carbsController, 'g')),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _goalField('Protein', _proteinController, 'g')),
                  const SizedBox(width: 8),
                  Expanded(child: _goalField('Fat', _fatController, 'g')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        RemahSurfaceCard(
          onTap: () => setState(() => _saveLocally = !_saveLocally),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: _saveLocally,
                activeColor: RemahColors.accent,
                checkColor: RemahColors.text,
                side: const BorderSide(color: RemahColors.onSurface72),
                onChanged: (v) => setState(() => _saveLocally = v ?? true),
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Save foods on this phone',
                      style: RemahTypography.bodyStrong,
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Faster logging, works offline, uses less AI quota, and takes very little storage.',
                      style: RemahTypography.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _goalField(String label, TextEditingController c, String suffix) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: RemahTypography.caption),
          TextField(
            controller: c,
            keyboardType: TextInputType.number,
            style: RemahTypography.bodyStrong.copyWith(fontSize: 16),
            cursorColor: RemahColors.accent,
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              suffixText: suffix,
              suffixStyle: RemahTypography.label,
              contentPadding: const EdgeInsets.only(top: 4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tactile vertical ruler slider for Height (matching reference image 4).
class _VerticalRulerSlider extends StatelessWidget {
  const _VerticalRulerSlider({
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    const double height = 320;
    const double width = 84;
    final fraction = ((value - min) / (max - min)).clamp(0.0, 1.0);
    final fillHeight = height * fraction;

    void handleTouch(double localY) {
      final f = (1.0 - (localY / height)).clamp(0.0, 1.0);
      onChanged(min + f * (max - min));
    }

    return GestureDetector(
      onVerticalDragUpdate: (d) => handleTouch(d.localPosition.dy),
      onTapDown: (d) => handleTouch(d.localPosition.dy),
      child: SizedBox(
        width: width + 18,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerLeft,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                width: width,
                height: height,
                color: RemahColors.surface,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    // Filled bottom region up to selected height
                    Container(
                      width: width,
                      height: fillHeight,
                      color: RemahColors.accent32,
                    ),
                    // Tick marks (every 10 cm major + 5 cm minor)
                    CustomPaint(
                      size: const Size(width, height),
                      painter: _VerticalTicksPainter(min: min, max: max),
                    ),
                  ],
                ),
              ),
            ),
            // Pointer triangle on the right edge
            Positioned(
              left: width - 6,
              bottom: (fillHeight - 10).clamp(6.0, height - 26.0),
              child: const Icon(
                Icons.arrow_left_rounded,
                size: 28,
                color: RemahColors.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerticalTicksPainter extends CustomPainter {
  const _VerticalTicksPainter({required this.min, required this.max});

  final double min;
  final double max;

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = RemahColors.onSurface72
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final minorPaint = Paint()
      ..color = RemahColors.onSurface40
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (var cm = min.round(); cm <= max.round(); cm += 5) {
      final f = (cm - min) / (max - min);
      final y = size.height * (1.0 - f);
      final isMajor = cm % 10 == 0;
      final tickLen = isMajor ? 18.0 : 10.0;
      canvas.drawLine(
        Offset(size.width - 14 - tickLen, y),
        Offset(size.width - 14, y),
        isMajor ? majorPaint : minorPaint,
      );
      if (isMajor && cm != min.round() && cm != max.round()) {
        final tp = TextPainter(
          text: TextSpan(
            text: '$cm',
            style: RemahTypography.caption.copyWith(fontSize: 10.5),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(12, y - tp.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalTicksPainter old) => false;
}

/// Tactile horizontal ruler slider for Weight (matching reference image 4).
class _HorizontalRulerSlider extends StatelessWidget {
  const _HorizontalRulerSlider({
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    const double height = 84;
    final fraction = ((value - min) / (max - min)).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final fillWidth = width * fraction;

        void handleTouch(double localX) {
          final f = (localX / width).clamp(0.0, 1.0);
          onChanged(min + f * (max - min));
        }

        return GestureDetector(
          onHorizontalDragUpdate: (d) => handleTouch(d.localPosition.dx),
          onTapDown: (d) => handleTouch(d.localPosition.dx),
          child: SizedBox(
            width: width,
            height: height + 18,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    width: width,
                    height: height,
                    color: RemahColors.surface,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          width: fillWidth,
                          height: height,
                          color: RemahColors.accent32,
                        ),
                        CustomPaint(
                          size: Size(width, height),
                          painter: _HorizontalTicksPainter(min: min, max: max),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: (fillWidth - 14).clamp(6.0, width - 34.0),
                  top: height - 8,
                  child: const Icon(
                    Icons.arrow_drop_up_rounded,
                    size: 32,
                    color: RemahColors.accent,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HorizontalTicksPainter extends CustomPainter {
  const _HorizontalTicksPainter({required this.min, required this.max});

  final double min;
  final double max;

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = RemahColors.onSurface72
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final minorPaint = Paint()
      ..color = RemahColors.onSurface40
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (var kg = min.round(); kg <= max.round(); kg += 5) {
      final f = (kg - min) / (max - min);
      final x = size.width * f;
      final isMajor = kg % 20 == 0;
      final tickLen = isMajor ? 22.0 : 12.0;
      canvas.drawLine(
        Offset(x, size.height - 14),
        Offset(x, size.height - 14 - tickLen),
        isMajor ? majorPaint : minorPaint,
      );
      if (isMajor && kg > min.round() + 5 && kg < max.round() - 5) {
        final tp = TextPainter(
          text: TextSpan(
            text: '$kg',
            style: RemahTypography.caption.copyWith(fontSize: 10.5),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 14));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalTicksPainter old) => false;
}
