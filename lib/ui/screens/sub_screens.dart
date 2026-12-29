import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Screen 19: Multi-step First Launch onboarding
/// Step 1: Date of birth -> Step 2: Height & Weight -> Step 3: Goals & Local Storage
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
  final _pageController = PageController();
  int _step = 0; // 0 = DOB, 1 = Height & Weight, 2 = Goals & Storage

  DateTime? _birthDate;
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _kcalController = TextEditingController(text: '2000');
  final _carbsController = TextEditingController(text: '250');
  final _proteinController = TextEditingController(text: '100');
  final _fatController = TextEditingController(text: '65');
  bool _saveLocally = true;
  bool _saving = false;

  @override
  void dispose() {
    _pageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _kcalController.dispose();
    _carbsController.dispose();
    _proteinController.dispose();
    _fatController.dispose();
    super.dispose();
  }

  int? get _ageYears {
    final dob = _birthDate;
    if (dob == null) return null;
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 22, now.month, now.day),
      firstDate: DateTime(1930),
      lastDate: DateTime(now.year - 10, 12, 31),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: RemahColors.accent,
              onPrimary: RemahColors.text,
              surface: RemahColors.bg,
              onSurface: RemahColors.text,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _birthDate = picked);
    }
  }

  void _prefillSuggestedGoalsIfReady() {
    final h =
        double.tryParse(_heightController.text.trim().replaceAll(',', '.'));
    final w =
        double.tryParse(_weightController.text.trim().replaceAll(',', '.'));
    final age = _ageYears;
    if (h != null && h > 100 && w != null && w > 30 && age != null && age > 0) {
      // Male Mifflin-St Jeor at light-moderate activity (1.375), floor 1500 kcal
      final bmr = (10 * w) + (6.25 * h) - (5 * age) + 5;
      final suggested = (bmr * 1.375).round().clamp(1500, 4500);
      final protein = (w * 1.6).round().clamp(60, 220);
      final fat = ((suggested * 0.25) / 9).round().clamp(40, 130);
      final carbs =
          ((suggested - protein * 4 - fat * 9) / 4).round().clamp(80, 500);
      _kcalController.text = suggested.toString();
      _proteinController.text = protein.toString();
      _fatController.text = fat.toString();
      _carbsController.text = carbs.toString();
    }
  }

  void _goToStep(int next) {
    if (next == 2) _prefillSuggestedGoalsIfReady();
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
      initialWeightKg:
          double.tryParse(_weightController.text.trim().replaceAll(',', '.')),
      heightCm:
          double.tryParse(_heightController.text.trim().replaceAll(',', '.')),
      birthDate: _birthDate != null
          ? DateFormat('yyyy-MM-dd').format(_birthDate!)
          : null,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (widget.onCompleted != null) {
      widget.onCompleted!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Widget _numField(String label, TextEditingController c, String suffix) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: RemahTypography.bodyStrong,
            cursorColor: RemahColors.accent,
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              suffixText: suffix,
              suffixStyle: RemahTypography.caption,
              contentPadding: const EdgeInsets.only(top: 4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: 'Welcome to Vertigo',
              showBack: !widget.isInitialFlow,
              trailing: Text(
                'Step ${_step + 1} of 3',
                style: RemahTypography.label.copyWith(
                  color: RemahColors.text64,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (_step + 1) / 3,
                  minHeight: 4,
                  backgroundColor: RemahColors.dayFill,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(RemahColors.accent),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildDobStep(),
                  _buildBodyStep(),
                  _buildGoalsStep(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: RemahTapScale(
                        onTap: () => _goToStep(_step - 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: RemahColors.dayFill,
                            borderRadius: BorderRadius.circular(
                              RemahSpacing.buttonRadius,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Back',
                            style: RemahTypography.bodyStrong.copyWith(
                              color: RemahColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: RemahPrimaryButton(
                      label: _step < 2
                          ? 'Continue'
                          : (_saving ? 'Saving...' : 'Get started'),
                      onPressed: _saving
                          ? null
                          : () {
                              if (_step < 2) {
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

  Widget _buildDobStep() {
    final dobText = _birthDate != null
        ? '${DateFormat('d MMM yyyy').format(_birthDate!)} (${_ageYears ?? '-'} yrs)'
        : 'Tap to select date of birth';
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        Text(
          'When were you born?',
          style: RemahTypography.title.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 6),
        Text(
          'Used to estimate your daily calories and body fat range accurately on your phone.',
          style: RemahTypography.label.copyWith(color: RemahColors.text64),
        ),
        const SizedBox(height: 18),
        RemahSurfaceCard(
          onTap: _pickBirthDate,
          child: Row(
            children: [
              const Icon(
                Icons.cake_outlined,
                color: RemahColors.accent,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Date of birth', style: RemahTypography.caption),
                    const SizedBox(height: 2),
                    Text(dobText, style: RemahTypography.bodyStrong),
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
      ],
    );
  }

  Widget _buildBodyStep() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        Text(
          'Your height & weight',
          style: RemahTypography.title.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 6),
        Text(
          'Used for BMI, exercise calorie burn, and goal estimates. You can update these anytime.',
          style: RemahTypography.label.copyWith(color: RemahColors.text64),
        ),
        const SizedBox(height: 18),
        RemahSurfaceCard(
          child: Column(
            children: [
              _numField('Height', _heightController, 'cm'),
              const SizedBox(height: 10),
              _numField('Current weight', _weightController, 'kg'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGoalsStep() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        Text(
          'Your daily goals',
          style: RemahTypography.title.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 6),
        Text(
          'Suggested from your stats (estimate). Adjust freely anytime.',
          style: RemahTypography.label.copyWith(color: RemahColors.text64),
        ),
        const SizedBox(height: 14),
        RemahSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _numField('Calorie goal', _kcalController, 'kcal'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _numField('Carbs', _carbsController, 'g')),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField('Protein', _proteinController, 'g')),
                  const SizedBox(width: 8),
                  Expanded(child: _numField('Fat', _fatController, 'g')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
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
}

/// Screen 21: Weekly summary
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Weekly Summary'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: const [
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('This week', style: RemahTypography.bodyStrong),
                        SizedBox(height: 10),
                        Text('Avg 0 kcal / day',
                            style: RemahTypography.display),
                        SizedBox(height: 8),
                        Text(
                          'Weekly calories, macros, and weight change will appear here once you log entries.',
                          style: RemahTypography.label,
                        ),
                      ],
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
}

/// Screen 22: Water tracker
class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> {
  int _glasses = 0;
  final int _goal = 8;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Water'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  children: [
                    RemahSurfaceCard(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.water_drop_outlined,
                            size: 36,
                            color: RemahColors.accent,
                          ),
                          const SizedBox(height: 8),
                          RemahFadeSlideSwitcher(
                            vertical: true,
                            child: Text(
                              '$_glasses / $_goal glasses',
                              key: ValueKey(_glasses),
                              style: RemahTypography.display,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_glasses * 250} / ${_goal * 250} ml',
                            style: RemahTypography.label,
                          ),
                          const SizedBox(height: 14),
                          RemahProgressBar(
                            progress: _goal > 0 ? _glasses / _goal : 0,
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: RemahSecondaryButton(
                                  label: 'Undo',
                                  onPressed: _glasses > 0
                                      ? () => setState(() => _glasses--)
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RemahPrimaryButton(
                                  label: '+1 glass',
                                  onPressed: () => setState(() => _glasses++),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Screen 23: Goal calculator (male only — no sex selector)
class GoalCalculatorScreen extends StatefulWidget {
  const GoalCalculatorScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<GoalCalculatorScreen> createState() => _GoalCalculatorScreenState();
}

class _GoalCalculatorScreenState extends State<GoalCalculatorScreen> {
  int _activityIndex = 2; // Moderate
  int _goalIndex = 1; // Maintain

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Goal Calculator'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your stats', style: RemahTypography.bodyStrong),
                        SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                                child: RemahInputTile(label: 'Age', value: '—')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Height (cm)', value: '—')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Weight (kg)', value: '—')),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Activity level',
                      style: RemahTypography.bodyStrong
                          .copyWith(color: RemahColors.text)),
                  const SizedBox(height: 6),
                  RemahSegmentedControl(
                    options: const ['Low', 'Light', 'Moderate', 'High'],
                    selectedIndex: _activityIndex,
                    onSelect: (i) => setState(() => _activityIndex = i),
                  ),
                  const SizedBox(height: 12),
                  Text('Goal',
                      style: RemahTypography.bodyStrong
                          .copyWith(color: RemahColors.text)),
                  const SizedBox(height: 6),
                  RemahSegmentedControl(
                    options: const ['Lose', 'Maintain', 'Gain'],
                    selectedIndex: _goalIndex,
                    onSelect: (i) => setState(() => _goalIndex = i),
                  ),
                  const SizedBox(height: 14),
                  const RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Suggested daily target (estimate)',
                            style: RemahTypography.label),
                        SizedBox(height: 6),
                        Text('2,000 kcal', style: RemahTypography.display),
                        SizedBox(height: 4),
                        Text(
                          'Mifflin-St Jeor formula. All values stay editable.',
                          style: RemahTypography.caption,
                        ),
                      ],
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
}

/// Screen 24: Reminders
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  final Map<String, bool> _enabled = {
    'Breakfast · 07:30': false,
    'Lunch · 12:30': false,
    'Dinner · 19:00': false,
    'Drink water · 10:00': false,
    'Morning weigh-in · 07:00': false,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Reminders'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  RemahSurfaceCard(
                    child: Column(
                      children: _enabled.entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.key,
                                  style: RemahTypography.bodyStrong,
                                ),
                              ),
                              RemahToggle(
                                value: entry.value,
                                onChanged: (v) =>
                                    setState(() => _enabled[entry.key] = v),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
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
}

/// Screen 25–27: Photo logging
class PhotoLoggingScreen extends StatelessWidget {
  const PhotoLoggingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Log from Photo'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  children: [
                    RemahSurfaceCard(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.photo_camera_outlined,
                            size: 40,
                            color: RemahColors.accent,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Requires internet & Gemini API key',
                            style: RemahTypography.bodyStrong,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Take or pick a meal photo, then review and edit detected foods and grams before saving.',
                            textAlign: TextAlign.center,
                            style: RemahTypography.label,
                          ),
                          const SizedBox(height: 18),
                          RemahPrimaryButton(
                            label: 'Take photo',
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Photo detection activates in Phase 6.'),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          RemahSecondaryButton(
                            label: 'Choose from gallery',
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Photo detection activates in Phase 6.'),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
