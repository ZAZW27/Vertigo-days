import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Opens the per-day Calorie Burn/Gain + Exercise Burn + Optional Rupiah Budget sheet.
Future<bool?> showDayTargetAndBudgetSheet(
  BuildContext context, {
  required VertigoRepository repo,
  required String entryDate,
  required int baseCalorieGoal,
}) async {
  final current = await repo.getDayTarget(entryDate);
  if (!context.mounted) return null;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RemahColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _DayTargetSheetBody(
      repo: repo,
      initial: current,
      baseCalorieGoal: baseCalorieGoal,
    ),
  );
}

/// Opens the Pre-Generate Options modal BEFORE auto-generating a day's plan!
/// Asks:
/// 1. "How much should this plan spend?" (Rp budget + Java/Standard/Balikpapan tier)
/// 2. Calorie / Burn-or-Gain target for this day
/// 3. Include Exercise Plan? (ON/OFF + target burn kcal)
/// 4. Allow non-local food ideas? + Smart Offline vs AI Generator
Future<bool?> showAutoPlanConfigSheet(
  BuildContext context, {
  required VertigoRepository repo,
  required String entryDate,
  required int baseCalorieGoal,
}) async {
  final current = await repo.getDayTarget(entryDate);
  final existingEx = await repo.getPlannedExercisesForDate(entryDate);
  if (!context.mounted) return null;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RemahColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _AutoPlanConfigSheetBody(
      repo: repo,
      initial: current,
      baseCalorieGoal: baseCalorieGoal,
      initialIncludeExercise:
          existingEx.isNotEmpty || current.burnExerciseGoal > 0,
    ),
  );
}

class _AutoPlanConfigSheetBody extends StatefulWidget {
  const _AutoPlanConfigSheetBody({
    required this.repo,
    required this.initial,
    required this.baseCalorieGoal,
    required this.initialIncludeExercise,
  });

  final VertigoRepository repo;
  final DayTargetConfig initial;
  final int baseCalorieGoal;
  final bool initialIncludeExercise;

  @override
  State<_AutoPlanConfigSheetBody> createState() =>
      _AutoPlanConfigSheetBodyState();
}

class _AutoPlanConfigSheetBodyState extends State<_AutoPlanConfigSheetBody> {
  final AiConfigStore _aiStore = AiConfigStore();

  late String _mode = widget.initial.mode;
  late int _delta = widget.initial.calorieDelta;
  late String _region = widget.initial.regionTier;
  late bool _includeExercise = true;
  bool _includeNonLocal = false;
  bool _useAi = false;
  bool _generating = false;
  String? _errorMsg;

  late final TextEditingController _budgetC = TextEditingController(
    text: (widget.initial.budgetRp != null && widget.initial.budgetRp! > 0)
        ? widget.initial.budgetRp.toString()
        : '',
  );
  late final TextEditingController _customKcalC = TextEditingController(
    text: (widget.initial.customCalorieGoal ?? widget.baseCalorieGoal)
        .toString(),
  );
  late final TextEditingController _burnExC = TextEditingController(
    text: (widget.initial.burnExerciseGoal > 0
            ? widget.initial.burnExerciseGoal
            : 300)
        .toString(),
  );

  @override
  void initState() {
    super.initState();
    _includeExercise =
        widget.initialIncludeExercise ? true : true; // default ON for full plan
  }

  @override
  void dispose() {
    _budgetC.dispose();
    _customKcalC.dispose();
    _burnExC.dispose();
    super.dispose();
  }

  int get _effectiveFoodGoal {
    if (_mode == 'custom') {
      return (int.tryParse(_customKcalC.text.trim()) ?? widget.baseCalorieGoal)
          .clamp(1000, 8000);
    }
    return (widget.baseCalorieGoal + _delta).clamp(1000, 8000);
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: RemahMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? RemahColors.accent : RemahColors.onSurface14,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          style: RemahTypography.caption.copyWith(
            color: selected ? RemahColors.text : RemahColors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Future<void> _generateNow() async {
    if (_generating) return;
    setState(() {
      _generating = true;
      _errorMsg = null;
    });

    try {
      final rawBudget =
          int.tryParse(_budgetC.text.trim().replaceAll(RegExp(r'[^0-9]'), ''));
      final budgetRp = (rawBudget != null && rawBudget > 0) ? rawBudget : null;
      final burnTarget = _includeExercise
          ? (int.tryParse(_burnExC.text.trim()) ?? 300).clamp(100, 3000)
          : 0;
      final customK = int.tryParse(_customKcalC.text.trim());

      final cfg = DayTargetConfig(
        entryDate: widget.initial.entryDate,
        mode: _mode,
        calorieDelta: _delta,
        customCalorieGoal: _mode == 'custom' ? customK : null,
        burnExerciseGoal: burnTarget,
        budgetRp: budgetRp,
        regionTier: _region,
      );
      await widget.repo.saveDayTarget(cfg);

      final foodGoal = cfg.effectiveCalorieGoal(widget.baseCalorieGoal);
      final allFoods = await widget.repo.getAllFoods();
      final favs = await widget.repo.getFavorites();
      final counts = await widget.repo.getFoodLogCounts();
      final prices = await widget.repo.getAllFoodPrices();
      final pantry = await widget.repo.getPantryStock();
      final pantryMap = {
        for (final p in pantry)
          if (p.foodId != null && p.piecesLeft > 0) p.foodId!: p,
      };
      final favIds = favs.map((f) => f.foodId).whereType<int>().toSet();

      AiConfig? aiCfg;
      if (_useAi) {
        aiCfg = await _aiStore.load();
        if (!aiCfg.hasKey) {
          setState(() {
            _generating = false;
            _errorMsg =
                'No AI API key set in Settings — switch to Smart Offline or add an API key first.';
          });
          return;
        }
      }

      for (final slot in MealSlot.values) {
        await widget.repo.clearPlannedSlot(widget.initial.entryDate, slot.label);
        List<PendingFoodDraft> drafts = [];
        if (_useAi && aiCfg != null) {
          drafts = await MealPlanEngine.autoGenerateSlotWithAi(
            slot: slot,
            allFoods: allFoods,
            dailyCalorieGoal: foodGoal,
            config: aiCfg,
            includeNonLocal: _includeNonLocal,
            dailyBudgetRp: budgetRp,
            regionTier: _region,
            pantryItems: pantry,
          );
        }
        if (drafts.isEmpty) {
          drafts = MealPlanEngine.autoGenerateSlotOffline(
            slot: slot,
            allFoods: allFoods,
            favoriteFoodIds: favIds,
            logCounts: counts,
            dailyCalorieGoal: foodGoal,
            pantryByFoodId: pantryMap,
            customPrices: prices,
            dailyBudgetRp: budgetRp,
            regionTier: _region,
            includeNonLocal: _includeNonLocal,
          );
        }
        if (drafts.isNotEmpty) {
          await widget.repo.addPlannedMealItems(
            entryDate: widget.initial.entryDate,
            slot: slot.label,
            items: drafts,
          );
        }
      }

      // Generate or clear Planned Exercises
      await widget.repo.clearPlannedExercisesForDate(widget.initial.entryDate);
      if (_includeExercise && burnTarget > 0) {
        final latestW = await widget.repo.getLatestWeight();
        final bodyKg = latestW?.weightKg ?? 70.0;
        final workouts = MealPlanEngine.autoGenerateExercisePlan(
          targetBurnKcal: burnTarget,
          bodyWeightKg: bodyKg,
        );
        await widget.repo.addPlannedExercises(
          entryDate: widget.initial.entryDate,
          items: workouts,
        );
      }

      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FoodLookupException catch (e) {
      if (mounted) {
        setState(() {
          _generating = false;
          _errorMsg = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _generating = false;
          _errorMsg = 'Generation failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: RemahColors.onSurface40,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Configure Auto-Plan',
                      style: RemahTypography.title.copyWith(
                        color: RemahColors.onSurface,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  RemahNutrientChip(
                    label: '$_effectiveFoodGoal kcal',
                    highlighted: true,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how much to spend, calorie target, and workouts for ${widget.initial.entryDate}.',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 14),

              // 1. HOW MUCH SHOULD THIS PLAN SPEND?
              Text(
                'How much should this plan spend? (Rupiah)',
                style: RemahTypography.bodyStrong.copyWith(fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(
                    label: 'No limit',
                    selected: _budgetC.text.trim().isEmpty,
                    onTap: () => setState(() => _budgetC.clear()),
                  ),
                  for (final preset in [20000, 30000, 50000, 75000, 100000])
                    _chip(
                      label: 'Rp ${(preset / 1000).round()}k',
                      selected: _budgetC.text.trim() == '$preset',
                      onTap: () =>
                          setState(() => _budgetC.text = preset.toString()),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _budgetC,
                keyboardType: TextInputType.number,
                style: RemahTypography.bodyStrong,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Custom daily budget (optional)',
                  labelStyle: RemahTypography.caption,
                  prefixText: 'Rp ',
                  filled: true,
                  fillColor: RemahColors.onSurface10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _chip(
                    label: 'Java (~20% cheaper)',
                    selected: _region == 'java',
                    onTap: () => setState(() => _region = 'java'),
                  ),
                  _chip(
                    label: 'Standard',
                    selected: _region == 'standard',
                    onTap: () => setState(() => _region = 'standard'),
                  ),
                  _chip(
                    label: 'Balikpapan / Outer (+28%)',
                    selected: _region == 'outer',
                    onTap: () => setState(() => _region = 'outer'),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. CALORIE GOAL FOR THIS DAY
              Text(
                'Calorie target',
                style: RemahTypography.bodyStrong.copyWith(fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(
                    label: 'Cut (-500)',
                    selected: _mode == 'burn' && _delta == -500,
                    onTap: () => setState(() {
                      _mode = 'burn';
                      _delta = -500;
                    }),
                  ),
                  _chip(
                    label: 'Light Cut (-300)',
                    selected: _mode == 'burn' && _delta == -300,
                    onTap: () => setState(() {
                      _mode = 'burn';
                      _delta = -300;
                    }),
                  ),
                  _chip(
                    label: 'Maintain (${widget.baseCalorieGoal})',
                    selected: _mode == 'maintain',
                    onTap: () => setState(() {
                      _mode = 'maintain';
                      _delta = 0;
                    }),
                  ),
                  _chip(
                    label: 'Gain (+300)',
                    selected: _mode == 'gain' && _delta == 300,
                    onTap: () => setState(() {
                      _mode = 'gain';
                      _delta = 300;
                    }),
                  ),
                  _chip(
                    label: 'Bulk (+500)',
                    selected: _mode == 'gain' && _delta == 500,
                    onTap: () => setState(() {
                      _mode = 'gain';
                      _delta = 500;
                    }),
                  ),
                  _chip(
                    label: 'Custom',
                    selected: _mode == 'custom',
                    onTap: () => setState(() => _mode = 'custom'),
                  ),
                ],
              ),
              if (_mode == 'custom') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customKcalC,
                  keyboardType: TextInputType.number,
                  style: RemahTypography.bodyStrong,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Custom food calorie target',
                    suffixText: 'kcal',
                    filled: true,
                    fillColor: RemahColors.onSurface10,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // 3. EXERCISE PLAN TOGGLE + TARGET BURN
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: RemahColors.onSurface10,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Include Exercise Plan',
                                style: RemahTypography.bodyStrong
                                    .copyWith(fontSize: 13.5),
                              ),
                              const Text(
                                'Adds checkable workouts so burned kcal counts as you finish them',
                                style: RemahTypography.caption,
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _includeExercise,
                          activeThumbColor: RemahColors.accent,
                          onChanged: (v) =>
                              setState(() => _includeExercise = v),
                        ),
                      ],
                    ),
                    if (_includeExercise) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final b in [150, 250, 350, 500])
                            _chip(
                              label: 'Burn $b kcal',
                              selected: _burnExC.text.trim() == '$b',
                              onTap: () =>
                                  setState(() => _burnExC.text = '$b'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _burnExC,
                        keyboardType: TextInputType.number,
                        style: RemahTypography.bodyStrong,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: 'Target exercise burn',
                          labelStyle: RemahTypography.caption,
                          suffixText: 'kcal',
                          filled: true,
                          fillColor: RemahColors.onSurface10,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 4. NON-LOCAL FOODS & ENGINE OPTIONS
              Row(
                children: [
                  Expanded(
                    child: _chip(
                      label: _includeNonLocal
                          ? 'Non-local ideas: ON'
                          : 'Local foods only',
                      selected: _includeNonLocal,
                      onTap: () => setState(
                          () => _includeNonLocal = !_includeNonLocal),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _chip(
                      label: _useAi ? 'AI Generator' : 'Smart Offline',
                      selected: _useAi,
                      onTap: () => setState(() => _useAi = !_useAi),
                    ),
                  ),
                ],
              ),
              if (_errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMsg!,
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.accent,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              RemahPrimaryButton(
                label: _generating ? 'Generating plan...' : 'Generate Day Plan',
                onPressed: _generating ? null : _generateNow,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayTargetSheetBody extends StatefulWidget {
  const _DayTargetSheetBody({
    required this.repo,
    required this.initial,
    required this.baseCalorieGoal,
  });

  final VertigoRepository repo;
  final DayTargetConfig initial;
  final int baseCalorieGoal;

  @override
  State<_DayTargetSheetBody> createState() => _DayTargetSheetBodyState();
}

class _DayTargetSheetBodyState extends State<_DayTargetSheetBody> {
  late String _mode = widget.initial.mode;
  late int _delta = widget.initial.calorieDelta;
  late String _region = widget.initial.regionTier;
  late final TextEditingController _customKcalC = TextEditingController(
    text: (widget.initial.customCalorieGoal ?? widget.baseCalorieGoal)
        .toString(),
  );
  late final TextEditingController _burnExC = TextEditingController(
    text: widget.initial.burnExerciseGoal > 0
        ? widget.initial.burnExerciseGoal.toString()
        : '',
  );
  late final TextEditingController _budgetC = TextEditingController(
    text: (widget.initial.budgetRp != null && widget.initial.budgetRp! > 0)
        ? widget.initial.budgetRp.toString()
        : '',
  );

  @override
  void dispose() {
    _customKcalC.dispose();
    _burnExC.dispose();
    _budgetC.dispose();
    super.dispose();
  }

  int get _previewFoodGoal {
    if (_mode == 'custom') {
      return (int.tryParse(_customKcalC.text.trim()) ?? widget.baseCalorieGoal)
          .clamp(1000, 8000);
    }
    return (widget.baseCalorieGoal + _delta).clamp(1000, 8000);
  }

  Future<void> _save() async {
    final customK = int.tryParse(_customKcalC.text.trim());
    final burnK = (int.tryParse(_burnExC.text.trim()) ?? 0).clamp(0, 5000);
    final rawBudget =
        int.tryParse(_budgetC.text.trim().replaceAll(RegExp(r'[^0-9]'), ''));
    final cfg = DayTargetConfig(
      entryDate: widget.initial.entryDate,
      mode: _mode,
      calorieDelta: _delta,
      customCalorieGoal: _mode == 'custom' ? customK : null,
      burnExerciseGoal: burnK,
      budgetRp: (rawBudget != null && rawBudget > 0) ? rawBudget : null,
      regionTier: _region,
    );
    await widget.repo.saveDayTarget(cfg);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: RemahMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? RemahColors.accent : RemahColors.onSurface14,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: RemahTypography.caption.copyWith(
            color: selected ? RemahColors.text : RemahColors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: RemahColors.onSurface40,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Day Goal & Budget',
                    style: RemahTypography.title.copyWith(
                      color: RemahColors.onSurface,
                      fontSize: 18,
                    ),
                  ),
                  RemahNutrientChip(
                    label: '$_previewFoodGoal kcal',
                    highlighted: true,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Set how much you want to burn, eat, or spend on ${widget.initial.entryDate}.',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 14),
              const Text('Calorie goal for this day',
                  style: RemahTypography.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _choiceChip(
                    label: 'Cut (-500)',
                    selected: _mode == 'burn' && _delta == -500,
                    onTap: () => setState(() {
                      _mode = 'burn';
                      _delta = -500;
                    }),
                  ),
                  _choiceChip(
                    label: 'Light Cut (-300)',
                    selected: _mode == 'burn' && _delta == -300,
                    onTap: () => setState(() {
                      _mode = 'burn';
                      _delta = -300;
                    }),
                  ),
                  _choiceChip(
                    label: 'Maintain (${widget.baseCalorieGoal})',
                    selected: _mode == 'maintain',
                    onTap: () => setState(() {
                      _mode = 'maintain';
                      _delta = 0;
                    }),
                  ),
                  _choiceChip(
                    label: 'Lean Gain (+300)',
                    selected: _mode == 'gain' && _delta == 300,
                    onTap: () => setState(() {
                      _mode = 'gain';
                      _delta = 300;
                    }),
                  ),
                  _choiceChip(
                    label: 'Bulk (+500)',
                    selected: _mode == 'gain' && _delta == 500,
                    onTap: () => setState(() {
                      _mode = 'gain';
                      _delta = 500;
                    }),
                  ),
                  _choiceChip(
                    label: 'Custom kcal',
                    selected: _mode == 'custom',
                    onTap: () => setState(() => _mode = 'custom'),
                  ),
                ],
              ),
              if (_mode == 'custom') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _customKcalC,
                  keyboardType: TextInputType.number,
                  style: RemahTypography.bodyStrong,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Custom food calorie target',
                    suffixText: 'kcal',
                    filled: true,
                    fillColor: RemahColors.onSurface10,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _burnExC,
                keyboardType: TextInputType.number,
                style: RemahTypography.bodyStrong,
                decoration: InputDecoration(
                  labelText: 'Exercise calories to burn today (optional)',
                  labelStyle: RemahTypography.caption,
                  hintText: 'e.g. 350',
                  suffixText: 'kcal',
                  filled: true,
                  fillColor: RemahColors.onSurface10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Food money budget for this day (optional · Rupiah)',
                style: RemahTypography.label,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _choiceChip(
                    label: 'No limit',
                    selected: _budgetC.text.trim().isEmpty,
                    onTap: () => setState(() => _budgetC.clear()),
                  ),
                  for (final preset in [25000, 35000, 50000, 75000, 100000])
                    _choiceChip(
                      label: 'Rp ${(preset / 1000).round()}k',
                      selected: _budgetC.text.trim() == '$preset',
                      onTap: () =>
                          setState(() => _budgetC.text = preset.toString()),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _budgetC,
                keyboardType: TextInputType.number,
                style: RemahTypography.bodyStrong,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Or type custom daily budget (Rp)',
                  labelStyle: RemahTypography.caption,
                  hintText: 'Leave blank to skip money tracking',
                  prefixText: 'Rp ',
                  filled: true,
                  fillColor: RemahColors.onSurface10,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Regional price range (chicken ~10k in Java vs ~15–20k in Balikpapan)',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  _choiceChip(
                    label: 'Java (~20% cheaper)',
                    selected: _region == 'java',
                    onTap: () => setState(() => _region = 'java'),
                  ),
                  _choiceChip(
                    label: 'Standard',
                    selected: _region == 'standard',
                    onTap: () => setState(() => _region = 'standard'),
                  ),
                  _choiceChip(
                    label: 'Balikpapan / Outer (+28%)',
                    selected: _region == 'outer',
                    onTap: () => setState(() => _region = 'outer'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              RemahPrimaryButton(
                label: 'Save day target',
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the Smart Meal Picker & Auto-Generator modal for [entryDate].
/// Always calls [onChanged] whenever items are added/generated so even swiping
/// down to dismiss refreshes Diary & Plan immediately!
Future<void> showSmartMealPickerModal(
  BuildContext context, {
  required VertigoRepository repo,
  required String entryDate,
  required int effectiveCalorieGoal,
  MealSlot initialSlot = MealSlot.morning,
  VoidCallback? onChanged,
}) async {
  final allFoods = await repo.getAllFoods();
  final favs = await repo.getFavorites();
  final logCounts = await repo.getFoodLogCounts();
  final dayTarget = await repo.getDayTarget(entryDate);
  final prices = await repo.getAllFoodPrices();
  final pantry = await repo.getPantryStock();

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SmartMealPickerModal(
      repo: repo,
      entryDate: entryDate,
      initialSlot: initialSlot,
      allFoods: allFoods,
      favoriteFoodIds: favs.map((f) => f.foodId).whereType<int>().toSet(),
      logCounts: logCounts,
      effectiveCalorieGoal: effectiveCalorieGoal,
      initialDayTarget: dayTarget,
      customPrices: prices,
      pantryItems: pantry,
      onMutated: onChanged,
    ),
  ).whenComplete(() {
    onChanged?.call();
  });
}

class _SmartMealPickerModal extends StatefulWidget {
  const _SmartMealPickerModal({
    required this.repo,
    required this.entryDate,
    required this.initialSlot,
    required this.allFoods,
    required this.favoriteFoodIds,
    required this.logCounts,
    required this.effectiveCalorieGoal,
    required this.initialDayTarget,
    required this.customPrices,
    required this.pantryItems,
    this.onMutated,
  });

  final VertigoRepository repo;
  final String entryDate;
  final MealSlot initialSlot;
  final List<Food> allFoods;
  final Set<int> favoriteFoodIds;
  final Map<int, int> logCounts;
  final int effectiveCalorieGoal;
  final DayTargetConfig initialDayTarget;
  final Map<int, FoodPriceRange> customPrices;
  final List<PantryStockItem> pantryItems;
  final VoidCallback? onMutated;

  @override
  State<_SmartMealPickerModal> createState() => _SmartMealPickerModalState();
}

class _SmartMealPickerModalState extends State<_SmartMealPickerModal> {
  final AiConfigStore _aiStore = AiConfigStore();
  final TextEditingController _searchC = TextEditingController();

  late MealSlot _slot = widget.initialSlot;
  late DayTargetConfig _dayTarget = widget.initialDayTarget;
  late Map<int, FoodPriceRange> _prices = Map.of(widget.customPrices);

  String _query = '';
  bool _includeNonLocal = false;
  bool _aiLoading = false;
  String? _bannerMsg;
  bool _bannerIsError = false;
  List<DiaryEntryWithItems> _plannedEntries = [];

  Map<int, PantryStockItem> get _pantryByFoodId => {
        for (final p in widget.pantryItems)
          if (p.foodId != null && p.piecesLeft > 0) p.foodId!: p,
      };

  @override
  void initState() {
    super.initState();
    _refreshPlanned();
  }

  @override
  void dispose() {
    _searchC.dispose();
    super.dispose();
  }

  Future<void> _refreshPlanned() async {
    final rows = await widget.repo.getPlannedEntriesForDate(widget.entryDate);
    if (!mounted) return;
    setState(() => _plannedEntries = rows);
  }

  DiaryEntryWithItems? _plannedFor(MealSlot s) {
    final tag = 'Plan · ${s.label}';
    return _plannedEntries.where((e) => e.entry.rawText == tag).firstOrNull;
  }

  int _addedCountForFoodInSlot(String foodName) {
    final entry = _plannedFor(_slot);
    if (entry == null) return 0;
    return entry.items
        .where((i) => i.name.toLowerCase() == foodName.toLowerCase())
        .length;
  }

  void _showInModalFeedback(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _bannerMsg = msg;
      _bannerIsError = isError;
    });
  }

  Future<void> _addLocalFood(Food food) async {
    final targetKcal =
        widget.effectiveCalorieGoal * _slot.calorieShare * 0.45;
    final pItem = _pantryByFoodId[food.id];
    final grams = MealPlanEngine.adequateGramsForTarget(
      food,
      targetKcal: targetKcal,
      pantryItem: pItem,
    );
    String? portionLabel;
    if (pItem != null && pItem.gramsPerPiece > 0) {
      final pcs = (grams / pItem.gramsPerPiece).round();
      if (pcs >= 1) portionLabel = '$pcs pcs';
    }
    await widget.repo.addPlannedMealItems(
      entryDate: widget.entryDate,
      slot: _slot.label,
      items: [
        PendingFoodDraft.fromFood(
          food,
          grams: grams,
          portionLabel: portionLabel,
        ),
      ],
    );
    HapticFeedback.selectionClick();
    widget.onMutated?.call();
    await _refreshPlanned();
    _showInModalFeedback('Added ${food.name} (${grams.round()} g) to ${_slot.label}');
  }

  Future<void> _addCatalogMeal(NonLocalCatalogMeal meal) async {
    await widget.repo.addPlannedMealItems(
      entryDate: widget.entryDate,
      slot: _slot.label,
      items: [meal.toDraft()],
    );
    HapticFeedback.selectionClick();
    widget.onMutated?.call();
    await _refreshPlanned();
    _showInModalFeedback('Added ${meal.name} to ${_slot.label}');
  }

  bool _fillingOffline = false;

  Future<void> _autoFillOffline() async {
    if (_fillingOffline || _aiLoading) return;
    _fillingOffline = true;
    final targetSlot = _slot;
    try {
      await widget.repo.clearPlannedSlot(widget.entryDate, targetSlot.label);
      final drafts = MealPlanEngine.autoGenerateSlotOffline(
        slot: targetSlot,
        allFoods: widget.allFoods,
        favoriteFoodIds: widget.favoriteFoodIds,
        logCounts: widget.logCounts,
        dailyCalorieGoal: widget.effectiveCalorieGoal,
        pantryByFoodId: _pantryByFoodId,
        customPrices: _prices,
        dailyBudgetRp: _dayTarget.budgetRp,
        regionTier: _dayTarget.regionTier,
        includeNonLocal: _includeNonLocal,
      );
      if (drafts.isEmpty) {
        _showInModalFeedback(
          'No foods available yet to auto-fill.',
          isError: true,
        );
        return;
      }
      await widget.repo.addPlannedMealItems(
        entryDate: widget.entryDate,
        slot: targetSlot.label,
        items: drafts,
      );
      HapticFeedback.mediumImpact();
      widget.onMutated?.call();
      await _refreshPlanned();
      final names = drafts.map((d) => d.name).join(' + ');
      _showInModalFeedback('Auto-filled ${targetSlot.label}: $names');
    } finally {
      _fillingOffline = false;
    }
  }

  Future<void> _autoFillAi() async {
    if (_aiLoading || _fillingOffline) return;
    final targetSlot = _slot;
    setState(() {
      _aiLoading = true;
      _bannerMsg = 'Asking AI to build a balanced ${targetSlot.mealType}...';
      _bannerIsError = false;
    });
    try {
      final config = await _aiStore.load();
      final drafts = await MealPlanEngine.autoGenerateSlotWithAi(
        slot: targetSlot,
        allFoods: widget.allFoods,
        dailyCalorieGoal: widget.effectiveCalorieGoal,
        config: config,
        includeNonLocal: _includeNonLocal,
        dailyBudgetRp: _dayTarget.budgetRp,
        regionTier: _dayTarget.regionTier,
        pantryItems: widget.pantryItems,
      );
      if (!mounted) return;
      if (drafts.isEmpty) {
        _showInModalFeedback(
          'AI returned no items — try turning "Allow non-local foods" ON or tap Auto-fill.',
          isError: true,
        );
        return;
      }
      await widget.repo.clearPlannedSlot(widget.entryDate, targetSlot.label);
      await widget.repo.addPlannedMealItems(
        entryDate: widget.entryDate,
        slot: targetSlot.label,
        items: drafts,
      );
      HapticFeedback.mediumImpact();
      widget.onMutated?.call();
      await _refreshPlanned();
      _showInModalFeedback(
        'AI planned ${targetSlot.label}: ${drafts.map((d) => d.name).join(" + ")}',
      );
    } on FoodLookupException catch (e) {
      _showInModalFeedback(e.message, isError: true);
    } catch (e) {
      _showInModalFeedback('AI Suggest failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  Future<void> _editBudgetInline() async {
    final updated = await showDayTargetAndBudgetSheet(
      context,
      repo: widget.repo,
      entryDate: widget.entryDate,
      baseCalorieGoal: widget.effectiveCalorieGoal,
    );
    if (updated == true) {
      final next = await widget.repo.getDayTarget(widget.entryDate);
      widget.onMutated?.call();
      if (mounted) setState(() => _dayTarget = next);
    }
  }

  Future<void> _editFoodPriceDialog(Food food, double refGrams) async {
    final existing = _prices[food.id];
    final saved = await showDialog<FoodPriceRange>(
      context: context,
      builder: (_) => _EditFoodPriceDialog(
        food: food,
        initial: existing,
        defaultPerGrams: refGrams,
      ),
    );
    if (saved != null) {
      await widget.repo.saveFoodPrice(saved);
      final next = await widget.repo.getAllFoodPrices();
      if (mounted) setState(() => _prices = next);
    }
  }

  List<Food> _filterFoods(List<Food> list) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list.where((f) => f.name.toLowerCase().contains(q)).toList();
  }

  List<NonLocalCatalogMeal> _filterCatalog(List<NonLocalCatalogMeal> list) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list.where((m) => m.name.toLowerCase().contains(q)).toList();
  }

  Widget _buildLocalFoodRow(Food food) {
    final isFav = widget.favoriteFoodIds.contains(food.id);
    final pItem = _pantryByFoodId[food.id];
    final targetKcal =
        widget.effectiveCalorieGoal * _slot.calorieShare * 0.45;
    final sugGrams = MealPlanEngine.adequateGramsForTarget(
      food,
      targetKcal: targetKcal,
      pantryItem: pItem,
    );
    final estKcal = food.kcalPer100g != null
        ? ((food.kcalPer100g! * sugGrams) / 100.0).round()
        : null;
    final cost = MealPlanEngine.estimateFoodCostRp(
      food: food,
      grams: sugGrams,
      customPrices: _prices,
      pantryByFoodId: _pantryByFoodId,
      regionTier: _dayTarget.regionTier,
    );
    final addedCount = _addedCountForFoodInSlot(food.name);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: addedCount > 0
            ? Border.all(color: RemahColors.accent, width: 1.3)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isFav) ...[
                      const Icon(
                        Icons.star_rounded,
                        size: 15,
                        color: RemahColors.accent,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        food.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RemahTypography.bodyStrong.copyWith(fontSize: 14),
                      ),
                    ),
                    if (pItem != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${pItem.piecesLeft.round()} pcs left',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.text,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${sugGrams.round()} g${estKcal != null ? " · ~$estKcal kcal" : ""}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RemahTypography.caption,
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => _editFoodPriceDialog(food, sugGrams),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.onSurface14,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          cost.formatShort(),
                          style: RemahTypography.caption.copyWith(
                            fontSize: 10,
                            color: cost.usedPantryStock
                                ? RemahColors.accent
                                : RemahColors.onSurface72,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _addLocalFood(food),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: RemahMotion.fast,
              padding: EdgeInsets.symmetric(
                horizontal: addedCount > 0 ? 10 : 8,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: RemahColors.accent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    addedCount > 0 ? Icons.check_rounded : Icons.add_rounded,
                    size: 16,
                    color: RemahColors.text,
                  ),
                  if (addedCount > 0) ...[
                    const SizedBox(width: 3),
                    Text(
                      '$addedCount',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogMealRow(NonLocalCatalogMeal meal) {
    final estKcal = ((meal.kcalPer100g * meal.defaultGrams) / 100.0).round();
    final cost = MealPlanEngine.estimateCatalogMealCostRp(
      meal,
      regionTier: _dayTarget.regionTier,
    );
    final addedCount = _addedCountForFoodInSlot(meal.name);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: addedCount > 0
            ? Border.all(color: RemahColors.accent, width: 1.3)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        meal.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RemahTypography.bodyStrong.copyWith(fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: RemahColors.onSurface14,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'New idea',
                        style: RemahTypography.caption.copyWith(
                          fontSize: 9.5,
                          color: RemahColors.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${meal.portionLabel} (${meal.defaultGrams.round()} g) · ~$estKcal kcal · ${cost.formatShort()}',
                  style: RemahTypography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _addCatalogMeal(meal),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: addedCount > 0 ? 10 : 8,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: RemahColors.accent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    addedCount > 0 ? Icons.check_rounded : Icons.add_rounded,
                    size: 16,
                    color: RemahColors.text,
                  ),
                  if (addedCount > 0) ...[
                    const SizedBox(width: 3),
                    Text(
                      '$addedCount',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final split = MealPlanEngine.splitBySlot(
      allFoods: widget.allFoods,
      slot: _slot,
      favoriteFoodIds: widget.favoriteFoodIds,
      logCounts: widget.logCounts,
      pantryByFoodId: _pantryByFoodId,
      includeNonLocal: _includeNonLocal,
    );
    final recommended = _filterFoods(split.recommended);
    final nonLocal = _filterCatalog(split.nonLocalIdeas);
    final others = _filterFoods(split.others);

    final activeEntry = _plannedFor(_slot);
    final activeSlotKcal = activeEntry == null
        ? 0
        : activeEntry.items.fold(0.0, (s, i) => s + (i.kcal ?? 0)).round();
    final targetSlotKcal =
        (widget.effectiveCalorieGoal * _slot.calorieShare).round();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: const BoxDecoration(
        color: RemahColors.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: RemahColors.text.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Plan ${_slot.label} (${_slot.mealType})',
                            style: RemahTypography.title.copyWith(fontSize: 19),
                          ),
                          Text(
                            '$activeSlotKcal / ~$targetSlotKcal kcal planned',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.text64,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'Done',
                        style: RemahTypography.bodyStrong.copyWith(
                          color: RemahColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Search input
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: RemahColors.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: TextField(
                    controller: _searchC,
                    style: RemahTypography.body
                        .copyWith(color: RemahColors.onSurface),
                    cursorColor: RemahColors.accent,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      icon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: RemahColors.onSurface72,
                      ),
                      hintText: 'Search foods...',
                      hintStyle: RemahTypography.body
                          .copyWith(color: RemahColors.onSurface72),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Option toggles: Non-local foods ON/OFF + Optional Daily Budget
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(
                            () => _includeNonLocal = !_includeNonLocal),
                        child: AnimatedContainer(
                          duration: RemahMotion.fast,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _includeNonLocal
                                ? RemahColors.accent
                                : RemahColors.dayFill,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _includeNonLocal
                                    ? Icons.check_circle_rounded
                                    : Icons.public_rounded,
                                size: 14,
                                color: RemahColors.text,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  _includeNonLocal
                                      ? 'Non-local foods: ON'
                                      : 'Local foods only',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: RemahTypography.caption.copyWith(
                                    color: RemahColors.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _editBudgetInline,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: (_dayTarget.budgetRp ?? 0) > 0
                              ? RemahColors.accent
                              : RemahColors.dayFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 14,
                              color: RemahColors.text,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              (_dayTarget.budgetRp ?? 0) > 0
                                  ? 'Rp ${(_dayTarget.budgetRp! / 1000).round()}k/day'
                                  : 'Set Rp budget',
                              style: RemahTypography.caption.copyWith(
                                color: RemahColors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Auto-fill (offline) + AI Suggest + Full Day Config buttons
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: _autoFillOffline,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: RemahColors.accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Auto ${_slot.mealType}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: GestureDetector(
                        onTap: _aiLoading ? null : _autoFillAi,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: RemahColors.surface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_aiLoading) ...[
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: RemahColors.accent,
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ] else ...[
                                const Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 13,
                                  color: RemahColors.accent,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  _aiLoading ? 'Generating...' : 'AI Slot',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: RemahTypography.caption.copyWith(
                                    color: RemahColors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () async {
                        final generated = await showAutoPlanConfigSheet(
                          context,
                          repo: widget.repo,
                          entryDate: widget.entryDate,
                          baseCalorieGoal: widget.effectiveCalorieGoal,
                        );
                        if (generated == true) {
                          final nextTarget =
                              await widget.repo.getDayTarget(widget.entryDate);
                          widget.onMutated?.call();
                          await _refreshPlanned();
                          if (mounted) {
                            setState(() {
                              _dayTarget = nextTarget;
                              _bannerMsg =
                                  'Full day plan generated (${nextTarget.shortBadge(widget.effectiveCalorieGoal)})!';
                              _bannerIsError = false;
                            });
                          }
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: RemahColors.accent),
                        ),
                        child: Text(
                          'Auto Day ⚙',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Live in-modal feedback banner (never hidden behind the modal!)
              if (_bannerMsg != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _bannerIsError
                        ? const Color(0xFF6B3A36)
                        : RemahColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _bannerMsg!,
                    style: RemahTypography.caption.copyWith(
                      color: RemahColors.onSurface,
                    ),
                  ),
                ),
              // Currently planned items in this slot (removable right here!)
              if (activeEntry != null && activeEntry.items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SizedBox(
                    height: 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: activeEntry.items.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (context, idx) {
                        final it = activeEntry.items[idx];
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: RemahColors.accent32,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: RemahColors.accent),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${it.name} (${it.grams?.round() ?? 100}g)',
                                style: RemahTypography.caption.copyWith(
                                  color: RemahColors.text,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () async {
                                  await widget.repo.deletePlannedItem(it.id);
                                  widget.onMutated?.call();
                                  await _refreshPlanned();
                                },
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: RemahColors.text,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              // Scrollable sections: Recommended, Non-local ideas (when ON), and Others
              Flexible(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  children: [
                    if (recommended.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Recommended for ${_slot.mealType}',
                          style: RemahTypography.label.copyWith(
                            color: RemahColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ...recommended.map(_buildLocalFoodRow),
                      const SizedBox(height: 8),
                    ],
                    if (_includeNonLocal && nonLocal.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Non-local Meal Ideas (${_slot.mealType})',
                          style: RemahTypography.label.copyWith(
                            color: RemahColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ...nonLocal.map(_buildCatalogMealRow),
                      const SizedBox(height: 8),
                    ],
                    if (others.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Others',
                          style: RemahTypography.label.copyWith(
                            color: RemahColors.text64,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ...others.map(_buildLocalFoodRow),
                    ],
                  ],
                ),
              ),
              // Bottom pinned row of 3 buttons: Morning | Noon | Night
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: RemahColors.bg,
                  border: Border(
                    top: BorderSide(
                      color: RemahColors.text.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Row(
                  children: MealSlot.values.map((s) {
                    final active = s == _slot;
                    final count = _plannedFor(s)?.items.length ?? 0;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: s != MealSlot.night ? 8 : 0,
                        ),
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _slot = s;
                            _bannerMsg = null;
                          }),
                          behavior: HitTestBehavior.opaque,
                          child: AnimatedContainer(
                            duration: RemahMotion.fast,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: active
                                  ? RemahColors.accent
                                  : RemahColors.surface,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              count > 0 ? '${s.label} ($count)' : s.label,
                              style: RemahTypography.bodyStrong.copyWith(
                                fontSize: 13,
                                color: active
                                    ? RemahColors.text
                                    : RemahColors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditFoodPriceDialog extends StatefulWidget {
  const _EditFoodPriceDialog({
    required this.food,
    this.initial,
    required this.defaultPerGrams,
  });

  final Food food;
  final FoodPriceRange? initial;
  final double defaultPerGrams;

  @override
  State<_EditFoodPriceDialog> createState() => _EditFoodPriceDialogState();
}

class _EditFoodPriceDialogState extends State<_EditFoodPriceDialog> {
  late final TextEditingController _minC = TextEditingController(
    text: widget.initial?.priceMinRp.toString() ?? '',
  );
  late final TextEditingController _maxC = TextEditingController(
    text: widget.initial?.priceMaxRp.toString() ?? '',
  );
  late final TextEditingController _gramsC = TextEditingController(
    text: (widget.initial?.perGrams ?? widget.defaultPerGrams)
        .round()
        .toString(),
  );

  @override
  void dispose() {
    _minC.dispose();
    _maxC.dispose();
    _gramsC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        '${widget.food.name} price range (optional)',
        style: RemahTypography.title.copyWith(
          color: RemahColors.onSurface,
          fontSize: 16,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _minC,
            keyboardType: TextInputType.number,
            style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
            decoration: const InputDecoration(
              labelText: 'Min price (Rp, e.g. 10000)',
              prefixText: 'Rp ',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _maxC,
            keyboardType: TextInputType.number,
            style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
            decoration: const InputDecoration(
              labelText: 'Max price (Rp, e.g. 20000)',
              prefixText: 'Rp ',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _gramsC,
            keyboardType: TextInputType.number,
            style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
            decoration: const InputDecoration(
              labelText: 'For portion weight (g)',
              suffixText: 'g',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Cancel',
            style: TextStyle(color: RemahColors.onSurface72),
          ),
        ),
        TextButton(
          onPressed: () {
            final mn = int.tryParse(_minC.text.trim()) ?? 0;
            final mx = int.tryParse(_maxC.text.trim()) ?? mn;
            final g = double.tryParse(_gramsC.text.trim()) ?? 100.0;
            if (mn <= 0) return;
            Navigator.of(context).pop(
              FoodPriceRange(
                foodId: widget.food.id,
                priceMinRp: mn,
                priceMaxRp: mx >= mn ? mx : mn,
                perGrams: g > 0 ? g : 100.0,
              ),
            );
          },
          child: const Text(
            'Save',
            style: TextStyle(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}
