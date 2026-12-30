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
/// Step 1: Date of Birth (3-column Month / Day / Year wheel)
/// Step 2: Select Height (inline editable number + cm/ft conversion + vertical carousel ruler)
/// Step 3: Select Weight (inline editable number + kg/lbs conversion + horizontal carousel ruler + live BMI)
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
  static const double _lbsPerKg = 2.2046226218;
  static const double _cmPerFoot = 30.48;
  static const double _cmPerInch = 2.54;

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
  late int _selectedMonth = 3;
  late int _selectedDay = 13;
  late int _selectedYear = DateTime.now().year - 22;

  late final FixedExtentScrollController _monthCtrl =
      FixedExtentScrollController(initialItem: _selectedMonth - 1);
  late final FixedExtentScrollController _dayCtrl =
      FixedExtentScrollController(initialItem: _selectedDay - 1);
  late final FixedExtentScrollController _yearCtrl =
      FixedExtentScrollController(initialItem: _selectedYear - _minYear);

  // Step 2: Height (stored in cm; uncapped positive value; inline editable)
  double _heightCm = 170;
  bool _useFeet = false;
  late final TextEditingController _heightInlineCtrl =
      TextEditingController(text: '170');
  final FocusNode _heightFocus = FocusNode();

  // Step 3: Weight (stored in kg; uncapped positive value; inline editable)
  double _weightKg = 68.0;
  bool _useLbs = false;
  late final TextEditingController _weightInlineCtrl =
      TextEditingController(text: '68');
  final FocusNode _weightFocus = FocusNode();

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
    _heightInlineCtrl.dispose();
    _heightFocus.dispose();
    _weightInlineCtrl.dispose();
    _weightFocus.dispose();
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
    return age.clamp(10, 120);
  }

  double get _bmi {
    final m = _heightCm / 100.0;
    if (m <= 0) return 0;
    return _weightKg / (m * m);
  }

  String get _kemenkesBmiLabel {
    final b = _bmi;
    if (b <= 0) return '-';
    if (b < 17.0) return 'Sangat kurus';
    if (b < 18.5) return 'Kurus';
    if (b <= 25.0) return 'Normal';
    if (b <= 27.0) return 'Gemuk';
    return 'Obesitas';
  }

  String _heightTextForUnit() {
    if (!_useFeet) {
      return _heightCm == _heightCm.roundToDouble()
          ? _heightCm.round().toString()
          : _heightCm.toStringAsFixed(1);
    }
    return (_heightCm / _cmPerFoot).toStringAsFixed(2);
  }

  String _weightTextForUnit() {
    final val = _useLbs ? _weightKg * _lbsPerKg : _weightKg;
    return val == val.roundToDouble()
        ? val.round().toString()
        : val.toStringAsFixed(1);
  }

  void _syncHeightController() {
    final next = _heightTextForUnit();
    if (_heightInlineCtrl.text != next) {
      _heightInlineCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  void _syncWeightController() {
    final next = _weightTextForUnit();
    if (_weightInlineCtrl.text != next) {
      _weightInlineCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  void _onHeightTyped(String raw) {
    final parsed = double.tryParse(raw.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return;
    setState(() {
      _heightCm = _useFeet ? parsed * _cmPerFoot : parsed;
    });
  }

  void _onWeightTyped(String raw) {
    final parsed = double.tryParse(raw.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return;
    setState(() {
      _weightKg = _useLbs ? parsed / _lbsPerKg : parsed;
    });
  }

  void _prefillSuggestedGoals() {
    final bmr = (10 * _weightKg) + (6.25 * _heightCm) - (5 * _ageYears) + 5;
    final suggested = (bmr * 1.375).round().clamp(1500, 6000);
    final protein = (_weightKg * 1.6).round().clamp(60, 260);
    final fat = ((suggested * 0.25) / 9).round().clamp(40, 160);
    final carbs =
        ((suggested - protein * 4 - fat * 9) / 4).round().clamp(80, 700);
    _kcalController.text = suggested.toString();
    _proteinController.text = protein.toString();
    _fatController.text = fat.toString();
    _carbsController.text = carbs.toString();
  }

  void _goToStep(int next) {
    FocusScope.of(context).unfocus();
    if (next == 3) _prefillSuggestedGoals();
    setState(() => _step = next);
    _pageController.animateToPage(
      next,
      duration: RemahMotion.medium,
      curve: RemahMotion.easeOut,
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final repo = VertigoRepository(widget.db);
      final kcal =
          (int.tryParse(_kcalController.text.trim()) ?? 2000).clamp(500, 10000);
      final carbs =
          (int.tryParse(_carbsController.text.trim()) ?? 250).clamp(20, 1500);
      final protein =
          (int.tryParse(_proteinController.text.trim()) ?? 100).clamp(20, 600);
      final fat =
          (int.tryParse(_fatController.text.trim()) ?? 65).clamp(15, 400);
      await repo.completeFirstLaunch(
        calorieGoal: kcal,
        carbsGoalG: carbs,
        proteinGoalG: protein,
        fatGoalG: fat,
        saveFoodsLocally: _saveLocally,
        initialWeightKg:
            double.parse(_weightKg.clamp(20.0, 400.0).toStringAsFixed(1)),
        heightCm:
            double.parse(_heightCm.clamp(80.0, 260.0).toStringAsFixed(1)),
        birthDate: DateFormat('yyyy-MM-dd').format(_birthDate),
      );
      if (!mounted) return;
      if (widget.onCompleted != null) {
        widget.onCompleted!();
      } else {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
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
                    _buildHeightCarouselStep(),
                    _buildWeightCarouselStep(),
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
      ),
    );
  }

  // --- STEP 1: Clean 3-column wheel date picker ---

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
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: RemahColors.dayFill,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                Row(
                  children: [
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

  // --- STEP 2: Select Height (inline editable TextField + cm/ft toggle + uncapped carousel ruler) ---

  Widget _buildHeightCarouselStep() {
    final double currentRulerVal =
        _useFeet ? (_heightCm / _cmPerInch) : _heightCm;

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
                const SizedBox(height: 8),
                // Inline editable big number — no popup modal!
                SizedBox(
                  width: 170,
                  child: TextField(
                    controller: _heightInlineCtrl,
                    focusNode: _heightFocus,
                    textAlign: TextAlign.center,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: _onHeightTyped,
                    style: RemahTypography.display.copyWith(
                      fontSize: 52,
                      height: 1.05,
                      fontWeight: FontWeight.w600,
                      color: RemahColors.text,
                    ),
                    cursorColor: RemahColors.accent,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
                ),
                Text(
                  'Tap number to type',
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.text48,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 124,
                  child: RemahSegmentedControl(
                    options: const ['cm', 'ft'],
                    selectedIndex: _useFeet ? 1 : 0,
                    onSelect: (i) {
                      HapticFeedback.selectionClick();
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _useFeet = i == 1;
                        _syncHeightController();
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          _VerticalCarouselRuler(
            key: ValueKey('height-ruler-$_useFeet'),
            min: 1,
            step: 1,
            majorEvery: _useFeet ? 12 : 10,
            mediumEvery: _useFeet ? 6 : 5,
            value: currentRulerVal.clamp(1, 999),
            formatMajor: (v) => _useFeet ? "${v.round() ~/ 12}'" : '${v.round()}',
            onChanged: (v) {
              if (_heightFocus.hasFocus) _heightFocus.unfocus();
              setState(() {
                _heightCm = _useFeet ? v * _cmPerInch : v;
                _syncHeightController();
              });
            },
          ),
        ],
      ),
    );
  }

  // --- STEP 3: Select Weight (inline editable TextField + kg/lbs toggle + uncapped carousel ruler) ---

  Widget _buildWeightCarouselStep() {
    final double step = _useLbs ? 1.0 : 0.5;
    final double currentRulerVal =
        _useLbs ? (_weightKg * _lbsPerKg) : _weightKg;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 24),
            Text(
              'Select Weight',
              style: RemahTypography.title.copyWith(
                fontSize: 18,
                color: RemahColors.text64,
              ),
            ),
            const SizedBox(height: 8),
            // Inline editable big number — no popup modal!
            SizedBox(
              width: 200,
              child: TextField(
                controller: _weightInlineCtrl,
                focusNode: _weightFocus,
                textAlign: TextAlign.center,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: _onWeightTyped,
                style: RemahTypography.display.copyWith(
                  fontSize: 56,
                  height: 1.05,
                  fontWeight: FontWeight.w600,
                  color: RemahColors.text,
                ),
                cursorColor: RemahColors.accent,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 4),
                ),
              ),
            ),
            Text(
              'Tap number to type',
              style: RemahTypography.caption.copyWith(
                color: RemahColors.text48,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 140,
              child: RemahSegmentedControl(
                options: const ['kg', 'lbs'],
                selectedIndex: _useLbs ? 1 : 0,
                onSelect: (i) {
                  HapticFeedback.selectionClick();
                  FocusScope.of(context).unfocus();
                  setState(() {
                    _useLbs = i == 1;
                    _syncWeightController();
                  });
                },
              ),
            ),
            const SizedBox(height: 26),
            _HorizontalCarouselRuler(
              key: ValueKey('weight-ruler-$_useLbs'),
              min: 1,
              step: step,
              majorEvery: _useLbs ? 10 : 5,
              mediumEvery: _useLbs ? 5 : 1,
              value: currentRulerVal.clamp(1, 2000),
              onChanged: (v) {
                if (_weightFocus.hasFocus) _weightFocus.unfocus();
                setState(() {
                  _weightKg = _useLbs ? (v / _lbsPerKg) : v;
                  _syncWeightController();
                });
              },
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: RemahColors.dayFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: RemahColors.accent32),
              ),
              child: Text(
                'BMI ${_bmi.toStringAsFixed(1)} · $_kemenkesBmiLabel',
                style: RemahTypography.label.copyWith(
                  color: RemahColors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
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

/// Uncapped vertical carousel ruler: fixed center pointer, ticks scroll smoothly.
class _VerticalCarouselRuler extends StatefulWidget {
  const _VerticalCarouselRuler({
    super.key,
    required this.min,
    required this.step,
    required this.majorEvery,
    required this.mediumEvery,
    required this.value,
    required this.formatMajor,
    required this.onChanged,
  });

  final double min;
  final double step;
  final int majorEvery;
  final int mediumEvery;
  final double value;
  final String Function(double) formatMajor;
  final ValueChanged<double> onChanged;

  @override
  State<_VerticalCarouselRuler> createState() => _VerticalCarouselRulerState();
}

class _VerticalCarouselRulerState extends State<_VerticalCarouselRuler>
    with SingleTickerProviderStateMixin {
  static const double _pixelsPerStep = 14.0;
  late double _current;
  late final AnimationController _animCtrl;
  Animation<double>? _anim;
  int _lastTick = 0;

  @override
  void initState() {
    super.initState();
    _current = widget.value;
    _lastTick = (_current / widget.step).round();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        if (_anim != null) {
          setState(() => _current = _anim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant _VerticalCarouselRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.value - _current).abs() > 0.05 && !_animCtrl.isAnimating) {
      _animateTo(widget.value, notify: false);
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _animateTo(double target, {bool notify = true}) {
    final safe = target < widget.min ? widget.min : target;
    final snapped = (safe / widget.step).round() * widget.step;
    _animCtrl.stop();
    _anim = Tween<double>(begin: _current, end: snapped).animate(
      CurvedAnimation(parent: _animCtrl, curve: RemahMotion.easeOut),
    );
    _animCtrl.forward(from: 0);
    if (notify) widget.onChanged(snapped);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _animCtrl.stop();
    final raw = _current + (d.delta.dy / _pixelsPerStep) * widget.step;
    final next = raw < widget.min ? widget.min : raw;
    setState(() => _current = next);
    final tick = (next / widget.step).round();
    if (tick != _lastTick) {
      _lastTick = tick;
      HapticFeedback.selectionClick();
      widget.onChanged(tick * widget.step);
    }
  }

  void _onDragEnd(DragEndDetails d) {
    final velSteps =
        (d.velocity.pixelsPerSecond.dy / _pixelsPerStep) * widget.step;
    final projected = _current + (velSteps * 0.14).clamp(-15.0, 15.0);
    _animateTo(projected);
  }

  @override
  Widget build(BuildContext context) {
    const double height = 310;
    const double width = 92;

    return GestureDetector(
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: SizedBox(
        width: width + 18,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerLeft,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: width,
                height: height,
                color: RemahColors.surface,
                child: Stack(
                  children: [
                    CustomPaint(
                      size: const Size(width, height),
                      painter: _VerticalCarouselPainter(
                        current: _current,
                        min: widget.min,
                        step: widget.step,
                        pixelsPerStep: _pixelsPerStep,
                        majorEvery: widget.majorEvery,
                        mediumEvery: widget.mediumEvery,
                        formatMajor: widget.formatMajor,
                      ),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        height: 2,
                        width: width,
                        color: RemahColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: width - 6,
              top: height / 2 - 14,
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

class _VerticalCarouselPainter extends CustomPainter {
  const _VerticalCarouselPainter({
    required this.current,
    required this.min,
    required this.step,
    required this.pixelsPerStep,
    required this.majorEvery,
    required this.mediumEvery,
    required this.formatMajor,
  });

  final double current;
  final double min;
  final double step;
  final double pixelsPerStep;
  final int majorEvery;
  final int mediumEvery;
  final String Function(double) formatMajor;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final visibleHalfSteps = (size.height / 2 / pixelsPerStep).ceil() + 2;
    final centerStep = (current / step).round();
    final minStep = (min / step).round();

    for (var s = centerStep - visibleHalfSteps;
        s <= centerStep + visibleHalfSteps;
        s++) {
      if (s < minStep) continue;
      final val = s * step;
      final y = centerY - ((val - current) / step) * pixelsPerStep;
      if (y < -12 || y > size.height + 12) continue;

      final distNorm = ((y - centerY).abs() / (size.height / 2)).clamp(0.0, 1.0);
      final alpha = (1.0 - distNorm * 0.72).clamp(0.18, 1.0);
      final isMajor = s % majorEvery == 0;
      final isMedium = s % mediumEvery == 0;

      final paint = Paint()
        ..color = (isMajor ? RemahColors.onSurface : RemahColors.onSurface72)
            .withValues(alpha: alpha)
        ..strokeWidth = isMajor ? 1.8 : 1.1
        ..strokeCap = StrokeCap.round;

      final tickLen = isMajor ? 22.0 : (isMedium ? 14.0 : 8.0);
      canvas.drawLine(
        Offset(size.width - 12 - tickLen, y),
        Offset(size.width - 12, y),
        paint,
      );

      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(
            text: formatMajor(val),
            style: RemahTypography.caption.copyWith(
              fontSize: 11.5,
              color: RemahColors.onSurface.withValues(alpha: alpha),
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(12, y - tp.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalCarouselPainter old) =>
      old.current != current || old.min != min;
}

/// Uncapped horizontal carousel ruler: fixed center pointer, ticks scroll smoothly.
class _HorizontalCarouselRuler extends StatefulWidget {
  const _HorizontalCarouselRuler({
    super.key,
    required this.min,
    required this.step,
    required this.majorEvery,
    required this.mediumEvery,
    required this.value,
    required this.onChanged,
  });

  final double min;
  final double step;
  final int majorEvery;
  final int mediumEvery;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_HorizontalCarouselRuler> createState() =>
      _HorizontalCarouselRulerState();
}

class _HorizontalCarouselRulerState extends State<_HorizontalCarouselRuler>
    with SingleTickerProviderStateMixin {
  static const double _pixelsPerStep = 12.0;
  late double _current;
  late final AnimationController _animCtrl;
  Animation<double>? _anim;
  int _lastTick = 0;

  @override
  void initState() {
    super.initState();
    _current = widget.value;
    _lastTick = (_current / widget.step).round();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        if (_anim != null) {
          setState(() => _current = _anim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant _HorizontalCarouselRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.value - _current).abs() > 0.05 && !_animCtrl.isAnimating) {
      _animateTo(widget.value, notify: false);
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _animateTo(double target, {bool notify = true}) {
    final safe = target < widget.min ? widget.min : target;
    final snapped = (safe / widget.step).round() * widget.step;
    _animCtrl.stop();
    _anim = Tween<double>(begin: _current, end: snapped).animate(
      CurvedAnimation(parent: _animCtrl, curve: RemahMotion.easeOut),
    );
    _animCtrl.forward(from: 0);
    if (notify) widget.onChanged(snapped);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _animCtrl.stop();
    final raw = _current - (d.delta.dx / _pixelsPerStep) * widget.step;
    final next = raw < widget.min ? widget.min : raw;
    setState(() => _current = next);
    final tick = (next / widget.step).round();
    if (tick != _lastTick) {
      _lastTick = tick;
      HapticFeedback.selectionClick();
      widget.onChanged(tick * widget.step);
    }
  }

  void _onDragEnd(DragEndDetails d) {
    final velSteps =
        -(d.velocity.pixelsPerSecond.dx / _pixelsPerStep) * widget.step;
    final projected = _current + (velSteps * 0.14).clamp(-15.0, 15.0);
    _animateTo(projected);
  }

  @override
  Widget build(BuildContext context) {
    const double height = 90;

    return GestureDetector(
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: SizedBox(
        width: double.infinity,
        height: height + 18,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: double.infinity,
                height: height,
                color: RemahColors.surface,
                child: Stack(
                  children: [
                    CustomPaint(
                      size: const Size(double.infinity, height),
                      painter: _HorizontalCarouselPainter(
                        current: _current,
                        min: widget.min,
                        step: widget.step,
                        pixelsPerStep: _pixelsPerStep,
                        majorEvery: widget.majorEvery,
                        mediumEvery: widget.mediumEvery,
                      ),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: 2,
                        height: height,
                        color: RemahColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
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
  }
}

class _HorizontalCarouselPainter extends CustomPainter {
  const _HorizontalCarouselPainter({
    required this.current,
    required this.min,
    required this.step,
    required this.pixelsPerStep,
    required this.majorEvery,
    required this.mediumEvery,
  });

  final double current;
  final double min;
  final double step;
  final double pixelsPerStep;
  final int majorEvery;
  final int mediumEvery;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final visibleHalfSteps = (size.width / 2 / pixelsPerStep).ceil() + 2;
    final centerStep = (current / step).round();
    final minStep = (min / step).round();
    final majorStepInterval = (majorEvery / step).round();
    final mediumStepInterval = (mediumEvery / step).round();

    for (var s = centerStep - visibleHalfSteps;
        s <= centerStep + visibleHalfSteps;
        s++) {
      if (s < minStep) continue;
      final val = s * step;
      final x = centerX + ((val - current) / step) * pixelsPerStep;
      if (x < -20 || x > size.width + 20) continue;

      final distNorm = ((x - centerX).abs() / (size.width / 2)).clamp(0.0, 1.0);
      final alpha = (1.0 - distNorm * 0.72).clamp(0.18, 1.0);
      final isMajor = majorStepInterval > 0 && s % majorStepInterval == 0;
      final isMedium = mediumStepInterval > 0 && s % mediumStepInterval == 0;

      final paint = Paint()
        ..color = (isMajor ? RemahColors.onSurface : RemahColors.onSurface72)
            .withValues(alpha: alpha)
        ..strokeWidth = isMajor ? 1.8 : 1.1
        ..strokeCap = StrokeCap.round;

      final tickLen = isMajor ? 24.0 : (isMedium ? 14.0 : 8.0);
      canvas.drawLine(
        Offset(x, size.height - 14),
        Offset(x, size.height - 14 - tickLen),
        paint,
      );

      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${val.round()}',
            style: RemahTypography.caption.copyWith(
              fontSize: 11.5,
              color: RemahColors.onSurface.withValues(alpha: alpha),
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 14));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalCarouselPainter old) =>
      old.current != current || old.min != min;
}
