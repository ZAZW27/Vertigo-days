import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Phase 7: Smart Meal Planning tab with upcoming date strip, Morning/Noon/Night
/// slots, offline & AI auto-generation, 1-tap Log to Diary, and the Smart Meal
/// Picker modal (search bar + Recommended/Others sections + bottom 3-slot row).
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  final AiConfigStore _aiStore = AiConfigStore();

  late DateTime _selectedDate;
  UserSetting? _settings;
  List<Food> _allFoods = [];
  Set<int> _favoriteFoodIds = {};
  Map<int, int> _logCounts = {};
  List<DiaryEntryWithItems> _plannedEntries = [];
  bool _generating = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Default to Tomorrow so planning ahead is immediately ready
    _selectedDate = DateTime(now.year, now.month, now.day)
        .add(const Duration(days: 1));
    _load();
  }

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_selectedDate);

  Future<void> _load() async {
    final settings = await widget.db.getSettings();
    final foods = await _repo.getAllFoods();
    final favs = await _repo.getFavorites();
    final counts = await _repo.getFoodLogCounts();
    final planned = await _repo.getPlannedEntriesForDate(_dateKey);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _allFoods = foods;
      _favoriteFoodIds = favs.map((f) => f.foodId).whereType<int>().toSet();
      _logCounts = counts;
      _plannedEntries = planned;
    });
  }

  DiaryEntryWithItems? _entryForSlot(MealSlot slot) {
    final tag = 'Plan · ${slot.label}';
    return _plannedEntries
        .where((e) => e.entry.rawText == tag)
        .firstOrNull;
  }

  double get _plannedKcal => _plannedEntries.fold(
        0.0,
        (sum, e) => sum + e.items.fold(0.0, (s, i) => s + (i.kcal ?? 0)),
      );
  double get _plannedCarbs => _plannedEntries.fold(
        0.0,
        (sum, e) => sum + e.items.fold(0.0, (s, i) => s + (i.carbs ?? 0)),
      );
  double get _plannedProtein => _plannedEntries.fold(
        0.0,
        (sum, e) => sum + e.items.fold(0.0, (s, i) => s + (i.protein ?? 0)),
      );
  double get _plannedFat => _plannedEntries.fold(
        0.0,
        (sum, e) => sum + e.items.fold(0.0, (s, i) => s + (i.fat ?? 0)),
      );

  Future<void> _autoPlanFullDay() async {
    if (_generating || _allFoods.isEmpty) return;
    setState(() => _generating = true);
    try {
      final goal = _settings?.calorieGoal ?? 2000;
      for (final slot in MealSlot.values) {
        await _repo.clearPlannedSlot(_dateKey, slot.label);
        final drafts = MealPlanEngine.autoGenerateSlotOffline(
          slot: slot,
          allFoods: _allFoods,
          favoriteFoodIds: _favoriteFoodIds,
          logCounts: _logCounts,
          dailyCalorieGoal: goal,
        );
        if (drafts.isNotEmpty) {
          await _repo.addPlannedMealItems(
            entryDate: _dateKey,
            slot: slot.label,
            items: drafts,
          );
        }
      }
      HapticFeedback.mediumImpact();
      await _load();
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _openSmartPicker(MealSlot initialSlot) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SmartMealPickerModal(
        repo: _repo,
        aiStore: _aiStore,
        entryDate: _dateKey,
        initialSlot: initialSlot,
        allFoods: _allFoods,
        favoriteFoodIds: _favoriteFoodIds,
        logCounts: _logCounts,
        dailyCalorieGoal: _settings?.calorieGoal ?? 2000,
      ),
    );
    if (changed == true) {
      await _load();
    }
  }

  Future<void> _logSlotToDiary(DiaryEntryWithItems entry) async {
    await _repo.logPlannedEntryToDiary(entry.entry.id);
    HapticFeedback.mediumImpact();
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Logged ${entry.entry.rawText.replaceFirst('Plan · ', '')} to Diary!'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final upcomingDays = List.generate(7, (i) => today.add(Duration(days: i)));
    final kcalGoal = _settings?.calorieGoal ?? 2000;
    final carbsGoal = _settings?.carbsGoalG ?? 250;
    final proteinGoal = _settings?.proteinGoalG ?? 100;
    final fatGoal = _settings?.fatGoalG ?? 65;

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
                      'Meal Plan',
                      style: RemahTypography.title.copyWith(fontSize: 22),
                    ),
                    Text(
                      'Plan ahead or auto-generate from your foods',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.text64,
                      ),
                    ),
                  ],
                ),
              ),
              RemahTapScale(
                onTap: _generating ? null : _autoPlanFullDay,
                haptic: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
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
                        size: 15,
                        color: RemahColors.text,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _generating ? '...' : 'Auto Day',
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
        // Upcoming 7-day strip
        SizedBox(
          height: 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: upcomingDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final d = upcomingDays[index];
              final isSelected = d.year == _selectedDate.year &&
                  d.month == _selectedDate.month &&
                  d.day == _selectedDate.day;
              final topLabel = index == 0
                  ? 'Today'
                  : index == 1
                      ? 'Tmrw'
                      : DateFormat('EEE').format(d);
              return RemahTapScale(
                onTap: () {
                  setState(() => _selectedDate = d);
                  _load();
                },
                haptic: true,
                child: AnimatedContainer(
                  duration: RemahMotion.fast,
                  width: 58,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? RemahColors.accent
                        : RemahColors.dayFill,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected
                          ? RemahColors.accent
                          : RemahColors.accent32,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        topLabel,
                        style: RemahTypography.caption.copyWith(
                          fontSize: 10.5,
                          color: isSelected
                              ? RemahColors.text
                              : RemahColors.text64,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${d.day}',
                        style: RemahTypography.bodyStrong.copyWith(
                          fontSize: 15,
                          color: RemahColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              // Planned totals vs daily goal
              RemahSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Planned Calories',
                          style: RemahTypography.bodyStrong,
                        ),
                        Text(
                          '${_plannedKcal.round()} / $kcalGoal kcal',
                          style: RemahTypography.label.copyWith(
                            color: RemahColors.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    RemahProgressBar(
                      progress: kcalGoal > 0 ? _plannedKcal / kcalGoal : 0,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'C ${_plannedCarbs.round()}/${carbsGoal}g',
                          style: RemahTypography.caption,
                        ),
                        Text(
                          'P ${_plannedProtein.round()}/${proteinGoal}g',
                          style: RemahTypography.caption,
                        ),
                        Text(
                          'F ${_plannedFat.round()}/${fatGoal}g',
                          style: RemahTypography.caption,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Morning, Noon, Night slot cards
              ...MealSlot.values.map((slot) {
                final entry = _entryForSlot(slot);
                final slotKcal = entry == null
                    ? 0
                    : entry.items
                        .fold(0.0, (s, i) => s + (i.kcal ?? 0))
                        .round();
                final targetKcal = (kcalGoal * slot.calorieShare).round();

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${slot.label} · ${slot.mealType}',
                                    style: RemahTypography.bodyStrong,
                                  ),
                                  Text(
                                    entry == null
                                        ? 'Target ~$targetKcal kcal'
                                        : '$slotKcal kcal planned (target ~$targetKcal)',
                                    style: RemahTypography.caption,
                                  ),
                                ],
                              ),
                            ),
                            RemahTapScale(
                              onTap: () => _openSmartPicker(slot),
                              haptic: true,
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
                                  '+ Add',
                                  style: RemahTypography.caption.copyWith(
                                    color: RemahColors.accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (entry != null && entry.items.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ...entry.items.map((item) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        style: RemahTypography.body.copyWith(
                                          color: RemahColors.onSurface,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${item.grams?.round() ?? 100} g · ${item.kcal?.round() ?? 0} kcal',
                                      style: RemahTypography.caption,
                                    ),
                                    const SizedBox(width: 6),
                                    GestureDetector(
                                      onTap: () async {
                                        await _repo.deletePlannedItem(item.id);
                                        await _load();
                                      },
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: RemahColors.onSurface72,
                                      ),
                                    ),
                                  ],
                                ),
                              )),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: RemahSecondaryButton(
                              label: 'Log ${slot.label} to Diary',
                              onPressed: () => _logSlotToDiary(entry),
                            ),
                          ),
                        ],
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

/// Smart Meal Picker / Auto-Generate Modal:
/// - Top: search input
/// - Middle: Recommended (for active slot) & Others (retains all foods)
/// - Bottom: row of 3 buttons — Morning | Noon | Night
class _SmartMealPickerModal extends StatefulWidget {
  const _SmartMealPickerModal({
    required this.repo,
    required this.aiStore,
    required this.entryDate,
    required this.initialSlot,
    required this.allFoods,
    required this.favoriteFoodIds,
    required this.logCounts,
    required this.dailyCalorieGoal,
  });

  final VertigoRepository repo;
  final AiConfigStore aiStore;
  final String entryDate;
  final MealSlot initialSlot;
  final List<Food> allFoods;
  final Set<int> favoriteFoodIds;
  final Map<int, int> logCounts;
  final int dailyCalorieGoal;

  @override
  State<_SmartMealPickerModal> createState() => _SmartMealPickerModalState();
}

class _SmartMealPickerModalState extends State<_SmartMealPickerModal> {
  late MealSlot _slot = widget.initialSlot;
  final TextEditingController _searchC = TextEditingController();
  String _query = '';
  bool _aiLoading = false;
  String? _aiError;
  bool _didChange = false;

  @override
  void dispose() {
    _searchC.dispose();
    super.dispose();
  }

  List<Food> _filter(List<Food> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((f) => f.name.toLowerCase().contains(q)).toList();
  }

  Future<void> _addFood(Food food) async {
    final targetKcal =
        widget.dailyCalorieGoal * _slot.calorieShare * 0.5;
    final grams =
        MealPlanEngine.adequateGramsForTarget(food, targetKcal: targetKcal);
    await widget.repo.addPlannedMealItems(
      entryDate: widget.entryDate,
      slot: _slot.label,
      items: [PendingFoodDraft.fromFood(food, grams: grams)],
    );
    _didChange = true;
    HapticFeedback.selectionClick();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1100),
        content: Text(
          'Added ${food.name} (${grams.round()} g) to ${_slot.label}',
        ),
      ),
    );
  }

  Future<void> _autoFillOffline() async {
    await widget.repo.clearPlannedSlot(widget.entryDate, _slot.label);
    final drafts = MealPlanEngine.autoGenerateSlotOffline(
      slot: _slot,
      allFoods: widget.allFoods,
      favoriteFoodIds: widget.favoriteFoodIds,
      logCounts: widget.logCounts,
      dailyCalorieGoal: widget.dailyCalorieGoal,
    );
    if (drafts.isNotEmpty) {
      await widget.repo.addPlannedMealItems(
        entryDate: widget.entryDate,
        slot: _slot.label,
        items: drafts,
      );
      _didChange = true;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _autoFillAi() async {
    if (_aiLoading) return;
    setState(() {
      _aiLoading = true;
      _aiError = null;
    });
    try {
      final config = await widget.aiStore.load();
      final drafts = await MealPlanEngine.autoGenerateSlotWithAi(
        slot: _slot,
        allFoods: widget.allFoods,
        dailyCalorieGoal: widget.dailyCalorieGoal,
        config: config,
      );
      if (drafts.isNotEmpty) {
        await widget.repo.clearPlannedSlot(widget.entryDate, _slot.label);
        await widget.repo.addPlannedMealItems(
          entryDate: widget.entryDate,
          slot: _slot.label,
          items: drafts,
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
      }
    } on FoodLookupException catch (e) {
      if (mounted) setState(() => _aiError = e.message);
    } catch (e) {
      if (mounted) setState(() => _aiError = 'AI suggest failed: $e');
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  Widget _buildFoodRow(Food food) {
    final isFav = widget.favoriteFoodIds.contains(food.id);
    final targetKcal = widget.dailyCalorieGoal * _slot.calorieShare * 0.5;
    final sugGrams =
        MealPlanEngine.adequateGramsForTarget(food, targetKcal: targetKcal);
    final estKcal = food.kcalPer100g != null
        ? ((food.kcalPer100g! * sugGrams) / 100.0).round()
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          if (isFav) ...[
            const Icon(
              Icons.star_rounded,
              size: 16,
              color: RemahColors.accent,
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  food.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.bodyStrong.copyWith(fontSize: 14),
                ),
                Text(
                  estKcal != null
                      ? 'Suggested ${sugGrams.round()} g · ~$estKcal kcal'
                      : '${sugGrams.round()} g',
                  style: RemahTypography.caption,
                ),
              ],
            ),
          ),
          RemahTapScale(
            onTap: () => _addFood(food),
            haptic: true,
            child: Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: RemahColors.accent,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 18,
                color: RemahColors.text,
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
    );
    final recommended = _filter(split.recommended);
    final others = _filter(split.others);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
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
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Plan ${_slot.label} (${_slot.mealType})',
                        style: RemahTypography.title.copyWith(fontSize: 19),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(_didChange),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: RemahColors.text,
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
              const SizedBox(height: 10),
              // Auto-generate quick actions
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: RemahTapScale(
                        onTap: _autoFillOffline,
                        haptic: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: RemahColors.accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Auto-fill ${_slot.mealType}',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RemahTapScale(
                        onTap: _aiLoading ? null : _autoFillAi,
                        haptic: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: RemahColors.surface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _aiLoading ? 'Generating...' : 'AI Suggest',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_aiError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(
                    _aiError!,
                    style: RemahTypography.caption
                        .copyWith(color: RemahColors.text64),
                  ),
                ),
              const SizedBox(height: 8),
              // Recommended + Others sections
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
                      ...recommended.map(_buildFoodRow),
                      const SizedBox(height: 10),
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
                      ...others.map(_buildFoodRow),
                    ],
                    if (recommended.isEmpty && others.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'No matching foods found.',
                            style: RemahTypography.caption
                                .copyWith(color: RemahColors.text64),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // Bottom row of 3 buttons: Morning | Noon | Night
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
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: s != MealSlot.night ? 8 : 0,
                        ),
                        child: RemahTapScale(
                          onTap: () => setState(() => _slot = s),
                          haptic: true,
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
                              s.label,
                              style: RemahTypography.bodyStrong.copyWith(
                                fontSize: 13.5,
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
