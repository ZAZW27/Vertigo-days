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
/// Step 2: Select Height (tap-to-type + cm/ft live conversion + vertical carousel ruler)
/// Step 3: Select Weight (tap-to-type + kg/lbs live conversion + horizontal carousel ruler + live BMI)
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
  static const double _minHeightCm = 100;
  static const double _maxHeightCm = 240;
  static const double _minWeightKg = 30;
  static const double _maxWeightKg = 200;
  static const double _lbsPerKg = 2.2046226218;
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
  late int _selectedMonth = 3; // 1..12
  late int _selectedDay = 13; // 1..31
  late int _selectedYear = DateTime.now().year - 22;

  late final FixedExtentScrollController _monthCtrl =
      FixedExtentScrollController(initialItem: _selectedMonth - 1);
  late final FixedExtentScrollController _dayCtrl =
      FixedExtentScrollController(initialItem: _selectedDay - 1);
  late final FixedExtentScrollController _yearCtrl =
      FixedExtentScrollController(initialItem: _selectedYear - _minYear);

  // Step 2: Height (stored in cm; unit toggle converts live)
  double _heightCm = 170;
  bool _useFeet = false;

  // Step 3: Weight (stored in kg; unit toggle converts live)
  double _weightKg = 68.0;
  bool _useLbs = false;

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

  double get _bmi {
    final m = _heightCm / 100.0;
    if (m <= 0) return 0;
    return _weightKg / (m * m);
  }

  String get _kemenkesBmiLabel {
    final b = _bmi;
    if (b < 17.0) return 'Sangat kurus';
    if (b < 18.5) return 'Kurus';
    if (b <= 25.0) return 'Normal';
    if (b <= 27.0) return 'Gemuk';
    return 'Obesitas';
  }

  String _formatHeightDisplay() {
    if (!_useFeet) {
      return _heightCm == _heightCm.roundToDouble()
          ? _heightCm.round().toString()
          : _heightCm.toStringAsFixed(1);
    }
    final totalInches = (_heightCm / _cmPerInch).round();
    final ft = totalInches ~/ 12;
    final inches = totalInches % 12;
    return "$ft'$inches\"";
  }

  String _formatWeightDisplay() {
    final val = _useLbs ? _weightKg * _lbsPerKg : _weightKg;
    return val == val.roundToDouble()
        ? val.round().toString()
        : val.toStringAsFixed(1);
  }

  Future<void> _typeHeight() async {
    if (!_useFeet) {
      final entered = await showDialog<double>(
        context: context,
        builder: (_) => _SingleNumberDialog(
          title: 'Enter height',
          suffix: 'cm',
          initialValue: _heightCm,
          min: _minHeightCm,
          max: _maxHeightCm,
        ),
      );
      if (entered != null) {
        setState(() => _heightCm = entered.clamp(_minHeightCm, _maxHeightCm));
      }
    } else {
      final totalInches = (_heightCm / _cmPerInch).round();
      final enteredCm = await showDialog<double>(
        context: context,
        builder: (_) => _FeetInchesDialog(
          initialFeet: totalInches ~/ 12,
          initialInches: totalInches % 12,
        ),
      );
      if (enteredCm != null) {
        setState(() => _heightCm = enteredCm.clamp(_minHeightCm, _maxHeightCm));
      }
    }
  }

  Future<void> _typeWeight() async {
    final currentInUnit = _useLbs ? _weightKg * _lbsPerKg : _weightKg;
    final minUnit = _useLbs ? _minWeightKg * _lbsPerKg : _minWeightKg;
    final maxUnit = _useLbs ? _maxWeightKg * _lbsPerKg : _maxWeightKg;

    final entered = await showDialog<double>(
      context: context,
      builder: (_) => _SingleNumberDialog(
        title: 'Enter weight',
        suffix: _useLbs ? 'lbs' : 'kg',
        initialValue: currentInUnit,
        min: minUnit,
        max: maxUnit,
      ),
    );
    if (entered != null) {
      final kg = _useLbs ? entered / _lbsPerKg : entered;
      setState(() => _weightKg = kg.clamp(_minWeightKg, _maxWeightKg));
    }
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
      initialWeightKg: double.parse(_weightKg.toStringAsFixed(1)),
      heightCm: double.parse(_heightCm.toStringAsFixed(1)),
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

  // --- STEP 2: Select Height (carousel vertical ruler + cm/ft toggle + tap to type) ---

  Widget _buildHeightCarouselStep() {
    // Carousel value in current unit (cm: 100..240 step 1; ft/in: 40..94 inches step 1)
    final double minVal = _useFeet ? 40 : _minHeightCm;
    final double maxVal = _useFeet ? 94 : _maxHeightCm;
    final double currentVal = _useFeet
        ? (_heightCm / _cmPerInch).clamp(minVal, maxVal)
        : _heightCm.clamp(minVal, maxVal);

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
                const SizedBox(height: 10),
                // Tap big number to type exact height
                RemahTapScale(
                  onTap: _typeHeight,
                  haptic: true,
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            _formatHeightDisplay(),
                            style: RemahTypography.display.copyWith(
                              fontSize: _useFeet ? 46 : 56,
                              height: 1.05,
                              fontWeight: FontWeight.w600,
                              color: RemahColors.text,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.edit_rounded,
                            size: 18,
                            color: RemahColors.text48,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tap to type',
                        style: RemahTypography.caption.copyWith(
                          color: RemahColors.text48,
                        ),
                      ),
                    ],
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
                      setState(() => _useFeet = i == 1);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          _VerticalCarouselRuler(
            key: ValueKey('height-ruler-$_useFeet'),
            min: minVal,
            max: maxVal,
            step: 1,
            majorEvery: _useFeet ? 12 : 10,
            mediumEvery: _useFeet ? 6 : 5,
            value: currentVal,
            formatMajor: (v) => _useFeet ? "${v.round() ~/ 12}'" : '${v.round()}',
            onChanged: (v) {
              setState(() {
                _heightCm = _useFeet
                    ? (v * _cmPerInch).clamp(_minHeightCm, _maxHeightCm)
                    : v.clamp(_minHeightCm, _maxHeightCm);
              });
            },
          ),
        ],
      ),
    );
  }

  // --- STEP 3: Select Weight (carousel horizontal ruler + kg/lbs toggle + tap to type + live BMI) ---

  Widget _buildWeightCarouselStep() {
    final double minVal = _useLbs ? 66 : _minWeightKg;
    final double maxVal = _useLbs ? 440 : _maxWeightKg;
    final double step = _useLbs ? 1.0 : 0.5;
    final double currentVal = _useLbs
        ? (_weightKg * _lbsPerKg).clamp(minVal, maxVal)
        : _weightKg.clamp(minVal, maxVal);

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
          const SizedBox(height: 10),
          // Tap big number to type exact weight
          RemahTapScale(
            onTap: _typeWeight,
            haptic: true,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _formatWeightDisplay(),
                      style: RemahTypography.display.copyWith(
                        fontSize: 58,
                        height: 1.05,
                        fontWeight: FontWeight.w600,
                        color: RemahColors.text,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.edit_rounded,
                      size: 18,
                      color: RemahColors.text48,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Tap to type',
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.text48,
                  ),
                ),
              ],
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
                setState(() => _useLbs = i == 1);
              },
            ),
          ),
          const SizedBox(height: 28),
          _HorizontalCarouselRuler(
            key: ValueKey('weight-ruler-$_useLbs'),
            min: minVal,
            max: maxVal,
            step: step,
            majorEvery: _useLbs ? 10 : 5,
            mediumEvery: _useLbs ? 5 : 1,
            value: currentVal,
            onChanged: (v) {
              setState(() {
                _weightKg = _useLbs
                    ? (v / _lbsPerKg).clamp(_minWeightKg, _maxWeightKg)
                    : v.clamp(_minWeightKg, _maxWeightKg);
              });
            },
          ),
          const SizedBox(height: 20),
          // Live Kemenkes BMI preview chip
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

/// Vertical carousel ruler: fixed center pointer, numbers & ticks glide past it.
class _VerticalCarouselRuler extends StatefulWidget {
  const _VerticalCarouselRuler({
    super.key,
    required this.min,
    required this.max,
    required this.step,
    required this.majorEvery,
    required this.mediumEvery,
    required this.value,
    required this.formatMajor,
    required this.onChanged,
  });

  final double min;
  final double max;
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
    final clamped = target.clamp(widget.min, widget.max);
    final snapped = (clamped / widget.step).round() * widget.step;
    _animCtrl.stop();
    _anim = Tween<double>(begin: _current, end: snapped).animate(
      CurvedAnimation(parent: _animCtrl, curve: RemahMotion.easeOut),
    );
    _animCtrl.forward(from: 0);
    if (notify) widget.onChanged(snapped);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _animCtrl.stop();
    // Dragging down pulls larger (upper) numbers down to the center pointer
    final next =
        (_current + (d.delta.dy / _pixelsPerStep) * widget.step)
            .clamp(widget.min, widget.max);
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
    const double height = 320;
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
                        max: widget.max,
                        step: widget.step,
                        pixelsPerStep: _pixelsPerStep,
                        majorEvery: widget.majorEvery,
                        mediumEvery: widget.mediumEvery,
                        formatMajor: widget.formatMajor,
                      ),
                    ),
                    // Fixed center gold indicator line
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
            // Fixed center pointer triangle on the right edge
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
    required this.max,
    required this.step,
    required this.pixelsPerStep,
    required this.majorEvery,
    required this.mediumEvery,
    required this.formatMajor,
  });

  final double current;
  final double min;
  final double max;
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
    final maxStep = (max / step).round();

    for (var s = centerStep - visibleHalfSteps;
        s <= centerStep + visibleHalfSteps;
        s++) {
      if (s < minStep || s > maxStep) continue;
      final val = s * step;
      // Larger values sit above center, smaller below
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
      old.current != current || old.min != min || old.max != max;
}

/// Horizontal carousel ruler: fixed center pointer, numbers & ticks glide past it.
class _HorizontalCarouselRuler extends StatefulWidget {
  const _HorizontalCarouselRuler({
    super.key,
    required this.min,
    required this.max,
    required this.step,
    required this.majorEvery,
    required this.mediumEvery,
    required this.value,
    required this.onChanged,
  });

  final double min;
  final double max;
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
    final clamped = target.clamp(widget.min, widget.max);
    final snapped = (clamped / widget.step).round() * widget.step;
    _animCtrl.stop();
    _anim = Tween<double>(begin: _current, end: snapped).animate(
      CurvedAnimation(parent: _animCtrl, curve: RemahMotion.easeOut),
    );
    _animCtrl.forward(from: 0);
    if (notify) widget.onChanged(snapped);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _animCtrl.stop();
    // Dragging left pulls larger (right) numbers into the center pointer
    final next =
        (_current - (d.delta.dx / _pixelsPerStep) * widget.step)
            .clamp(widget.min, widget.max);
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
                        max: widget.max,
                        step: widget.step,
                        pixelsPerStep: _pixelsPerStep,
                        majorEvery: widget.majorEvery,
                        mediumEvery: widget.mediumEvery,
                      ),
                    ),
                    // Fixed center gold indicator line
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
            // Fixed center pointer triangle below the ruler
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
    required this.max,
    required this.step,
    required this.pixelsPerStep,
    required this.majorEvery,
    required this.mediumEvery,
  });

  final double current;
  final double min;
  final double max;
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
    final maxStep = (max / step).round();
    final majorStepInterval = (majorEvery / step).round();
    final mediumStepInterval = (mediumEvery / step).round();

    for (var s = centerStep - visibleHalfSteps;
        s <= centerStep + visibleHalfSteps;
        s++) {
      if (s < minStep || s > maxStep) continue;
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
      old.current != current || old.min != min || old.max != max;
}

/// Crash-safe StatefulWidget dialog for typing a single decimal value (cm, kg, lbs).
class _SingleNumberDialog extends StatefulWidget {
  const _SingleNumberDialog({
    required this.title,
    required this.suffix,
    required this.initialValue,
    required this.min,
    required this.max,
  });

  final String title;
  final String suffix;
  final double initialValue;
  final double min;
  final double max;

  @override
  State<_SingleNumberDialog> createState() => _SingleNumberDialogState();
}

class _SingleNumberDialogState extends State<_SingleNumberDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue == widget.initialValue.roundToDouble()
        ? widget.initialValue.round().toString()
        : widget.initialValue.toStringAsFixed(1),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    if (v == null || v < widget.min || v > widget.max) {
      setState(() {
        _error =
            'Enter between ${widget.min.round()} and ${widget.max.round()} ${widget.suffix}';
      });
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        widget.title,
        style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
      ),
      content: TextField(
        controller: _controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        onSubmitted: (_) => _submit(),
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          suffixText: widget.suffix,
          suffixStyle: RemahTypography.label,
          errorText: _error,
          errorStyle:
              RemahTypography.caption.copyWith(color: RemahColors.accent),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            'Done',
            style:
                RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}

/// Crash-safe StatefulWidget dialog for typing height in Feet & Inches.
class _FeetInchesDialog extends StatefulWidget {
  const _FeetInchesDialog({
    required this.initialFeet,
    required this.initialInches,
  });

  final int initialFeet;
  final int initialInches;

  @override
  State<_FeetInchesDialog> createState() => _FeetInchesDialogState();
}

class _FeetInchesDialogState extends State<_FeetInchesDialog> {
  late final TextEditingController _ftC =
      TextEditingController(text: widget.initialFeet.toString());
  late final TextEditingController _inC =
      TextEditingController(text: widget.initialInches.toString());

  @override
  void dispose() {
    _ftC.dispose();
    _inC.dispose();
    super.dispose();
  }

  void _submit() {
    final ft = int.tryParse(_ftC.text.trim()) ?? 0;
    final inches = int.tryParse(_inC.text.trim()) ?? 0;
    final totalInches = ft * 12 + inches;
    if (totalInches >= 40 && totalInches <= 94) {
      Navigator.of(context).pop(totalInches * 2.54);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        'Enter height',
        style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
      ),
      content: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _ftC,
              keyboardType: TextInputType.number,
              autofocus: true,
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              cursorColor: RemahColors.accent,
              decoration: const InputDecoration(
                labelText: 'Feet',
                labelStyle: RemahTypography.caption,
                suffixText: 'ft',
                suffixStyle: RemahTypography.label,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _inC,
              keyboardType: TextInputType.number,
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              cursorColor: RemahColors.accent,
              decoration: const InputDecoration(
                labelText: 'Inches',
                labelStyle: RemahTypography.caption,
                suffixText: 'in',
                suffixStyle: RemahTypography.label,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            'Done',
            style:
                RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}
