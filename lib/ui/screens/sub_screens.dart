import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/reminder_service.dart';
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
  const WaterScreen({super.key, required this.db, this.entryDate});

  final AppDatabase db;
  final String? entryDate;

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  int _glasses = 0;
  int _goal = 8;
  bool _busy = false;

  String get _targetDateKey =>
      widget.entryDate ?? DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final glasses = await _repo.getWaterGlassesForDate(_targetDateKey);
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
                                  onPressed: (_glasses > 0 && !_busy)
                                      ? () async {
                                          if (_busy) return;
                                          setState(() => _busy = true);
                                          try {
                                            await _repo.undoLastWaterGlass(
                                                _targetDateKey);
                                            await _load();
                                          } finally {
                                            if (mounted) {
                                              setState(() => _busy = false);
                                            }
                                          }
                                        }
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RemahPrimaryButton(
                                  label: '+1 glass',
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          if (_busy) return;
                                          setState(() => _busy = true);
                                          try {
                                            await _repo
                                                .addWaterGlass(_targetDateKey);
                                            await _load();
                                          } finally {
                                            if (mounted) {
                                              setState(() => _busy = false);
                                            }
                                          }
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

  bool _savingGoals = false;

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
                    label: _savingGoals ? 'Saving...' : 'Apply to daily goals',
                    onPressed: _savingGoals
                        ? null
                        : () async {
                            setState(() => _savingGoals = true);
                            try {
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
                                const SnackBar(
                                    content: Text('Daily goals updated!')),
                              );
                              Navigator.of(context).pop();
                            } finally {
                              if (mounted) setState(() => _savingGoals = false);
                            }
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

/// Screen 24: Reminders (SQLite-backed + Android local daily notifications)
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<Reminder> _reminders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await widget.db.select(widget.db.reminders).get();
    if (!mounted) return;
    setState(() {
      _reminders = rows;
      _loading = false;
    });
  }

  String _fmtTime(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  Future<void> _toggleReminder(Reminder r, bool enabled) async {
    if (enabled) {
      await ReminderNotificationService.instance.requestPermission();
    }
    await (widget.db.update(widget.db.reminders)
          ..where((t) => t.id.equals(r.id)))
        .write(RemindersCompanion(enabled: Value(enabled)));
    final updated = r.copyWith(enabled: enabled);
    await ReminderNotificationService.instance.syncReminder(updated);
    await _load();
  }

  Future<void> _pickTime(Reminder r) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: r.hour, minute: r.minute),
    );
    if (picked == null) return;
    await (widget.db.update(widget.db.reminders)
          ..where((t) => t.id.equals(r.id)))
        .write(
      RemindersCompanion(
        hour: Value(picked.hour),
        minute: Value(picked.minute),
      ),
    );
    final updated = r.copyWith(hour: picked.hour, minute: picked.minute);
    await ReminderNotificationService.instance.syncReminder(updated);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Reminders'),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: RemahColors.accent,
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      children: [
                        RemahSurfaceCard(
                          child: Column(
                            children: _reminders.map((r) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () => _pickTime(r),
                                        behavior: HitTestBehavior.opaque,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              r.label,
                                              style: RemahTypography.bodyStrong,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${_fmtTime(r.hour, r.minute)} · tap to change time',
                                              style: RemahTypography.caption
                                                  .copyWith(
                                                color: RemahColors.onSurface72,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    RemahToggle(
                                      value: r.enabled,
                                      onChanged: (v) => _toggleReminder(r, v),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            'Reminders run locally on your phone with zero cloud or background tracking.',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.text64,
                            ),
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

class _EditablePhotoItem {
  _EditablePhotoItem({required this.food, required double grams})
      : nameCtrl = TextEditingController(text: food.name),
        gramsCtrl = TextEditingController(text: grams.round().toString());

  final RemoteFoodResult food;
  final TextEditingController nameCtrl;
  final TextEditingController gramsCtrl;

  double get grams =>
      (double.tryParse(gramsCtrl.text.trim().replaceAll(',', '.')) ?? 100)
          .clamp(1, 5000);

  void dispose() {
    nameCtrl.dispose();
    gramsCtrl.dispose();
  }
}

/// Screen 25–27: Photo logging (camera/gallery -> AI vision -> editable review -> Diary)
class PhotoLoggingScreen extends StatefulWidget {
  const PhotoLoggingScreen({
    super.key,
    required this.db,
    required this.entryDate,
  });

  final AppDatabase db;
  final String entryDate;

  @override
  State<PhotoLoggingScreen> createState() => _PhotoLoggingScreenState();
}

class _PhotoLoggingScreenState extends State<PhotoLoggingScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  final AiConfigStore _aiStore = AiConfigStore();
  final FoodLookupService _lookupService = FoodLookupService();
  final ImagePicker _picker = ImagePicker();

  Uint8List? _imageBytes;
  bool _analyzing = false;
  bool _saving = false;
  String? _error;
  List<_EditablePhotoItem> _detected = [];

  @override
  void dispose() {
    for (final item in _detected) {
      item.dispose();
    }
    super.dispose();
  }

  void _clearDetected() {
    for (final item in _detected) {
      item.dispose();
    }
    _detected = [];
  }

  Future<void> _pickAndAnalyze(ImageSource source) async {
    if (_analyzing || _saving) return;
    setState(() {
      _analyzing = true;
      _error = null;
    });
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 75,
      );
      if (picked == null) {
        if (mounted) setState(() => _analyzing = false);
        return;
      }
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _error = null;
        _clearDetected();
        _analyzing = false;
      });
      await _analyzeCurrentPhoto();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _error = 'Could not read photo: $e';
      });
    }
  }

  Future<void> _analyzeCurrentPhoto() async {
    if (_imageBytes == null || _analyzing) return;
    setState(() {
      _analyzing = true;
      _error = null;
    });
    try {
      final config = await _aiStore.load();
      if (!config.hasKey) {
        throw const FoodLookupException(
          LookupFailureKind.missingApiKey,
          'Add an AI API key in Settings first to use photo logging.',
        );
      }
      final results = await _lookupService.analyzeMealPhoto(
        imageBytes: _imageBytes!,
        config: config,
      );
      if (!mounted) return;
      setState(() {
        _clearDetected();
        _detected = results
            .map((r) => _EditablePhotoItem(food: r.food, grams: r.grams))
            .toList();
      });
    } on FoodLookupException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Photo analysis failed: $e');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _saveToDiary() async {
    if (_detected.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final settings = await widget.db.getSettings();
      final drafts = <PendingFoodDraft>[];
      final names = <String>[];

      for (final item in _detected) {
        final name = item.nameCtrl.text.trim().isEmpty
            ? item.food.name
            : item.nameCtrl.text.trim();
        final grams = item.grams;
        names.add('$name ${grams.round()}g');

        int? savedFoodId;
        if (settings.saveFoodsLocally) {
          savedFoodId = await _repo.saveCustomFood(
            name: name,
            kcalPer100g: item.food.kcalPer100g,
            carbsPer100g: item.food.carbsPer100g,
            proteinPer100g: item.food.proteinPer100g,
            fatPer100g: item.food.fatPer100g,
            fiberPer100g: item.food.fiberPer100g,
            sugarPer100g: item.food.sugarPer100g,
            benefitNote: item.food.benefitNote,
            source: item.food.source,
            isAiEstimate: true,
          );
        }

        final factor = grams / 100.0;
        drafts.add(
          PendingFoodDraft(
            foodId: savedFoodId,
            name: name,
            grams: grams,
            kcal: item.food.kcalPer100g != null
                ? item.food.kcalPer100g! * factor
                : null,
            carbs: item.food.carbsPer100g != null
                ? item.food.carbsPer100g! * factor
                : null,
            protein: item.food.proteinPer100g != null
                ? item.food.proteinPer100g! * factor
                : null,
            fat: item.food.fatPer100g != null
                ? item.food.fatPer100g! * factor
                : null,
            fiber: item.food.fiberPer100g != null
                ? item.food.fiberPer100g! * factor
                : null,
            sugar: item.food.sugarPer100g != null
                ? item.food.sugarPer100g! * factor
                : null,
            source: item.food.source,
            isAiEstimate: true,
          ),
        );
      }

      await _repo.createFoodEntry(
        entryDate: widget.entryDate,
        rawText: 'Photo: ${names.join(', ')}',
        items: drafts,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Log from Photo'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  RemahSurfaceCard(
                    child: Column(
                      children: [
                        if (_imageBytes != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(
                              _imageBytes!,
                              height: 180,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ] else ...[
                          const Icon(
                            Icons.photo_camera_outlined,
                            size: 40,
                            color: RemahColors.accent,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Requires internet & a (+ camera) AI model',
                            textAlign: TextAlign.center,
                            style: RemahTypography.bodyStrong,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Take or pick a meal photo, then review and edit detected foods and grams before saving.',
                            textAlign: TextAlign.center,
                            style: RemahTypography.label,
                          ),
                          const SizedBox(height: 16),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: RemahPrimaryButton(
                                label: _imageBytes == null
                                    ? 'Take photo'
                                    : 'Retake',
                                onPressed: _analyzing
                                    ? null
                                    : () => _pickAndAnalyze(ImageSource.camera),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: RemahSecondaryButton(
                                label: 'Gallery',
                                onPressed: _analyzing
                                    ? null
                                    : () =>
                                        _pickAndAnalyze(ImageSource.gallery),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_analyzing) ...[
                    const SizedBox(height: 14),
                    const RemahSurfaceCard(
                      child: Row(
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: RemahColors.accent,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Analyzing meal photo with AI...',
                              style: RemahTypography.bodyStrong,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _error!,
                            style: RemahTypography.body.copyWith(
                              color: RemahColors.accent,
                            ),
                          ),
                          if (_imageBytes != null) ...[
                            const SizedBox(height: 10),
                            RemahSecondaryButton(
                              label: 'Retry analysis',
                              onPressed: _analyzeCurrentPhoto,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_detected.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Detected foods (${_detected.length})',
                          style: RemahTypography.bodyStrong
                              .copyWith(color: RemahColors.text),
                        ),
                        const RemahNutrientChip(
                          label: 'AI estimate',
                          highlighted: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._detected.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final factor = item.grams / 100.0;
                      final kcal = item.food.kcalPer100g != null
                          ? '${(item.food.kcalPer100g! * factor).round()} kcal'
                          : '- kcal';
                      final c = item.food.carbsPer100g != null
                          ? 'C ${(item.food.carbsPer100g! * factor).round()}g'
                          : 'C -';
                      final p = item.food.proteinPer100g != null
                          ? 'P ${(item.food.proteinPer100g! * factor).round()}g'
                          : 'P -';
                      final f = item.food.fatPer100g != null
                          ? 'F ${(item.food.fatPer100g! * factor).round()}g'
                          : 'F -';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: RemahSurfaceCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: item.nameCtrl,
                                      style: RemahTypography.bodyStrong,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    child: TextField(
                                      controller: item.gramsCtrl,
                                      textAlign: TextAlign.right,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      style: RemahTypography.bodyStrong
                                          .copyWith(color: RemahColors.accent),
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        suffixText: ' g',
                                        border: InputBorder.none,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () {
                                      setState(() {
                                        final removed = _detected.removeAt(idx);
                                        removed.dispose();
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: RemahColors.onSurface72,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  RemahNutrientChip(
                                    label: kcal,
                                    highlighted: true,
                                  ),
                                  RemahNutrientChip(label: c),
                                  RemahNutrientChip(label: p),
                                  RemahNutrientChip(label: f),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                    RemahPrimaryButton(
                      label: _saving
                          ? 'Saving...'
                          : 'Add ${_detected.length} item${_detected.length == 1 ? '' : 's'} to Diary',
                      onPressed: _saving ? null : _saveToDiary,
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
