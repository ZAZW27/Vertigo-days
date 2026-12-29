import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Screen 21: Weekly summary (real 7-day SQLite aggregation + prev/next week + copy summary)
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  late DateTime _weekStart = _startOfWeek(DateTime.now());
  UserSetting? _settings;
  Map<String, ({double kcal, double carbs, double protein, double fat})> _byDay =
      {};

  DateTime _startOfWeek(DateTime d) {
    final clean = DateTime(d.year, d.month, d.day);
    return clean.subtract(Duration(days: clean.weekday - 1));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final startStr = DateFormat('yyyy-MM-dd').format(_weekStart);
    final endStr = DateFormat('yyyy-MM-dd')
        .format(_weekStart.add(const Duration(days: 6)));
    final rows = await _repo.getDailyTotalsRange(startStr, endStr);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _byDay = {
        for (final r in rows)
          r.date: (
            kcal: r.kcal,
            carbs: r.carbs,
            protein: r.protein,
            fat: r.fat,
          ),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final goal = _settings?.calorieGoal ?? 2000;
    final weekEnd = _weekStart.add(const Duration(days: 6));
    final rangeLabel =
        '${DateFormat('d MMM').format(_weekStart)} – ${DateFormat('d MMM yyyy').format(weekEnd)}';

    final days = List.generate(7, (i) => _weekStart.add(Duration(days: i)));
    final loggedDays = _byDay.values.where((v) => v.kcal > 0).toList();
    final avgKcal = loggedDays.isEmpty
        ? 0
        : (loggedDays.fold(0.0, (s, v) => s + v.kcal) / loggedDays.length)
            .round();
    final avgCarbs = loggedDays.isEmpty
        ? 0
        : (loggedDays.fold(0.0, (s, v) => s + v.carbs) / loggedDays.length)
            .round();
    final avgProtein = loggedDays.isEmpty
        ? 0
        : (loggedDays.fold(0.0, (s, v) => s + v.protein) / loggedDays.length)
            .round();
    final avgFat = loggedDays.isEmpty
        ? 0
        : (loggedDays.fold(0.0, (s, v) => s + v.fat) / loggedDays.length)
            .round();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: 'Weekly Summary',
              trailing: IconButton(
                onPressed: () {
                  final text =
                      'Vertigo Weekly Summary ($rangeLabel)\nAvg: $avgKcal / $goal kcal · C ${avgCarbs}g · P ${avgProtein}g · F ${avgFat}g';
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Summary copied to clipboard')),
                  );
                },
                icon: const Icon(Icons.share_outlined, color: RemahColors.text),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () {
                          setState(() => _weekStart =
                              _weekStart.subtract(const Duration(days: 7)));
                          _load();
                        },
                        icon: const Icon(Icons.chevron_left_rounded,
                            color: RemahColors.text),
                      ),
                      Text(
                        rangeLabel,
                        style: RemahTypography.bodyStrong
                            .copyWith(color: RemahColors.text),
                      ),
                      IconButton(
                        onPressed: () {
                          setState(() => _weekStart =
                              _weekStart.add(const Duration(days: 7)));
                          _load();
                        },
                        icon: const Icon(Icons.chevron_right_rounded,
                            color: RemahColors.text),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Daily average',
                                style: RemahTypography.bodyStrong),
                            Text('Goal $goal kcal',
                                style: RemahTypography.label),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text('$avgKcal kcal / day',
                            style: RemahTypography.display),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            RemahNutrientChip(label: 'Carbs ${avgCarbs}g'),
                            RemahNutrientChip(label: 'Protein ${avgProtein}g'),
                            RemahNutrientChip(label: 'Fat ${avgFat}g'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Calories by day',
                            style: RemahTypography.bodyStrong),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: days.map((d) {
                            final key = DateFormat('yyyy-MM-dd').format(d);
                            final kcal = _byDay[key]?.kcal ?? 0;
                            final ratio = (kcal / (goal * 1.2)).clamp(0.0, 1.0);
                            return Column(
                              children: [
                                Text(
                                  kcal > 0 ? '${kcal.round()}' : '-',
                                  style: RemahTypography.caption
                                      .copyWith(fontSize: 9.5),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  width: 24,
                                  height: 96,
                                  alignment: Alignment.bottomCenter,
                                  decoration: BoxDecoration(
                                    color: RemahColors.onSurface10,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: FractionallySizedBox(
                                    heightFactor: ratio,
                                    child: Container(
                                      width: 24,
                                      decoration: BoxDecoration(
                                        color: RemahColors.accent,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  DateFormat('E').format(d).substring(0, 2),
                                  style: RemahTypography.caption,
                                ),
                              ],
                            );
                          }).toList(),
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

/// Screen 22: Water tracker (persisted to SQLite water_logs)
class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  int _glasses = 0;
  int _goal = 8;

  String get _todayKey => DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final glasses = await _repo.getWaterGlassesForDate(_todayKey);
    if (!mounted) return;
    setState(() {
      _goal = settings.waterGoalGlasses;
      _glasses = glasses;
    });
  }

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
                                      ? () async {
                                          await _repo
                                              .undoLastWaterGlass(_todayKey);
                                          _load();
                                        }
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RemahPrimaryButton(
                                  label: '+1 glass',
                                  onPressed: () async {
                                    await _repo.addWaterGlass(_todayKey);
                                    _load();
                                  },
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

/// Screen 23: Goal calculator (male-only Mifflin-St Jeor, min 1500 kcal, applies to SQLite)
class GoalCalculatorScreen extends StatefulWidget {
  const GoalCalculatorScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<GoalCalculatorScreen> createState() => _GoalCalculatorScreenState();
}

class _GoalCalculatorScreenState extends State<GoalCalculatorScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  final _ageC = TextEditingController(text: '24');
  final _heightC = TextEditingController(text: '170');
  final _weightC = TextEditingController(text: '68');
  int _activityIndex = 2; // 0=1.2, 1=1.375, 2=1.55, 3=1.725
  int _goalIndex = 1; // 0=Lose (-500), 1=Maintain (0), 2=Gain (+300)

  static const _multipliers = [1.2, 1.375, 1.55, 1.725];
  static const _adjustments = [-500, 0, 300];

  @override
  void initState() {
    super.initState();
    _prefillFromDb();
  }

  @override
  void dispose() {
    _ageC.dispose();
    _heightC.dispose();
    _weightC.dispose();
    super.dispose();
  }

  Future<void> _prefillFromDb() async {
    final s = await widget.db.getSettings();
    final w = await _repo.getLatestWeight();
    if (!mounted) return;
    setState(() {
      if (s.heightCm != null) _heightC.text = s.heightCm!.round().toString();
      if (w != null) _weightC.text = w.weightKg.toStringAsFixed(1);
      if (s.birthDate != null) {
        final dob = DateTime.tryParse(s.birthDate!);
        if (dob != null) {
          final age = DateTime.now().year - dob.year;
          _ageC.text = age.clamp(12, 100).toString();
        }
      }
    });
  }

  ({int kcal, int carbs, int protein, int fat}) get _calculated {
    final age = double.tryParse(_ageC.text.trim()) ?? 24;
    final h = double.tryParse(_heightC.text.trim().replaceAll(',', '.')) ?? 170;
    final w = double.tryParse(_weightC.text.trim().replaceAll(',', '.')) ?? 68;
    // Male Mifflin-St Jeor: 10*kg + 6.25*cm - 5*age + 5
    final bmr = (10 * w) + (6.25 * h) - (5 * age) + 5;
    final tdee = bmr * _multipliers[_activityIndex];
    final target = (tdee + _adjustments[_goalIndex]).round();
    final safeKcal = target < 1500 ? 1500 : target;
    final protein = (w * 1.6).round().clamp(60, 260);
    final fat = ((safeKcal * 0.25) / 9).round().clamp(40, 160);
    final carbs = ((safeKcal - protein * 4 - fat * 9) / 4).round().clamp(60, 650);
    return (kcal: safeKcal, carbs: carbs, protein: protein, fat: fat);
  }

  Widget _statBox(String label, TextEditingController c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
            onChanged: (_) => setState(() {}),
            style: RemahTypography.bodyStrong,
            cursorColor: RemahColors.accent,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.only(top: 4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calc = _calculated;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Goal Calculator'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Your stats',
                            style: RemahTypography.bodyStrong),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: _statBox('Age', _ageC)),
                            const SizedBox(width: 8),
                            Expanded(child: _statBox('Height (cm)', _heightC)),
                            const SizedBox(width: 8),
                            Expanded(child: _statBox('Weight (kg)', _weightC)),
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
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Suggested daily target (estimate)',
                            style: RemahTypography.label),
                        const SizedBox(height: 6),
                        Text(
                          '${NumberFormat('#,###').format(calc.kcal)} kcal',
                          style: RemahTypography.display,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            RemahNutrientChip(label: 'Carbs ${calc.carbs}g'),
                            RemahNutrientChip(
                                label: 'Protein ${calc.protein}g'),
                            RemahNutrientChip(label: 'Fat ${calc.fat}g'),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Mifflin-St Jeor (male, minimum 1,500 kcal). All values remain editable in Settings.',
                          style: RemahTypography.caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  RemahPrimaryButton(
                    label: 'Apply to daily goals',
                    onPressed: () async {
                      await _repo.updateSettings(
                        UserSettingsCompanion(
                          calorieGoal: Value(calc.kcal),
                          carbsGoalG: Value(calc.carbs),
                          proteinGoalG: Value(calc.protein),
                          fatGoalG: Value(calc.fat),
                        ),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Daily goals updated!')),
                      );
                      Navigator.of(context).pop();
                    },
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

/// Screen 24: Reminders (Android notification scheduling wired in Phase 6)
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

/// Screen 25–27: Photo logging (wired in Phase 6)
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
                            'Requires internet & a (+ camera) AI model',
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
                                    'Photo detection activates in Phase 6.',
                                  ),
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
                                    'Photo detection activates in Phase 6.',
                                  ),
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
