import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
import 'package:remah/ui/widgets/smart_meal_picker_modal.dart';

class _PlannedDayBundle {
  const _PlannedDayBundle({
    required this.dateStr,
    required this.date,
    required this.target,
    required this.entries,
    required this.exercises,
  });

  final String dateStr;
  final DateTime date;
  final DayTargetConfig target;
  final List<DiaryEntryWithItems> entries;
  final List<PlannedExerciseItem> exercises;

  double get totalKcal => entries.fold(
        0.0,
        (sum, e) => sum + e.items.fold(0.0, (s, i) => s + (i.kcal ?? 0)),
      );

  double get realisedFoodKcal => entries.fold(
        0.0,
        (sum, e) => sum + e.totalKcal,
      );

  double get totalExerciseBurn => exercises.fold(
        0.0,
        (sum, ex) => sum + ex.estimatedKcal,
      );

  double get realisedExerciseBurn => exercises
      .where((ex) => ex.isCompleted)
      .fold(0.0, (sum, ex) => sum + ex.estimatedKcal);
}

/// Plan Tab:
/// 1. Shows ONLY the day plans created in Diary (synced 1:1 with SQLite).
/// 2. Manages optional Pantry & Piece Stock (e.g. Roti Bondy loaf, Eggs tray,
///    So Nice pack) so piece-based packs count down automatically and cost Rp 0
///    extra cash when auto-generating within a daily Rupiah budget!
class PlanScreen extends StatefulWidget {
  const PlanScreen({
    super.key,
    required this.db,
    this.onJumpToDiaryDate,
  });

  final AppDatabase db;
  final void Function(
    DateTime date, {
    bool openTodayPanel,
    bool scrollToPlanCard,
  })? onJumpToDiaryDate;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);

  UserSetting? _settings;
  DayTargetConfig? _tomorrowTarget;
  List<_PlannedDayBundle> _plannedDays = [];
  List<PantryStockItem> _pantry = [];
  List<Food> _allFoods = [];
  bool _loading = true;
  bool _generatingPlan = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final dates = await _repo.getAllPlannedDates();
    final bundles = <_PlannedDayBundle>[];
    for (final d in dates) {
      final entries = await _repo.getPlannedEntriesForDate(d);
      final exercises = await _repo.getPlannedExercisesForDate(d);
      if (entries.isEmpty && exercises.isEmpty) continue;
      final target = await _repo.getDayTarget(d);
      final parsedDate = DateTime.tryParse(d) ?? DateTime.now();
      bundles.add(
        _PlannedDayBundle(
          dateStr: d,
          date: parsedDate,
          target: target,
          entries: entries,
          exercises: exercises,
        ),
      );
    }
    final pantry = await _repo.getPantryStock();
    final foods = await _repo.getAllFoods();
    final now = DateTime.now();
    final tmrwStr = DateFormat('yyyy-MM-dd').format(
      DateTime(now.year, now.month, now.day).add(const Duration(days: 1)),
    );
    final tomorrowTarget = await _repo.getDayTarget(tmrwStr);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _tomorrowTarget = tomorrowTarget;
      _plannedDays = bundles;
      _pantry = pantry;
      _allFoods = foods;
      _loading = false;
    });
  }

  String _friendlyDateLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final clean = DateTime(d.year, d.month, d.day);
    final diff = clean.difference(today).inDays;
    final formatted = DateFormat('EEE, d MMM').format(clean);
    if (diff == 0) return 'Today · $formatted';
    if (diff == 1) return 'Tomorrow · $formatted';
    return formatted;
  }

  Future<void> _openAddPantryDialog() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AddPantryPackDialog(
        repo: _repo,
        allFoods: _allFoods,
      ),
    );
    if (added == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseGoal = _settings?.calorieGoal ?? 2000;
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day)
        .add(const Duration(days: 1));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plans & Pantry',
                      style: RemahTypography.title.copyWith(fontSize: 22),
                    ),
                    Text(
                      'Plans created in Diary + your piece-based food stock',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.text64,
                      ),
                    ),
                  ],
                ),
              ),
              if (_tomorrowTarget?.autoGenerated == true)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Plan already generated',
                      style: RemahTypography.caption.copyWith(
                        fontSize: 10.5,
                        color: RemahColors.text64,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    GestureDetector(
                      onTap: _generatingPlan
                          ? null
                          : () async {
                              setState(() => _generatingPlan = true);
                              try {
                                final tmrwStr =
                                    DateFormat('yyyy-MM-dd').format(tomorrow);
                                final generated = await showAutoPlanConfigSheet(
                                  context,
                                  repo: _repo,
                                  entryDate: tmrwStr,
                                  baseCalorieGoal: baseGoal,
                                  confirmIfAlreadyGenerated: true,
                                );
                                if (generated == true && mounted) {
                                  await _load();
                                  widget.onJumpToDiaryDate?.call(
                                    tomorrow,
                                    scrollToPlanCard: true,
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => _generatingPlan = false);
                                }
                              }
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.dayFill,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: RemahColors.accent),
                        ),
                        child: Text(
                          'Generate again',
                          style: RemahTypography.caption.copyWith(
                            fontSize: 11,
                            color: RemahColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              else
                GestureDetector(
                  onTap: _generatingPlan
                      ? null
                      : () async {
                          setState(() => _generatingPlan = true);
                          try {
                            final tmrwStr =
                                DateFormat('yyyy-MM-dd').format(tomorrow);
                            final generated = await showAutoPlanConfigSheet(
                              context,
                              repo: _repo,
                              entryDate: tmrwStr,
                              baseCalorieGoal: baseGoal,
                            );
                            if (generated == true && mounted) {
                              await _load();
                              widget.onJumpToDiaryDate?.call(
                                tomorrow,
                                scrollToPlanCard: true,
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _generatingPlan = false);
                            }
                          }
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: RemahColors.accent,
                      borderRadius: BorderRadius.circular(14),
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
                          'Auto Tmrw',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (widget.onJumpToDiaryDate != null) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => widget.onJumpToDiaryDate!(tomorrow),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: RemahColors.dayFill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: RemahColors.accent),
                    ),
                    child: Text(
                      'Open Diary',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: RemahColors.accent),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    // SECTION 1: Plans created in Diary
                    Text(
                      'Planned Days (from Diary)',
                      style: RemahTypography.bodyStrong.copyWith(
                        color: RemahColors.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_plannedDays.isEmpty)
                      RemahSurfaceCard(
                        child: Column(
                          children: [
                            const Icon(
                              Icons.event_note_rounded,
                              size: 34,
                              color: RemahColors.accent,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'No days planned in Diary yet',
                              style: RemahTypography.bodyStrong,
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Scroll the Diary date wheel to Tomorrow (or any date) to set its burn/gain goal, Rp budget, and meal plan.',
                              textAlign: TextAlign.center,
                              style: RemahTypography.caption,
                            ),
                            if (widget.onJumpToDiaryDate != null) ...[
                              const SizedBox(height: 14),
                              RemahPrimaryButton(
                                label: 'Go to Tomorrow in Diary',
                                onPressed: () =>
                                    widget.onJumpToDiaryDate!(tomorrow),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
                      ..._plannedDays.map((bundle) {
                        final effGoal =
                            bundle.target.effectiveCalorieGoal(baseGoal);
                        final badge = bundle.target.shortBadge(baseGoal);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: RemahSurfaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _friendlyDateLabel(bundle.date),
                                            style: RemahTypography.bodyStrong,
                                          ),
                                          Text(
                                            'Eaten ${bundle.realisedFoodKcal.round()} / ${bundle.totalKcal.round()} kcal · $badge',
                                            style: RemahTypography.caption
                                                .copyWith(
                                              color: RemahColors.accent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () async {
                                        final generated =
                                            await showSmartMealPickerModal(
                                          context,
                                          repo: _repo,
                                          entryDate: bundle.dateStr,
                                          effectiveCalorieGoal: effGoal,
                                          onChanged: _load,
                                        );
                                        if (generated && mounted) {
                                          final todayClean = DateTime(
                                            now.year,
                                            now.month,
                                            now.day,
                                          );
                                          final bundleClean = DateTime(
                                            bundle.date.year,
                                            bundle.date.month,
                                            bundle.date.day,
                                          );
                                          final isBundleToday =
                                              bundleClean == todayClean;
                                          widget.onJumpToDiaryDate?.call(
                                            bundle.date,
                                            openTodayPanel: isBundleToday,
                                            scrollToPlanCard: !isBundleToday,
                                          );
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: RemahColors.onSurface14,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          'Edit Plan',
                                          style:
                                              RemahTypography.caption.copyWith(
                                            color: RemahColors.onSurface,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (widget.onJumpToDiaryDate != null) ...[
                                      const SizedBox(width: 6),
                                      GestureDetector(
                                        onTap: () => widget
                                            .onJumpToDiaryDate!(bundle.date),
                                        child: const Icon(
                                          Icons.open_in_new_rounded,
                                          size: 18,
                                          color: RemahColors.accent,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 8),
                                RemahProgressBar(
                                  progress: effGoal > 0
                                      ? bundle.totalKcal / effGoal
                                      : 0,
                                ),
                                const SizedBox(height: 10),
                                ...bundle.entries.map((entry) {
                                  final slotLabel = entry.entry.rawText
                                      .replaceFirst('Plan · ', '');
                                  final allDone = entry.items.isNotEmpty &&
                                      entry.items.every(
                                          (i) => i.itemStatus == 'ready');
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              slotLabel,
                                              style: RemahTypography.label
                                                  .copyWith(
                                                color: RemahColors.accent,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            GestureDetector(
                                              onTap: () async {
                                                await _repo
                                                    .setPlannedSlotCompleted(
                                                  entry.entry.id,
                                                  !allDone,
                                                );
                                                HapticFeedback.selectionClick();
                                                await _load();
                                              },
                                              child: Text(
                                                allDone
                                                    ? 'Uncheck $slotLabel'
                                                    : 'Check $slotLabel',
                                                style: RemahTypography.caption
                                                    .copyWith(
                                                  color: RemahColors.onSurface,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        ...entry.items.map((it) {
                                          final isDone =
                                              it.itemStatus == 'ready';
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Row(
                                              children: [
                                                GestureDetector(
                                                  onTap: () async {
                                                    await _repo
                                                        .togglePlannedMealItemCompleted(
                                                      item: it,
                                                      completed: !isDone,
                                                    );
                                                    HapticFeedback
                                                        .selectionClick();
                                                    await _load();
                                                  },
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            right: 7),
                                                    child: Icon(
                                                      isDone
                                                          ? Icons
                                                              .check_box_rounded
                                                          : Icons
                                                              .check_box_outline_blank_rounded,
                                                      size: 18,
                                                      color: isDone
                                                          ? RemahColors.accent
                                                          : RemahColors
                                                              .onSurface72,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    it.name,
                                                    style: RemahTypography.body
                                                        .copyWith(
                                                      color: isDone
                                                          ? RemahColors
                                                              .onSurface72
                                                          : RemahColors
                                                              .onSurface,
                                                      fontSize: 13,
                                                      decoration: isDone
                                                          ? TextDecoration
                                                              .lineThrough
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  '${it.portionLabel != null ? "${it.portionLabel} · " : ""}${it.grams?.round() ?? 100}g · ${it.kcal?.round() ?? 0} kcal',
                                                  style:
                                                      RemahTypography.caption,
                                                ),
                                                const SizedBox(width: 6),
                                                GestureDetector(
                                                  onTap: () async {
                                                    await _repo
                                                        .deletePlannedItem(
                                                            it.id);
                                                    await _load();
                                                  },
                                                  child: const Icon(
                                                    Icons.close_rounded,
                                                    size: 15,
                                                    color:
                                                        RemahColors.onSurface72,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  );
                                }),
                                if (bundle.exercises.isNotEmpty) ...[
                                  const Divider(color: RemahColors.onSurface14),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Exercise Plan (${bundle.realisedExerciseBurn.round()} / ${bundle.totalExerciseBurn.round()} kcal burned)',
                                    style: RemahTypography.label.copyWith(
                                      color: RemahColors.accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  ...bundle.exercises.map((ex) => Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          children: [
                                            GestureDetector(
                                              onTap: () async {
                                                await _repo
                                                    .togglePlannedExerciseCompleted(
                                                  ex.id,
                                                  !ex.isCompleted,
                                                );
                                                HapticFeedback.selectionClick();
                                                await _load();
                                              },
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                    right: 7),
                                                child: Icon(
                                                  ex.isCompleted
                                                      ? Icons.check_box_rounded
                                                      : Icons
                                                          .check_box_outline_blank_rounded,
                                                  size: 18,
                                                  color: ex.isCompleted
                                                      ? RemahColors.accent
                                                      : RemahColors.onSurface72,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                '${ex.exerciseName} · ${ex.subtitle}',
                                                style: RemahTypography.body
                                                    .copyWith(
                                                  color: ex.isCompleted
                                                      ? RemahColors.onSurface72
                                                      : RemahColors.onSurface,
                                                  fontSize: 13,
                                                  decoration: ex.isCompleted
                                                      ? TextDecoration
                                                          .lineThrough
                                                      : null,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '-${ex.estimatedKcal.round()} kcal',
                                              style: RemahTypography.caption,
                                            ),
                                            const SizedBox(width: 6),
                                            GestureDetector(
                                              onTap: () async {
                                                await _repo
                                                    .deletePlannedExercise(
                                                        ex.id);
                                                await _load();
                                              },
                                              child: const Icon(
                                                Icons.close_rounded,
                                                size: 15,
                                                color: RemahColors.onSurface72,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),

                    const SizedBox(height: 14),
                    // SECTION 2: Pantry & Multi-Piece Stock (Roti Bondy, Eggs, Sausages...)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pantry & Piece Stock (optional)',
                                style: RemahTypography.bodyStrong.copyWith(
                                  color: RemahColors.text,
                                ),
                              ),
                              Text(
                                'Multi-piece packs (e.g. Roti Bondy, Eggs) count down as you eat & cost Rp 0 extra cash when planning.',
                                style: RemahTypography.caption.copyWith(
                                  color: RemahColors.text64,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _openAddPantryDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: RemahColors.surface,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              '+ Add Pack',
                              style: RemahTypography.caption.copyWith(
                                color: RemahColors.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_pantry.isEmpty)
                      RemahSurfaceCard(
                        child: Text(
                          'No packs tracked yet. Tap "+ Add Pack" if you buy multi-piece foods like bread loaves, eggs, or sausage packs.',
                          style: RemahTypography.caption,
                        ),
                      )
                    else
                      ..._pantry.map((p) {
                        final low = p.piecesLeft <= 2;
                        final perPc = p.pricePerPieceRp;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: RemahSurfaceCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              p.foodName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: RemahTypography.bodyStrong,
                                            ),
                                          ),
                                          if (low) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: RemahColors.accent,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                p.piecesLeft <= 0
                                                    ? 'Out of stock'
                                                    : 'Low stock',
                                                style: RemahTypography.caption
                                                    .copyWith(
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
                                      Text(
                                        '${p.piecesLeft.toStringAsFixed(p.piecesLeft == p.piecesLeft.roundToDouble() ? 0 : 1)} / ${p.piecesTotal.round()} pcs left · ${p.gramsPerPiece.round()}g/pc${perPc != null ? " · ~Rp $perPc/pc" : ""}',
                                        style: RemahTypography.caption,
                                      ),
                                    ],
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () async {
                                    await _repo.adjustPantryPieces(
                                      p.id,
                                      p.piecesLeft - 1,
                                    );
                                    await _load();
                                  },
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: const BoxDecoration(
                                      color: RemahColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.remove_rounded,
                                      size: 16,
                                      color: RemahColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () async {
                                    await _repo.adjustPantryPieces(
                                      p.id,
                                      p.piecesLeft + 1,
                                    );
                                    await _load();
                                  },
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: const BoxDecoration(
                                      color: RemahColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.add_rounded,
                                      size: 16,
                                      color: RemahColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () async {
                                    await _repo.deletePantryItem(p.id);
                                    await _load();
                                  },
                                  child: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: RemahColors.onSurface72,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
        ),
      ],
    );
  }
}

class _AddPantryPackDialog extends StatefulWidget {
  const _AddPantryPackDialog({
    required this.repo,
    required this.allFoods,
  });

  final VertigoRepository repo;
  final List<Food> allFoods;

  @override
  State<_AddPantryPackDialog> createState() => _AddPantryPackDialogState();
}

class _AddPantryPackDialogState extends State<_AddPantryPackDialog> {
  Food? _selectedFood;
  final TextEditingController _nameC = TextEditingController();
  final TextEditingController _piecesC = TextEditingController(text: '10');
  final TextEditingController _gramsPerPcC = TextEditingController(text: '35');
  final TextEditingController _priceC = TextEditingController();

  @override
  void dispose() {
    _nameC.dispose();
    _piecesC.dispose();
    _gramsPerPcC.dispose();
    _priceC.dispose();
    super.dispose();
  }

  Future<void> _onPickFood(Food? f) async {
    setState(() {
      _selectedFood = f;
      if (f != null) _nameC.text = f.name;
    });
    if (f != null) {
      final portions = await widget.repo.getPortions(f.id);
      if (portions.isNotEmpty && mounted) {
        setState(() {
          _gramsPerPcC.text = portions.first.grams.round().toString();
        });
      }
    }
  }

  bool _savingPack = false;

  Future<void> _save() async {
    if (_savingPack) return;
    final name = _nameC.text.trim();
    if (name.isEmpty) return;
    final pcs =
        double.tryParse(_piecesC.text.trim().replaceAll(',', '.')) ?? 10;
    final gPerPc =
        double.tryParse(_gramsPerPcC.text.trim().replaceAll(',', '.')) ?? 35;
    final price =
        int.tryParse(_priceC.text.trim().replaceAll(RegExp(r'[^0-9]'), ''));
    if (pcs <= 0 || gPerPc <= 0) return;

    setState(() => _savingPack = true);
    try {
      await widget.repo.upsertPantryStock(
        foodId: _selectedFood?.id,
        foodName: name,
        piecesLeft: pcs,
        piecesTotal: pcs,
        gramsPerPiece: gPerPc,
        packPriceRp: (price != null && price > 0) ? price : null,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _savingPack = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        'Add Pantry Pack',
        style: RemahTypography.title.copyWith(
          color: RemahColors.onSurface,
          fontSize: 17,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.allFoods.isNotEmpty)
              DropdownButtonFormField<Food>(
                initialValue: _selectedFood,
                dropdownColor: RemahColors.surface,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Link to saved food (optional)',
                ),
                items: widget.allFoods
                    .take(40)
                    .map(
                      (f) => DropdownMenuItem(
                        value: f,
                        child: Text(
                          f.name,
                          overflow: TextOverflow.ellipsis,
                          style: RemahTypography.body
                              .copyWith(color: RemahColors.onSurface),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _onPickFood,
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameC,
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              decoration: const InputDecoration(
                labelText: 'Food / pack name (e.g. Roti Bondy)',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _piecesC,
                    keyboardType: TextInputType.number,
                    style: RemahTypography.body
                        .copyWith(color: RemahColors.onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Total pieces',
                      suffixText: 'pcs',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _gramsPerPcC,
                    keyboardType: TextInputType.number,
                    style: RemahTypography.body
                        .copyWith(color: RemahColors.onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Grams / pc',
                      suffixText: 'g',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _priceC,
              keyboardType: TextInputType.number,
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              decoration: const InputDecoration(
                labelText: 'Pack price (optional, Rp)',
                prefixText: 'Rp ',
              ),
            ),
          ],
        ),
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
          onPressed: _save,
          child: const Text(
            'Save Pack',
            style: TextStyle(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}
