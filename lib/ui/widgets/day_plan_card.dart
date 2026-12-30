import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/exercise_picker_sheet.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
import 'package:remah/ui/widgets/smart_meal_picker_modal.dart';

class DayPlanCard extends StatefulWidget {
  const DayPlanCard({
    super.key,
    required this.repo,
    required this.date,
    this.locked = false,
    this.showLockButton = false,
    this.onToggleLock,
    this.onChanged,
    this.refreshToken = 0,
    this.isPanel = false,
  });

  final VertigoRepository repo;
  final DateTime date;
  final bool locked;
  final bool showLockButton;
  final VoidCallback? onToggleLock;
  final VoidCallback? onChanged;
  final int refreshToken;
  final bool isPanel;

  @override
  State<DayPlanCard> createState() => _DayPlanCardState();
}

class _DayPlanCardState extends State<DayPlanCard> {
  UserSetting? _settings;
  DayTargetConfig? _dayTarget;
  List<DiaryEntryWithItems> _plannedEntries = [];
  List<PlannedExerciseItem> _plannedExercises = [];
  Map<int, FoodPriceRange> _foodPrices = {};
  Map<int, PantryStockItem> _pantryByFood = {};
  int _loadGeneration = 0;
  bool _busy = false;

  DateTime get _cleanDate =>
      DateTime(widget.date.year, widget.date.month, widget.date.day);

  String get _cardDateKey => DateFormat('yyyy-MM-dd').format(_cleanDate);

  bool get _isToday {
    final now = DateTime.now();
    return _cleanDate.year == now.year &&
        _cleanDate.month == now.month &&
        _cleanDate.day == now.day;
  }

  bool get _isPast {
    final now = DateTime.now();
    final todayClean = DateTime(now.year, now.month, now.day);
    return _cleanDate.isBefore(todayClean);
  }

  String get _formattedDate =>
      '${_cleanDate.day} ${S.monthShort(_cleanDate.month)}';

  String get _titleText => _isToday
      ? '${S.todayPrefix} · $_formattedDate'
      : '${S.planPrefix} · $_formattedDate';

  @override
  void initState() {
    super.initState();
    _loadCardData();
  }

  @override
  void didUpdateWidget(covariant DayPlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dateChanged = oldWidget.date.year != widget.date.year ||
        oldWidget.date.month != widget.date.month ||
        oldWidget.date.day != widget.date.day;
    if (dateChanged || oldWidget.refreshToken != widget.refreshToken) {
      _loadCardData();
    }
  }

  Future<void> _loadCardData() async {
    final targetKey = _cardDateKey;
    final gen = ++_loadGeneration;
    final settings = await widget.repo.db.getSettings();
    final dayTarget = await widget.repo.getDayTarget(targetKey);
    final planned = await widget.repo.getPlannedEntriesForDate(targetKey);
    final plannedEx = await widget.repo.getPlannedExercisesForDate(targetKey);
    final foodPrices = await widget.repo.getAllFoodPrices();
    final pantryList = await widget.repo.getPantryStock();
    if (!mounted || gen != _loadGeneration || targetKey != _cardDateKey) return;
    setState(() {
      _settings = settings;
      _dayTarget = dayTarget;
      _plannedEntries = planned;
      _plannedExercises = plannedEx;
      _foodPrices = foodPrices;
      _pantryByFood = {
        for (final p in pantryList)
          if (p.foodId != null && p.piecesLeft > 0) p.foodId!: p,
      };
    });
  }

  Future<void> _reloadAndNotify() async {
    await _loadCardData();
    widget.onChanged?.call();
  }

  Future<void> _runGuarded(Future<void> Function() action) async {
    if (_busy || widget.locked) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  Future<void> _openSmartPlanModal(MealSlot slot, int kcalGoal) async {
    if (widget.locked || _busy) return;
    _busy = true;
    try {
      await showSmartMealPickerModal(
        context,
        repo: widget.repo,
        entryDate: _cardDateKey,
        effectiveCalorieGoal: kcalGoal,
        initialSlot: slot,
        onChanged: _reloadAndNotify,
      );
    } finally {
      _busy = false;
    }
  }

  Future<void> _autoPlanEntireDayInDiary(int baseGoal) async {
    if (widget.locked || _busy) return;
    _busy = true;
    try {
      final generated = await showAutoPlanConfigSheet(
        context,
        repo: widget.repo,
        entryDate: _cardDateKey,
        baseCalorieGoal: baseGoal,
      );
      if (generated == true && mounted) {
        await _reloadAndNotify();
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _addPlannedExerciseFromPicker() async {
    if (widget.locked || _busy) return;
    _busy = true;
    final dateKey = _cardDateKey;
    try {
      final latestWeight = await widget.repo.getLatestWeight();
      final bodyKg = latestWeight?.weightKg ?? 70.0;
      if (!mounted) return;
      final picked = await showExercisePickerSheet(
        context,
        bodyWeightKg: bodyKg,
      );
      if (picked == null || picked.items.isEmpty) return;
      await widget.repo.addPlannedExercises(
        entryDate: dateKey,
        items: picked.items,
      );
      if (!mounted) return;
      await _reloadAndNotify();
    } finally {
      _busy = false;
    }
  }

  Future<void> _editPlannedItems(
    List<EntryItem> items, {
    int initialIndex = 0,
  }) async {
    if (widget.locked || _busy) return;
    _busy = true;
    try {
      final saved = await showEditDiaryEntrySheet(
        context,
        repo: widget.repo,
        items: items,
        initialIndex: initialIndex,
      );
      if (saved == true && mounted) {
        await _reloadAndNotify();
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseGoal = _settings?.calorieGoal ?? 2000;
    final kcalGoal = _dayTarget?.effectiveCalorieGoal(baseGoal) ?? baseGoal;
    final locked = widget.locked;
    final hasAnyPlan =
        _plannedEntries.isNotEmpty || _plannedExercises.isNotEmpty;

    double totalPlannedFoodKcal = 0;
    double realisedPlannedFoodKcal = 0;
    int estMinRp = 0;
    int estMaxRp = 0;
    final region = _dayTarget?.regionTier ?? 'standard';
    final mult = MealPlanEngine.regionMultiplier(region);

    for (final e in _plannedEntries) {
      for (final it in e.items) {
        final k = it.kcal ?? 0;
        totalPlannedFoodKcal += k;
        if (it.itemStatus == 'ready') {
          realisedPlannedFoodKcal += k;
        }
        final g = it.grams ?? 100.0;
        if (it.foodId != null &&
            (_pantryByFood[it.foodId!]?.piecesLeft ?? 0) >= 1) {
          // Stocked in Pantry -> Rp 0 extra cash
        } else if (it.foodId != null && _foodPrices[it.foodId!] != null) {
          final (mn, mx) = _foodPrices[it.foodId!]!.estimateForGrams(g);
          estMinRp += ((mn * mult) / 500).round() * 500;
          estMaxRp += ((mx * mult) / 500).round() * 500;
        } else {
          final fallback = VertigoRepository.estimateDefaultPriceForFoodName(
            foodId: 0,
            name: it.name,
            portionGrams: g,
          );
          final (mn, mx) = fallback.estimateForGrams(g);
          estMinRp += ((mn * mult) / 500).round() * 500;
          estMaxRp += ((mx * mult) / 500).round() * 500;
        }
      }
    }

    final totalPlannedExBurn = _plannedExercises.fold(
      0.0,
      (s, ex) => s + ex.estimatedKcal,
    );
    final realisedPlannedExBurn = _plannedExercises
        .where((ex) => ex.isCompleted)
        .fold(0.0, (s, ex) => s + ex.estimatedKcal);

    final budgetRp = _dayTarget?.budgetRp;
    String fmtRpK(int v) => v >= 1000
        ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k'
        : '$v';
    final costSummary = estMaxRp > 0
        ? (estMinRp == estMaxRp
            ? ' · Est. Rp ${fmtRpK(estMinRp)}'
            : ' · Est. Rp ${fmtRpK(estMinRp)}–${fmtRpK(estMaxRp)}')
        : (_plannedEntries.isNotEmpty ? ' · Rp 0 (Pantry)' : '');
    final budgetSummary = (budgetRp != null && budgetRp > 0)
        ? ' / Rp ${fmtRpK(budgetRp)}'
        : '';

    final controlOpacity = locked ? 0.42 : 1.0;
    final isPanel = widget.isPanel;
    final blockBg =
        isPanel ? const Color(0xFF5A6A55) : RemahColors.onSurface10;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _titleText,
                    style: RemahTypography.bodyStrong,
                  ),
                  Text(
                    'Eaten ${realisedPlannedFoodKcal.round()} / ${totalPlannedFoodKcal.round()} kcal$costSummary$budgetSummary',
                    style: RemahTypography.caption,
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.showLockButton)
                    GestureDetector(
                      key: ValueKey('day_plan_lock_btn_$_cardDateKey'),
                      onTap: widget.onToggleLock,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: locked
                              ? RemahColors.onSurface14
                              : RemahColors.accent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          locked ? S.edit : S.done,
                          style: RemahTypography.caption.copyWith(
                            color:
                                locked ? RemahColors.accent : RemahColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  Opacity(
                    opacity: controlOpacity,
                    child: GestureDetector(
                      onTap: locked
                          ? null
                          : () => _autoPlanEntireDayInDiary(baseGoal),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.accent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              size: 13,
                              color: RemahColors.text,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Auto Day',
                              style: RemahTypography.caption.copyWith(
                                color: RemahColors.text,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: controlOpacity,
                    child: GestureDetector(
                      onTap: locked
                          ? null
                          : () =>
                              _openSmartPlanModal(MealSlot.morning, kcalGoal),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.onSurface14,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '+ Pick',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isPast && !hasAnyPlan && locked)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                S.noPlanForThisDay,
                style: RemahTypography.caption,
              ),
            )
          else ...[
            if (_isPast && !hasAnyPlan)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  S.noPlanForThisDay,
                  style: RemahTypography.caption,
                ),
              ),
            ...MealSlot.values.map((slot) {
              final tag = 'Plan · ${slot.label}';
              final entry = _plannedEntries
                  .where((e) => e.entry.rawText == tag)
                  .firstOrNull;
              final slotKcal = entry == null
                  ? 0
                  : entry.items.fold(0.0, (s, i) => s + (i.kcal ?? 0)).round();
              final allSlotDone = entry != null &&
                  entry.items.isNotEmpty &&
                  entry.items.every((i) => i.itemStatus == 'ready');

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: blockBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isPanel)
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${slot.label} · ${slot.mealType}${slotKcal > 0 ? " ($slotKcal kcal)" : ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: RemahTypography.bodyStrong
                                  .copyWith(fontSize: 13.5),
                            ),
                            Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (entry != null && entry.items.isNotEmpty)
                                  Opacity(
                                    opacity: controlOpacity,
                                    child: GestureDetector(
                                      onTap: locked
                                          ? null
                                          : () => _runGuarded(() async {
                                                await widget.repo
                                                    .setPlannedSlotCompleted(
                                                  entry.entry.id,
                                                  !allSlotDone,
                                                );
                                                HapticFeedback.selectionClick();
                                                await _reloadAndNotify();
                                              }),
                                      child: Text(
                                        allSlotDone ? 'Uncheck' : 'Check all',
                                        style:
                                            RemahTypography.caption.copyWith(
                                          color: RemahColors.accent,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                Opacity(
                                  opacity: controlOpacity,
                                  child: GestureDetector(
                                    onTap: locked
                                        ? null
                                        : () =>
                                            _openSmartPlanModal(slot, kcalGoal),
                                    child: Text(
                                      '+ Add',
                                      style: RemahTypography.caption.copyWith(
                                        color: RemahColors.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${slot.label} · ${slot.mealType}${slotKcal > 0 ? " ($slotKcal kcal)" : ""}',
                              style: RemahTypography.bodyStrong
                                  .copyWith(fontSize: 13.5),
                            ),
                          ),
                          if (entry != null && entry.items.isNotEmpty) ...[
                            Opacity(
                              opacity: controlOpacity,
                              child: GestureDetector(
                                onTap: locked
                                    ? null
                                    : () => _runGuarded(() async {
                                          await widget.repo
                                              .setPlannedSlotCompleted(
                                            entry.entry.id,
                                            !allSlotDone,
                                          );
                                          HapticFeedback.selectionClick();
                                          await _reloadAndNotify();
                                        }),
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Text(
                                    allSlotDone ? 'Uncheck' : 'Check all',
                                    style: RemahTypography.caption.copyWith(
                                      color: RemahColors.accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          Opacity(
                            opacity: controlOpacity,
                            child: GestureDetector(
                              onTap: locked
                                  ? null
                                  : () => _openSmartPlanModal(slot, kcalGoal),
                              child: Text(
                                '+ Add',
                                style: RemahTypography.caption.copyWith(
                                  color: RemahColors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (entry != null && entry.items.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      ...List.generate(entry.items.length, (pIdx) {
                        final item = entry.items[pIdx];
                        final isDone = item.itemStatus == 'ready';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            children: [
                              Opacity(
                                opacity: controlOpacity,
                                child: GestureDetector(
                                  onTap: locked
                                      ? null
                                      : () => _runGuarded(() async {
                                            await widget.repo
                                                .togglePlannedMealItemCompleted(
                                              item: item,
                                              completed: !isDone,
                                            );
                                            HapticFeedback.selectionClick();
                                            await _reloadAndNotify();
                                          }),
                                  behavior: HitTestBehavior.opaque,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Icon(
                                      isDone
                                          ? Icons.check_box_rounded
                                          : Icons
                                              .check_box_outline_blank_rounded,
                                      size: 19,
                                      color: isDone
                                          ? RemahColors.accent
                                          : RemahColors.onSurface72,
                                    ),
                                  ),
                                ),
                              ),
                              if (isPanel)
                                Expanded(
                                  child: GestureDetector(
                                    onTap: locked
                                        ? null
                                        : () => _editPlannedItems(
                                              entry.items,
                                              initialIndex: pIdx,
                                            ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: RemahTypography.body.copyWith(
                                            color: isDone
                                                ? RemahColors.onSurface72
                                                : RemahColors.onSurface,
                                            fontSize: 13,
                                            decoration: isDone
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                        Text(
                                          '${item.grams?.round() ?? 100}g · ${item.kcal?.round() ?? 0} kcal',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              RemahTypography.caption.copyWith(
                                            color: isDone
                                                ? RemahColors.accent
                                                : RemahColors.onSurface72,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else ...[
                                Expanded(
                                  child: GestureDetector(
                                    onTap: locked
                                        ? null
                                        : () => _editPlannedItems(
                                              entry.items,
                                              initialIndex: pIdx,
                                            ),
                                    child: Text(
                                      item.name,
                                      style: RemahTypography.body.copyWith(
                                        color: isDone
                                            ? RemahColors.onSurface72
                                            : RemahColors.onSurface,
                                        fontSize: 13,
                                        decoration: isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: locked
                                      ? null
                                      : () => _editPlannedItems(
                                            entry.items,
                                            initialIndex: pIdx,
                                          ),
                                  child: Text(
                                    '${item.portionLabel != null ? "${item.portionLabel} · " : ""}${item.grams?.round() ?? 100}g · ${item.kcal?.round() ?? 0} kcal',
                                    style: RemahTypography.caption.copyWith(
                                      color: isDone
                                          ? RemahColors.accent
                                          : RemahColors.onSurface72,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 6),
                              Opacity(
                                opacity: controlOpacity,
                                child: GestureDetector(
                                  onTap: locked
                                      ? null
                                      : () => _runGuarded(() async {
                                            await widget.repo
                                                .deletePlannedItem(item.id);
                                            await _reloadAndNotify();
                                          }),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: RemahColors.onSurface72,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              );
            }),

            // EXERCISE PLAN SECTION (Plan vs. Realisation Checklist)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: blockBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.fitness_center_rounded,
                        size: 15,
                        color: RemahColors.accent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _plannedExercises.isEmpty
                              ? 'Exercise Plan'
                              : 'Exercise Plan (${realisedPlannedExBurn.round()} / ${totalPlannedExBurn.round()} kcal burned)',
                          style: RemahTypography.bodyStrong
                              .copyWith(fontSize: 13.5),
                        ),
                      ),
                      Opacity(
                        opacity: controlOpacity,
                        child: GestureDetector(
                          onTap: locked ? null : _addPlannedExerciseFromPicker,
                          child: Text(
                            '+ Add',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_plannedExercises.isEmpty) ...[
                    const SizedBox(height: 4),
                    const Text(
                      'No workouts planned yet. Tap "+ Add" or "Auto Day" to build a checkable workout plan.',
                      style: RemahTypography.caption,
                    ),
                  ] else ...[
                    const SizedBox(height: 6),
                    ..._plannedExercises.map((ex) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            Opacity(
                              opacity: controlOpacity,
                              child: GestureDetector(
                                onTap: locked
                                    ? null
                                    : () => _runGuarded(() async {
                                          await widget.repo
                                              .togglePlannedExerciseCompleted(
                                            ex.id,
                                            !ex.isCompleted,
                                          );
                                          HapticFeedback.selectionClick();
                                          await _reloadAndNotify();
                                        }),
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Icon(
                                    ex.isCompleted
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    size: 19,
                                    color: ex.isCompleted
                                        ? RemahColors.accent
                                        : RemahColors.onSurface72,
                                  ),
                                ),
                              ),
                            ),
                            if (isPanel)
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${ex.exerciseName} · ${ex.subtitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: RemahTypography.body.copyWith(
                                        color: ex.isCompleted
                                            ? RemahColors.onSurface72
                                            : RemahColors.onSurface,
                                        fontSize: 13,
                                        decoration: ex.isCompleted
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    Text(
                                      '-${ex.estimatedKcal.round()} kcal',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: RemahTypography.caption.copyWith(
                                        color: ex.isCompleted
                                            ? RemahColors.accent
                                            : RemahColors.onSurface72,
                                        fontWeight: ex.isCompleted
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else ...[
                              Expanded(
                                child: Text(
                                  '${ex.exerciseName} · ${ex.subtitle}',
                                  style: RemahTypography.body.copyWith(
                                    color: ex.isCompleted
                                        ? RemahColors.onSurface72
                                        : RemahColors.onSurface,
                                    fontSize: 13,
                                    decoration: ex.isCompleted
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              Text(
                                '-${ex.estimatedKcal.round()} kcal',
                                style: RemahTypography.caption.copyWith(
                                  color: ex.isCompleted
                                      ? RemahColors.accent
                                      : RemahColors.onSurface72,
                                  fontWeight: ex.isCompleted
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(width: 6),
                            Opacity(
                              opacity: controlOpacity,
                              child: GestureDetector(
                                onTap: locked
                                    ? null
                                    : () => _runGuarded(() async {
                                          await widget.repo
                                              .deletePlannedExercise(ex.id);
                                          await _reloadAndNotify();
                                        }),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                  color: RemahColors.onSurface72,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        ],
      );

    if (isPanel) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: content,
      );
    }
    return RemahSurfaceCard(child: content);
  }
}
