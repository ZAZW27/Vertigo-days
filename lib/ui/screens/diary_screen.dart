import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/services/food_input_parser.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/services/home_widget_sync.dart';
import 'package:remah/core/services/meal_plan_engine.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/sub_screens.dart';
import 'package:remah/ui/widgets/exercise_picker_sheet.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
import 'package:remah/ui/widgets/remah_date_wheel.dart';
import 'package:remah/ui/widgets/smart_meal_picker_modal.dart';

class DiaryScreen extends StatefulWidget {
  const DiaryScreen({super.key, required this.db, this.initialDate});

  final AppDatabase db;
  final DateTime? initialDate;

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  final FoodLookupService _lookupService = FoodLookupService();
  final AiConfigStore _aiStore = AiConfigStore();
  late DateTime _selectedDate = widget.initialDate ?? DateTime.now();
  int _dateDirection = 1;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  bool _snappingHeader = false;
  bool _hasText = false;
  bool _submitting = false;
  bool _lookingUpOnline = false;
  bool _lookupCancelled = false;
  String? _statusBanner;

  UserSetting? _settings;
  DayTargetConfig? _dayTarget;
  List<DiaryEntryWithItems> _entries = [];
  List<DiaryEntryWithItems> _plannedEntries = [];
  List<PlannedExerciseItem> _plannedExercises = [];
  Map<int, FoodPriceRange> _foodPrices = {};
  Map<int, PantryStockItem> _pantryByFood = {};
  int _waterGlasses = 0;

  bool get _isFutureDate {
    final now = DateTime.now();
    final todayClean = DateTime(now.year, now.month, now.day);
    final selClean =
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    return selClean.isAfter(todayClean);
  }
  List<Food> _recentFoods = [];
  List<Favorite> _favorites = [];
  List<Food> _suggestions = [];
  Map<String, String> _daySummaries = {};
  Set<String> _overGoalDates = {};

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_selectedDate);

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_onInputChanged);
    _aiStore.load();
    _loadAll();
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _handleHeaderScrollEnd(ScrollEndNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (_snappingHeader || !_scrollController.hasClients) return false;
    const snapRange =
        RemahDateWheel.expandedHeight - RemahDateWheel.collapsedHeight;
    final offset = _scrollController.offset;
    if (offset > 0.5 && offset < snapRange - 0.5) {
      final target = offset >= snapRange * 0.5 ? snapRange : 0.0;
      _snappingHeader = true;
      Future.microtask(() async {
        if (!mounted || !_scrollController.hasClients) {
          _snappingHeader = false;
          return;
        }
        try {
          await _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutQuart,
          );
        } finally {
          _snappingHeader = false;
        }
      });
    }
    return false;
  }

  Future<void> _onInputChanged() async {
    final text = _inputController.text;
    final nonEmpty = text.trim().isNotEmpty;
    if (nonEmpty != _hasText) {
      setState(() => _hasText = nonEmpty);
    }

    // Extract the last comma/"dan"/"and"-separated token for live FTS5 autocomplete
    final lastToken = text
        .split(RegExp(r'(?:,|\band\b|\bdan\b)', caseSensitive: false))
        .last
        .trim();
    if (lastToken.length < 2) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = []);
      return;
    }
    final matches = await _repo.searchFoods(lastToken, limit: 6);
    if (!mounted) return;
    setState(() => _suggestions = matches);
  }

  Future<void> _loadAll() async {
    final settings = await widget.db.getSettings();
    final dayTarget = await _repo.getDayTarget(_dateKey);
    final entries = await _repo.getEntriesForDate(_dateKey);
    final planned = await _repo.getPlannedEntriesForDate(_dateKey);
    final plannedEx = await _repo.getPlannedExercisesForDate(_dateKey);
    final foodPrices = await _repo.getAllFoodPrices();
    final pantryList = await _repo.getPantryStock();
    final water = await _repo.getWaterGlassesForDate(_dateKey);
    final recent = await _repo.getRecentFoods(limit: 8);
    final favs = await _repo.getFavorites();
    final summaries =
        await _repo.getDailySummaryLabels(calorieGoal: settings.calorieGoal);
    final overGoal =
        await _repo.getOverGoalDates(calorieGoal: settings.calorieGoal);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _dayTarget = dayTarget;
      _entries = entries;
      _plannedEntries = planned;
      _plannedExercises = plannedEx;
      _foodPrices = foodPrices;
      _pantryByFood = {
        for (final p in pantryList)
          if (p.foodId != null && p.piecesLeft > 0) p.foodId!: p,
      };
      _waterGlasses = water;
      _recentFoods = recent;
      _favorites = favs;
      _daySummaries = summaries;
      _overGoalDates = overGoal;
    });

    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (_dateKey == todayKey) {
      final t = _totals;
      HomeWidgetSync.update(
        remainingKcal: t.remainingKcal(settings.calorieGoal).round(),
        foodKcal: t.foodKcal.round(),
        exerciseKcal: t.exerciseKcal.round(),
        goalKcal: settings.calorieGoal,
        carbsG: t.carbsG.round(),
        proteinG: t.proteinG.round(),
        fatG: t.fatG.round(),
        waterGlasses: water,
        waterGoal: settings.waterGoalGlasses,
      );
    }
  }

  void _selectDate(DateTime next) {
    final prevClean =
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final nextClean = DateTime(next.year, next.month, next.day);
    if (prevClean == nextClean) return;
    setState(() {
      _dateDirection = nextClean.isAfter(prevClean) ? 1 : -1;
      _selectedDate = nextClean;
    });
    _loadAll();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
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
      _selectDate(picked);
    }
  }

  Future<void> _quickLogFood(Food food, {double? presetGrams}) async {
    final portions = await _repo.getPortions(food.id);
    if (!mounted) return;
    final selection = await showAmountSheet(
      context,
      food: food,
      portions: portions,
      initialGrams: presetGrams,
    );
    if (selection == null) return;
    final draft = PendingFoodDraft.fromFood(
      food,
      grams: selection.grams,
      portionLabel: selection.portionLabel,
    );
    await _repo.createFoodEntry(
      entryDate: _dateKey,
      rawText: selection.portionLabel != null
          ? '${selection.portionLabel} ${food.name}'
          : '${selection.grams.round()}g ${food.name}',
      items: [draft],
    );
    _inputController.clear();
    setState(() => _suggestions = []);
    await _loadAll();
  }

  Future<void> _submitInput() async {
    if (_submitting) return;
    final raw = _inputController.text.trim();
    if (raw.isEmpty) return;
    setState(() => _submitting = true);
    try {
      await _submitInputInternal(raw);
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _lookingUpOnline = false;
        });
      }
    }
  }

  Future<void> _submitInputInternal(String raw) async {

    // 0. Check if input is exercise, food, or ambiguous (100% local, zero AI)
    var intent = ExerciseParser.classifyIntent(raw);
    if (intent == ExerciseIntent.ambiguous) {
      if (!mounted) return;
      final choice = await showFoodOrExerciseSheet(context, input: raw);
      if (choice == null) return; // cancelled
      intent = choice == 'exercise'
          ? ExerciseIntent.exercise
          : ExerciseIntent.food;
    }

    if (intent == ExerciseIntent.exercise) {
      final latestW = await _repo.getLatestWeight();
      final bodyKg = latestW?.weightKg ?? 70.0;
      final parsed = ExerciseParser.parse(raw, bodyWeightKg: bodyKg);
      final resolved = <ParsedExerciseItem>[];
      for (final item in parsed) {
        if (item.needsClarification || item.isDistanceBased) {
          if (!mounted) return;
          final confirmed = await showConfirmExerciseSheet(
            context,
            item: item,
            bodyWeightKg: bodyKg,
          );
          if (confirmed == null) return; // cancelled, keep typed text
          resolved.add(confirmed);
        } else {
          resolved.add(item);
        }
      }
      if (resolved.isNotEmpty) {
        await _repo.createExerciseEntry(
          entryDate: _dateKey,
          rawText: raw,
          exercises: resolved,
        );
        _inputController.clear();
        setState(() {
          _suggestions = [];
          _statusBanner = null;
        });
        await _loadAll();
        return;
      }
    }

    final parsedItems = FoodInputParser.parse(raw);
    if (parsedItems.isEmpty) return;

    final drafts = <PendingFoodDraft>[];

    for (final parsed in parsedItems) {
      Food? chosenFood;

      // 1. Check vague group (e.g. "nasi goreng", "mie goreng", "bakso")
      final variants = await _repo.findVariantsForVagueQuery(parsed.query);
      if (variants.isNotEmpty && mounted) {
        final wantSpecific =
            await showVagueFoodSheet(context, query: parsed.query);
        if (wantSpecific == null) return; // cancelled
        if (wantSpecific) {
          if (!mounted) return;
          chosenFood = await showVariantPickerSheet(
            context,
            title: parsed.query,
            variants: variants,
          );
          if (chosenFood == null) return;
        } else {
          chosenFood = variants.firstWhere(
            (v) => v.isGeneric,
            orElse: () => variants.first,
          );
        }
      }

      // 2. Local FTS5 search
      if (chosenFood == null) {
        final matches = await _repo.searchFoods(parsed.query, limit: 5);
        if (matches.isNotEmpty) {
          chosenFood = matches.first;
        }
      }

      // 3. Unknown locally -> check Open Food Facts candidates first;
      //    if only packaged/different names match (e.g. "ikan bakar" -> "Perencah Ikan Bakar"),
      //    ask "Want something specific?" before changing the name; No -> Gemini generic estimate.
      if (chosenFood == null) {
        final aiConfig = await _aiStore.load();

        setState(() {
          _lookingUpOnline = true;
          _statusBanner = 'Looking up "${parsed.query}" online...';
        });

        RemoteFoodResult? remote;
        String? lookupError;
        bool isNetworkOrQuota = false;

        try {
          final offCandidates =
              await _lookupService.searchOpenFoodFactsCandidates(parsed.query);

          if (mounted) {
            setState(() {
              _lookingUpOnline = false;
              _statusBanner = null;
            });
          }

          if (offCandidates.isNotEmpty) {
            final exact = offCandidates
                .where((c) =>
                    FoodLookupService.isExactProductMatch(parsed.query, c.name))
                .firstOrNull;
            if (exact != null) {
              remote = exact;
            } else if (mounted) {
              final wantSpecific =
                  await showVagueFoodSheet(context, query: parsed.query);
              if (wantSpecific == null) return; // cancelled
              if (wantSpecific && mounted) {
                remote = await showRemoteVariantPickerSheet(
                  context,
                  title: parsed.query,
                  candidates: offCandidates,
                );
              }
            }
          }

          // If user chose generic ("No") or OFF had no matches -> AI fallback
          if (remote == null) {
            if (!aiConfig.hasKey) {
              lookupError =
                  'No exact Open Food Facts match, and no AI API key is set in Settings.';
            } else {
              _lookupCancelled = false;
              if (mounted) {
                setState(() {
                  _lookingUpOnline = true;
                  _statusBanner =
                      'Estimating "${parsed.query}" with ${aiConfig.providerDisplayName}...';
                });
              }
              remote = await _lookupService.lookupWithAi(
                query: parsed.query,
                config: aiConfig,
                onStatus: (msg) {
                  if (mounted) setState(() => _statusBanner = msg);
                },
                isCancelled: () => _lookupCancelled || !mounted,
              );
            }
          }
        } on FoodLookupException catch (e) {
          lookupError = e.message;
          isNetworkOrQuota = e.kind == LookupFailureKind.offline ||
              e.kind == LookupFailureKind.quotaExceeded;
        } catch (e) {
          lookupError = 'Lookup failed: $e';
          isNetworkOrQuota = true;
        } finally {
          if (mounted) {
            setState(() {
              _lookingUpOnline = false;
              _statusBanner = null;
            });
          }
        }

        if (!mounted) return;
        if (remote != null) {
          // If AI flagged a possible typo (e.g. "roti bondi" -> "Roti Bondy" / "Roti Bonti"),
          // let user confirm the spelling before opening Review.
          if (remote.didYouMean.isNotEmpty && mounted) {
            final chosenName = await showTypoConfirmationSheet(
              context,
              typedQuery: parsed.query,
              suggestions: remote.didYouMean,
            );
            if (chosenName == null) return;
            if (chosenName.toLowerCase() != remote.name.toLowerCase()) {
              remote = RemoteFoodResult(
                name: chosenName,
                source: remote.source,
                sourceId: remote.sourceId,
                isAiEstimate: remote.isAiEstimate,
                kcalPer100g: remote.kcalPer100g,
                carbsPer100g: remote.carbsPer100g,
                proteinPer100g: remote.proteinPer100g,
                fatPer100g: remote.fatPer100g,
                fiberPer100g: remote.fiberPer100g,
                sugarPer100g: remote.sugarPer100g,
                sodiumMgPer100g: remote.sodiumMgPer100g,
                vitaminsJson: remote.vitaminsJson,
                mineralsJson: remote.mineralsJson,
                benefitNote: remote.benefitNote,
                defaultPortionLabel: remote.defaultPortionLabel,
                defaultPortionGrams: remote.defaultPortionGrams,
              );
            }
          }

          double? fallbackUnitGrams(String? unit) {
            return switch (unit) {
              'biji' => 12.0,
              'butir' => 50.0,
              'potong' => 50.0,
              'sdm' => 15.0,
              'sdt' => 5.0,
              'gelas' => 240.0,
              'piring' => 200.0,
              'mangkuk' => 250.0,
              'bungkus' => 70.0,
              'buah' => 100.0,
              _ => null,
            };
          }

          final unitGrams =
              remote.defaultPortionGrams ?? fallbackUnitGrams(parsed.unit);
          final multipliedGrams = parsed.grams ??
              (parsed.quantity != null && unitGrams != null
                  ? parsed.quantity! * unitGrams
                  : null);

          if (!mounted) return;
          final reviewed = await showReviewRemoteFoodSheet(
            context,
            repo: _repo,
            result: remote,
            initialGrams: multipliedGrams,
          );
          if (reviewed == null) return;
          drafts.add(reviewed);
          continue;
        }

        // On offline/quota error, keep user's text in the input box and let them retry or save Pending
        final unknownDraft = await showUnknownFoodSheet(
          context,
          repo: _repo,
          query: parsed.query,
          parsedGrams: parsed.grams,
          errorMessage: lookupError,
        );
        if (unknownDraft == null) {
          if (isNetworkOrQuota && mounted) {
            setState(() => _statusBanner = lookupError);
          }
          return; // keeps typed text intact for instant retry!
        }
        drafts.add(unknownDraft);
        continue;
      }

      // 4. Resolve grams (direct grams, parsed portion unit, or Amount sheet)
      final portions = await _repo.getPortions(chosenFood.id);
      double? grams = parsed.grams;
      String? portionLabel;

      if (grams == null && parsed.quantity != null && portions.isNotEmpty) {
        final matchedPortion = parsed.unit != null
            ? portions
                .where((p) => p.label.toLowerCase().contains(parsed.unit!))
                .firstOrNull
            : portions.first;
        if (matchedPortion != null) {
          final qty = parsed.quantity!;
          grams = matchedPortion.grams * qty;
          portionLabel = qty == 1
              ? matchedPortion.label
              : '${qty == qty.roundToDouble() ? qty.round() : qty} × ${matchedPortion.label}';
        }
      }

      if (grams == null) {
        if (!mounted) return;
        final selection = await showAmountSheet(
          context,
          food: chosenFood,
          portions: portions,
        );
        if (selection == null) return;
        grams = selection.grams;
        portionLabel = selection.portionLabel;
      }

      drafts.add(
        PendingFoodDraft.fromFood(
          chosenFood,
          grams: grams,
          portionLabel: portionLabel,
        ),
      );
    }

    if (drafts.isEmpty) return;

    // On future dates, ask which Plan slot to save into (or log directly)
    if (_isFutureDate && mounted) {
      final slotChoice = await _askPlanSlotForFutureInput();
      if (slotChoice == null) return;
      if (slotChoice != 'log') {
        await _repo.addPlannedMealItems(
          entryDate: _dateKey,
          slot: slotChoice,
          items: drafts,
        );
        _inputController.clear();
        setState(() {
          _suggestions = [];
          _statusBanner = null;
        });
        await _loadAll();
        return;
      }
    }

    await _repo.createFoodEntry(
      entryDate: _dateKey,
      rawText: raw,
      items: drafts,
    );
    _inputController.clear();
    setState(() {
      _suggestions = [];
      _statusBanner = null;
    });
    await _loadAll();
  }

  Future<void> _resolvePendingItem(EntryItem pendingItem) async {
    final aiConfig = await _aiStore.load();

    setState(() {
      _lookingUpOnline = true;
      _statusBanner = 'Resolving "${pendingItem.name}"...';
    });

    RemoteFoodResult? remote;
    String? err;
    try {
      final off = await _lookupService
          .searchOpenFoodFactsCandidates(pendingItem.name);
      final exact = off
          .where((c) =>
              FoodLookupService.isExactProductMatch(pendingItem.name, c.name))
          .firstOrNull;
      if (exact != null) {
        remote = exact;
      } else if (aiConfig.hasKey) {
        _lookupCancelled = false;
        remote = await _lookupService.lookupWithAi(
          query: pendingItem.name,
          config: aiConfig,
          onStatus: (msg) {
            if (mounted) setState(() => _statusBanner = msg);
          },
          isCancelled: () => _lookupCancelled || !mounted,
        );
      } else {
        err = 'No exact Open Food Facts match and no AI API key set.';
      }
    } on FoodLookupException catch (e) {
      err = e.message;
    } catch (e) {
      err = 'Lookup failed: $e';
    } finally {
      if (mounted) {
        setState(() {
          _lookingUpOnline = false;
          _statusBanner = err;
        });
      }
    }

    if (!mounted) return;
    if (remote != null) {
      final reviewed = await showReviewRemoteFoodSheet(
        context,
        repo: _repo,
        result: remote,
        initialGrams: pendingItem.grams,
      );
      if (reviewed != null) {
        await _repo.resolvePendingEntryItem(
          pendingItem: pendingItem,
          resolved: reviewed,
        );
        setState(() => _statusBanner = null);
        await _loadAll();
      }
    } else {
      final manual = await showUnknownFoodSheet(
        context,
        repo: _repo,
        query: pendingItem.name,
        parsedGrams: pendingItem.grams,
        errorMessage: err,
      );
      if (manual != null && manual.itemStatus == 'ready') {
        await _repo.resolvePendingEntryItem(
          pendingItem: pendingItem,
          resolved: manual,
        );
        setState(() => _statusBanner = null);
        await _loadAll();
      }
    }
  }

  Future<void> _editDiaryEntryItems(
    List<EntryItem> items, {
    int initialIndex = 0,
  }) async {
    final saved = await showEditDiaryEntrySheet(
      context,
      repo: _repo,
      items: items,
      initialIndex: initialIndex,
      lookupService: _lookupService,
    );
    if (saved == true) {
      await _loadAll();
    }
  }

  Future<void> _openExercisePicker() async {
    final latestWeight = await _repo.getLatestWeight();
    final bodyKg = latestWeight?.weightKg ?? 70.0;
    if (!mounted) return;
    final picked = await showExercisePickerSheet(
      context,
      bodyWeightKg: bodyKg,
    );
    if (picked == null || picked.items.isEmpty) return;
    await _repo.createExerciseEntry(
      entryDate: _dateKey,
      rawText: picked.rawText,
      exercises: picked.items,
    );
    await _loadAll();
  }

  Future<void> _deleteEntry(int entryId) async {
    await _repo.deleteEntry(entryId);
    await _loadAll();
  }

  Future<void> _toggleStarForItem(EntryItem item) async {
    if (item.foodId == null) return;
    final food = await (widget.db.select(widget.db.foods)
          ..where((t) => t.id.equals(item.foodId!)))
        .getSingleOrNull();
    if (food == null) return;
    await _repo.toggleFoodFavorite(food, defaultGrams: item.grams ?? 100);
    await _loadAll();
  }

  DayTotals get _totals {
    double foodKcal = 0;
    double exerciseKcal = 0;
    double carbs = 0;
    double protein = 0;
    double fat = 0;
    for (final e in _entries) {
      if (e.isExercise) {
        exerciseKcal += e.totalExerciseKcal;
      } else {
        foodKcal += e.totalKcal;
        carbs += e.totalCarbs;
        protein += e.totalProtein;
        fat += e.totalFat;
      }
    }
    // Include checked/realised planned meals (itemStatus == 'ready')
    for (final pe in _plannedEntries) {
      foodKcal += pe.totalKcal;
      carbs += pe.totalCarbs;
      protein += pe.totalProtein;
      fat += pe.totalFat;
    }
    // Include checked/realised planned exercises (isCompleted == true)
    for (final ex in _plannedExercises) {
      if (ex.isCompleted) {
        exerciseKcal += ex.estimatedKcal;
      }
    }
    return DayTotals(
      foodKcal: foodKcal,
      exerciseKcal: exerciseKcal,
      carbsG: carbs,
      proteinG: protein,
      fatG: fat,
    );
  }

  double get _uncheckedPlannedFoodKcal {
    double sum = 0;
    for (final pe in _plannedEntries) {
      for (final it in pe.items) {
        if (it.itemStatus != 'ready') {
          sum += it.kcal ?? 0;
        }
      }
    }
    return sum;
  }

  double get _uncheckedPlannedExerciseKcal {
    double sum = 0;
    for (final ex in _plannedExercises) {
      if (!ex.isCompleted) {
        sum += ex.estimatedKcal;
      }
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final baseGoal = settings?.calorieGoal ?? 2000;
    final kcalGoal = _dayTarget?.effectiveCalorieGoal(baseGoal) ?? baseGoal;
    final carbsGoal = settings?.carbsGoalG ?? 250;
    final proteinGoal = settings?.proteinGoalG ?? 100;
    final fatGoal = settings?.fatGoalG ?? 65;
    final waterGoal = settings?.waterGoalGlasses ?? 8;
    final totals = _totals;
    final showPlanSection = _isFutureDate ||
        _plannedEntries.isNotEmpty ||
        _plannedExercises.isNotEmpty;

    final midItems = <Widget>[
      _buildCaloriesCard(totals, kcalGoal, baseGoal),
      const SizedBox(height: 8),
      _buildMacrosCard(totals, carbsGoal, proteinGoal, fatGoal),
      const SizedBox(height: 8),
      _buildWaterCard(waterGoal),
      const SizedBox(height: 14),
      if (showPlanSection) ...[
        _buildDiaryPlanSection(kcalGoal, baseGoal),
        const SizedBox(height: 12),
      ],
      if (_entries.isEmpty && !showPlanSection)
        _buildEmptyDiaryState(kcalGoal, baseGoal)
      else
        ..._entries.map(
          (e) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildEntryCard(e, kcalGoal),
          ),
        ),
    ];

    return Column(
      children: [
        Expanded(
          child: NotificationListener<ScrollEndNotification>(
            onNotification: _handleHeaderScrollEnd,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _DiaryDateHeaderDelegate(
                    lang: AppLanguageController.instance.value,
                    selectedDate: _selectedDate,
                    onSelectDate: _selectDate,
                    onOpenCalendar: _pickDate,
                    daySummaries: _daySummaries,
                    overGoalDates: _overGoalDates,
                    primaryAction: RemahTapScale(
                      onTap: () {
                        Navigator.of(context).push(
                          RemahPageRoute(
                            builder: (_) => SummaryScreen(db: widget.db),
                          ),
                        );
                      },
                      haptic: true,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          Icons.bar_chart_rounded,
                          color: RemahColors.text,
                        ),
                      ),
                    ),
                    secondaryAction: RemahTapScale(
                      onTap: _openExercisePicker,
                      haptic: true,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: ExerciseGlyph(
                          kind: ExerciseIconKind.barbell,
                          color: RemahColors.text,
                          size: 22,
                        ),
                      ),
                    ),
                    tertiaryAction: ValueListenableBuilder<AppLang>(
                      valueListenable: AppLanguageController.instance,
                      builder: (context, lang, _) => CircularFlagToggle(
                        isIndonesian: lang == AppLang.id,
                        onTap: AppLanguageController.instance.toggle,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  sliver: SliverToBoxAdapter(
                    child: RemahFadeSlideSwitcher(
                      direction: _dateDirection,
                      child: Column(
                        key: ValueKey(_dateKey),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: midItems,
                      ),
                    ),
                  ),
                ),
                // Guarantee days with few/no entries can still scroll smoothly
                // all the way into Row mode without bouncing or jumping.
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: SizedBox.shrink(),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(
                    height: RemahDateWheel.expandedHeight -
                        RemahDateWheel.collapsedHeight +
                        16,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_lookingUpOnline || _statusBanner != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: RemahColors.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                if (_lookingUpOnline) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: RemahColors.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else ...[
                  const Icon(
                    Icons.wifi_off_rounded,
                    size: 16,
                    color: RemahColors.accent,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    _statusBanner ?? 'Looking up...',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RemahTypography.caption.copyWith(
                      color: RemahColors.onSurface,
                    ),
                  ),
                ),
                if (_lookingUpOnline)
                  GestureDetector(
                    onTap: () => setState(() {
                      _lookupCancelled = true;
                      _statusBanner = 'Cancelling...';
                    }),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        'Cancel',
                        style: RemahTypography.caption.copyWith(
                          color: RemahColors.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else
                  GestureDetector(
                    onTap: () => setState(() => _statusBanner = null),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: RemahColors.onSurface72,
                    ),
                  ),
              ],
            ),
          ),
        if (_suggestions.isNotEmpty) _buildSuggestionsBar(),
        if (_suggestions.isEmpty) _buildRecentChips(),
        _buildChatInputBar(),
      ],
    );
  }

  Widget _buildCaloriesCard(DayTotals totals, int goal, int baseGoal) {
    final fmt = NumberFormat('#,###');
    final eaten = totals.foodKcal.round();
    final exercise = totals.exerciseKcal.round();
    final remaining = totals.remainingKcal(goal).round();
    final burnGoal = _dayTarget?.burnExerciseGoal ?? 0;
    final badge = _dayTarget?.shortBadge(baseGoal) ?? 'Maintain';
    final hasCustomDayTarget = (_dayTarget != null) &&
        (_dayTarget!.mode != 'maintain' ||
            _dayTarget!.burnExerciseGoal > 0 ||
            (_dayTarget!.budgetRp ?? 0) > 0);

    final uncheckedFood = _uncheckedPlannedFoodKcal;
    final uncheckedEx = _uncheckedPlannedExerciseKcal;
    final potentialFood = (totals.foodKcal + uncheckedFood).round();
    final potentialExercise = (totals.exerciseKcal + uncheckedEx).round();
    final potentialRemaining = goal - potentialFood + potentialExercise;

    String? foodSubLabel;
    if (_plannedEntries.isNotEmpty) {
      foodSubLabel = uncheckedFood > 0.5
          ? 'If all: ${fmt.format(potentialFood)}'
          : 'Plan done ✓';
    }

    String? exerciseSubLabel;
    if (_plannedExercises.isNotEmpty) {
      exerciseSubLabel = uncheckedEx > 0.5
          ? 'If all done: ${fmt.format(potentialExercise)}'
          : 'All done: ${fmt.format(potentialExercise)} ✓';
    } else if (burnGoal > 0) {
      exerciseSubLabel = 'Target: ${fmt.format(burnGoal)}';
    }

    String? remainingSubLabel;
    if ((_plannedEntries.isNotEmpty || _plannedExercises.isNotEmpty) &&
        (uncheckedFood > 0.5 || uncheckedEx > 0.5)) {
      remainingSubLabel = 'If all: ${fmt.format(potentialRemaining)}';
    }

    return RemahSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  S.calories,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.bodyStrong,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: GestureDetector(
                  onTap: () => _openDayTargetSheet(baseGoal),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: hasCustomDayTarget
                          ? RemahColors.accent
                          : RemahColors.onSurface14,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      hasCustomDayTarget
                          ? '${fmt.format(goal)} kcal · $badge ✎'
                          : '${S.goal} ${fmt.format(goal)} kcal ✎',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: RemahTypography.caption.copyWith(
                        color: hasCustomDayTarget
                            ? RemahColors.text
                            : RemahColors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _CalorieStat(
                  value: fmt.format(eaten),
                  label: S.food,
                  subLabel: foodSubLabel,
                ),
              ),
              Expanded(
                child: _CalorieStat(
                  value: fmt.format(exercise),
                  label: S.exercise,
                  subLabel: exerciseSubLabel,
                ),
              ),
              Expanded(
                child: _CalorieStat(
                  value: fmt.format(remaining),
                  label: S.remaining,
                  subLabel: remainingSubLabel,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          RemahProgressBar(progress: goal > 0 ? eaten / goal : 0),
        ],
      ),
    );
  }

  Widget _buildMacrosCard(
    DayTotals totals,
    int carbsGoal,
    int proteinGoal,
    int fatGoal,
  ) {
    return RemahSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: _MacroColumn(
              label: S.carbs,
              eaten: totals.carbsG.round(),
              goal: carbsGoal,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _MacroColumn(
              label: S.protein,
              eaten: totals.proteinG.round(),
              goal: proteinGoal,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _MacroColumn(
              label: S.fat,
              eaten: totals.fatG.round(),
              goal: fatGoal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterCard(int goal) {
    return RemahSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      onTap: () async {
        await Navigator.of(context).push(
          RemahPageRoute(builder: (_) => WaterScreen(db: widget.db)),
        );
        _loadAll();
      },
      child: Row(
        children: [
          const Icon(
            Icons.water_drop_outlined,
            size: 20,
            color: RemahColors.onSurface,
          ),
          const SizedBox(width: 10),
          Text(S.water, style: RemahTypography.bodyStrong),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$_waterGlasses / $goal ${S.glasses}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RemahTypography.label,
            ),
          ),
          const SizedBox(width: 8),
          RemahTapScale(
            onTap: () async {
              await _repo.addWaterGlass(_dateKey);
              _loadAll();
            },
            haptic: true,
            scale: 0.9,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: RemahColors.accent,
                borderRadius: BorderRadius.circular(16),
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

  Widget _buildEntryCard(DiaryEntryWithItems data, int kcalGoal) {
    if (data.isExercise) {
      return _buildExerciseCard(data);
    }
    final timeStr = DateFormat('HH:mm').format(data.entry.loggedAt);
    final fiberText =
        data.totalFiber != null ? '${data.totalFiber!.toStringAsFixed(1)} g' : '-';
    final sugarText =
        data.totalSugar != null ? '${data.totalSugar!.toStringAsFixed(1)} g' : '-';
    final favIds = _favorites.map((f) => f.foodId).whereType<int>().toSet();

    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Original typed text in small muted text (matches Figma)
          Row(
            children: [
              Expanded(
                child: Text(
                  data.entry.rawText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.caption,
                ),
              ),
              if (data.entry.status == 'pending')
                const RemahNutrientChip(label: 'Pending lookup'),
              if (data.entry.isAiEstimate) ...[
                const SizedBox(width: 6),
                const RemahNutrientChip(label: 'AI estimate'),
              ],
            ],
          ),
          const SizedBox(height: 10),
          ...List.generate(data.items.length, (itemIdx) {
            final item = data.items[itemIdx];
            final isPending = item.itemStatus == 'pending';
            final isStarred =
                item.foodId != null && favIds.contains(item.foodId);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _editDiaryEntryItems(
                            data.items,
                            initialIndex: itemIdx,
                          ),
                          child: Text(
                            item.name,
                            style: RemahTypography.bodyStrong,
                          ),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _editDiaryEntryItems(
                          data.items,
                          initialIndex: itemIdx,
                        ),
                        child: Text(
                          item.grams != null
                              ? (item.portionLabel != null &&
                                      item.portionLabel!.trim().isNotEmpty
                                  ? '${item.portionLabel!.trim()} · ${item.grams!.round()} g'
                                  : '${item.grams!.round()} g')
                              : '-',
                          style: RemahTypography.label,
                        ),
                      ),
                      if (item.foodId != null) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => _toggleStarForItem(item),
                          child: Icon(
                            isStarred
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: 18,
                            color: isStarred
                                ? RemahColors.accent
                                : RemahColors.onSurface72,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  if (isPending)
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Pending lookup — not counted in totals yet',
                            style: RemahTypography.caption,
                          ),
                        ),
                        RemahTapScale(
                          onTap: _lookingUpOnline
                              ? null
                              : () => _resolvePendingItem(item),
                          haptic: true,
                          child: const RemahNutrientChip(
                            label: 'Resolve now',
                            highlighted: true,
                          ),
                        ),
                      ],
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        RemahNutrientChip(
                          label: item.kcal != null
                              ? '${item.kcal!.round()} kcal'
                              : '- kcal',
                        ),
                        RemahNutrientChip(
                          label: item.carbs != null
                              ? 'C ${item.carbs!.round()}g'
                              : 'C -',
                        ),
                        RemahNutrientChip(
                          label: item.protein != null
                              ? 'P ${item.protein!.round()}g'
                              : 'P -',
                        ),
                        RemahNutrientChip(
                          label: item.fat != null
                              ? 'F ${item.fat!.round()}g'
                              : 'F -',
                        ),
                      ],
                    ),
                ],
              ),
            );
          }),
          const Divider(color: RemahColors.onSurface14),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${data.totalKcal.round()} kcal',
                style: RemahTypography.bodyStrong,
              ),
              Text(
                'Fiber $fiberText · Sugar $sugarText',
                style: RemahTypography.caption,
              ),
            ],
          ),
          const SizedBox(height: 6),
          RemahProgressBar(
            progress: kcalGoal > 0 ? data.totalKcal / kcalGoal : 0,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(timeStr, style: RemahTypography.caption),
              const Spacer(),
              if (data.items.isNotEmpty)
                GestureDetector(
                  onTap: () => _editDiaryEntryItems(data.items),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Text('Edit', style: RemahTypography.caption),
                  ),
                ),
              GestureDetector(
                onTap: () => _deleteEntry(data.entry.id),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
                  child: Text(
                    'Delete',
                    style: RemahTypography.caption.copyWith(
                      color: RemahColors.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExerciseCard(DiaryEntryWithItems data) {
    final timeStr = DateFormat('HH:mm').format(data.entry.loggedAt);
    final totalBurn = data.totalExerciseKcal.round();

    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  data.entry.rawText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.caption,
                ),
              ),
              const SizedBox(width: 6),
              // Always labeled "Estimate", never "AI estimate"
              const RemahNutrientChip(label: 'Estimate'),
            ],
          ),
          const SizedBox(height: 10),
          ...data.exercises.map((ex) {
            final isStrength = ex.category == 'strength';
            final subtitle = isStrength
                ? '${ex.weightKg != null ? '${ex.weightKg!.toStringAsFixed(ex.weightKg == ex.weightKg!.roundToDouble() ? 0 : 1)} kg · ' : ''}${ex.reps ?? 0} × ${ex.sets ?? 0}'
                : '${ex.durationMinutes?.round() ?? 0} min';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    isStrength
                        ? Icons.fitness_center_rounded
                        : Icons.directions_run_rounded,
                    size: 18,
                    color: RemahColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ex.exerciseName, style: RemahTypography.bodyStrong),
                        Text(subtitle, style: RemahTypography.caption),
                      ],
                    ),
                  ),
                  RemahNutrientChip(
                    label: '-${ex.estimatedKcal.round()} kcal',
                    highlighted: true,
                  ),
                ],
              ),
            );
          }),
          const Divider(color: RemahColors.onSurface14),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Burned $totalBurn kcal · $timeStr',
                style: RemahTypography.caption,
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _deleteEntry(data.entry.id),
                child: Text(
                  'Delete',
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.accent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openDayTargetSheet(int baseGoal) async {
    final changed = await showDayTargetAndBudgetSheet(
      context,
      repo: _repo,
      entryDate: _dateKey,
      baseCalorieGoal: baseGoal,
    );
    if (changed == true) {
      await _loadAll();
    }
  }

  Future<void> _openSmartPlanModal(MealSlot slot, int kcalGoal) async {
    await showSmartMealPickerModal(
      context,
      repo: _repo,
      entryDate: _dateKey,
      effectiveCalorieGoal: kcalGoal,
      initialSlot: slot,
      onChanged: _loadAll,
    );
    await _loadAll();
  }

  Future<void> _autoPlanEntireDayInDiary(int baseGoal) async {
    final generated = await showAutoPlanConfigSheet(
      context,
      repo: _repo,
      entryDate: _dateKey,
      baseCalorieGoal: baseGoal,
    );
    if (generated == true) {
      await _loadAll();
    }
  }

  Future<void> _addPlannedExerciseFromPicker() async {
    final latestWeight = await _repo.getLatestWeight();
    final bodyKg = latestWeight?.weightKg ?? 70.0;
    if (!mounted) return;
    final picked = await showExercisePickerSheet(
      context,
      bodyWeightKg: bodyKg,
    );
    if (picked == null || picked.items.isEmpty) return;
    await _repo.addPlannedExercises(
      entryDate: _dateKey,
      items: picked.items,
    );
    await _loadAll();
  }

  Future<String?> _askPlanSlotForFutureInput() {
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: RemahColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add to $_dateKey Meal Plan?',
                style: RemahTypography.title.copyWith(
                  color: RemahColors.onSurface,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Pick a meal slot for this upcoming day (also appears in your Plan tab).',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 14),
              Row(
                children: MealSlot.values.map((s) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: s != MealSlot.night ? 8 : 0,
                      ),
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(s.label),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RemahColors.accent,
                          foregroundColor: RemahColors.text,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(s.label),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop('log'),
                child: const Text(
                  'Log directly as eaten instead',
                  style: TextStyle(color: RemahColors.onSurface72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiaryPlanSection(int kcalGoal, int baseGoal) {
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
        if (it.foodId != null && (_pantryByFood[it.foodId!]?.piecesLeft ?? 0) >= 1) {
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

    return RemahSurfaceCard(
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
                      _isFutureDate
                          ? 'Day Plan & Realisation'
                          : 'Today\'s Plan vs. Realisation',
                      style: RemahTypography.bodyStrong,
                    ),
                    Text(
                      'Eaten ${realisedPlannedFoodKcal.round()} / ${totalPlannedFoodKcal.round()} kcal$costSummary$budgetSummary',
                      style: RemahTypography.caption,
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _autoPlanEntireDayInDiary(baseGoal),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openSmartPlanModal(MealSlot.morning, kcalGoal),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
            ],
          ),
          const SizedBox(height: 12),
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
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                        GestureDetector(
                          onTap: () async {
                            await _repo.setPlannedSlotCompleted(
                              entry.entry.id,
                              !allSlotDone,
                            );
                            HapticFeedback.selectionClick();
                            await _loadAll();
                          },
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
                      ],
                      GestureDetector(
                        onTap: () => _openSmartPlanModal(slot, kcalGoal),
                        child: Text(
                          '+ Add',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.onSurface,
                            fontWeight: FontWeight.w600,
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
                            GestureDetector(
                              onTap: () async {
                                await _repo.togglePlannedMealItemCompleted(
                                  item: item,
                                  completed: !isDone,
                                );
                                HapticFeedback.selectionClick();
                                await _loadAll();
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Icon(
                                  isDone
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 19,
                                  color: isDone
                                      ? RemahColors.accent
                                      : RemahColors.onSurface72,
                                ),
                              ),
                            ),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _editDiaryEntryItems(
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
                              onTap: () => _editDiaryEntryItems(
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
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () async {
                                await _repo.deletePlannedItem(item.id);
                                await _loadAll();
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: RemahColors.onSurface72,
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
              color: RemahColors.onSurface10,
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
                    GestureDetector(
                      onTap: _addPlannedExerciseFromPicker,
                      child: Text(
                        '+ Add',
                        style: RemahTypography.caption.copyWith(
                          color: RemahColors.onSurface,
                          fontWeight: FontWeight.w600,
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
                          GestureDetector(
                            onTap: () async {
                              await _repo.togglePlannedExerciseCompleted(
                                ex.id,
                                !ex.isCompleted,
                              );
                              HapticFeedback.selectionClick();
                              await _loadAll();
                            },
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
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () async {
                              await _repo.deletePlannedExercise(ex.id);
                              await _loadAll();
                            },
                            child: const Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: RemahColors.onSurface72,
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
      ),
    );
  }

  Widget _buildEmptyDiaryState(int kcalGoal, int baseGoal) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          const Icon(
            Icons.edit_note_rounded,
            size: 40,
            color: RemahColors.text48,
          ),
          const SizedBox(height: 10),
          Text(
            S.nothingLoggedYet,
            style: RemahTypography.bodyStrong.copyWith(color: RemahColors.text),
          ),
          const SizedBox(height: 4),
          Text(
            S.diaryEmptyHint,
            textAlign: TextAlign.center,
            style: RemahTypography.label.copyWith(color: RemahColors.text64),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              GestureDetector(
                onTap: () => _autoPlanEntireDayInDiary(baseGoal),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: RemahColors.accent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 13,
                        color: RemahColors.text,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Auto-Plan Day',
                        style: RemahTypography.caption.copyWith(
                          color: RemahColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _openSmartPlanModal(MealSlot.morning, kcalGoal),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: RemahColors.dayFill,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: RemahColors.accent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.calendar_today_rounded,
                        size: 13,
                        color: RemahColors.text,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Pick meals',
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
        ],
      ),
    );
  }

  Widget _buildSuggestionsBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      constraints: const BoxConstraints(maxHeight: 168),
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: _suggestions.length,
        separatorBuilder: (_, _) =>
            const Divider(color: RemahColors.onSurface14, height: 1),
        itemBuilder: (context, index) {
          final food = _suggestions[index];
          final kcalText = food.kcalPer100g != null
              ? '${food.kcalPer100g!.round()} kcal / 100g'
              : '- kcal / 100g';
          return ListTile(
            dense: true,
            title: Text(food.name, style: RemahTypography.bodyStrong),
            trailing: Text(kcalText, style: RemahTypography.caption),
            onTap: () => _quickLogFood(food),
          );
        },
      ),
    );
  }

  Widget _buildRecentChips() {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Center(
            child: Text(
              S.recent,
              style: RemahTypography.label.copyWith(color: RemahColors.text64),
            ),
          ),
          const SizedBox(width: 8),
          ..._favorites.take(3).map(
                (fav) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Center(
                    child: RemahTapScale(
                      onTap: () async {
                        if (fav.foodId == null) return;
                        final food = await (widget.db.select(widget.db.foods)
                              ..where((t) => t.id.equals(fav.foodId!)))
                            .getSingleOrNull();
                        if (food != null) {
                          _quickLogFood(food, presetGrams: fav.defaultGrams);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.dayFill,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: RemahColors.accent),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 13,
                              color: RemahColors.accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              fav.title,
                              style: RemahTypography.label.copyWith(
                                color: RemahColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ..._recentFoods.map(
            (food) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: RemahTapScale(
                  onTap: () => _quickLogFood(food),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: RemahColors.dayFill,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: RemahColors.accent32),
                    ),
                    child: Text(
                      food.name,
                      style: RemahTypography.label.copyWith(
                        color: RemahColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_favorites.isEmpty && _recentFoods.isEmpty)
            Center(
              child: Text(
                'Try "nasi goreng" or "telur rebus 2 butir"',
                style:
                    RemahTypography.caption.copyWith(color: RemahColors.text48),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChatInputBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
        decoration: BoxDecoration(
          color: RemahColors.surface,
          borderRadius: BorderRadius.circular(RemahSpacing.inputRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                enabled: !_submitting,
                onSubmitted: _submitting ? null : (_) => _submitInput(),
                style:
                    RemahTypography.body.copyWith(color: RemahColors.onSurface),
                cursorColor: RemahColors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: S.chatHint,
                  hintStyle: RemahTypography.body.copyWith(
                    color: RemahColors.onSurface72,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: photoLoggingEnabledNotifier,
              builder: (context, photoEnabled, _) {
                if (!photoEnabled) return const SizedBox.shrink();
                return RemahTapScale(
                  onTap: _submitting
                      ? null
                      : () async {
                          final added = await Navigator.of(context).push<bool>(
                            RemahPageRoute(
                              builder: (_) => PhotoLoggingScreen(
                                db: widget.db,
                                entryDate: _dateKey,
                              ),
                            ),
                          );
                          if (added == true) {
                            await _loadAll();
                          }
                        },
                  haptic: true,
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(
                      Icons.photo_camera_outlined,
                      size: 22,
                      color: RemahColors.onSurface72,
                    ),
                  ),
                );
              },
            ),
            RemahTapScale(
              onTap: (_hasText && !_submitting) ? _submitInput : null,
              haptic: true,
              scale: 0.92,
              child: AnimatedContainer(
                duration: RemahMotion.fast,
                curve: RemahMotion.easeOut,
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (_hasText && !_submitting)
                      ? RemahColors.accent
                      : RemahColors.onSurface10,
                  borderRadius: BorderRadius.circular(22),
                ),
                alignment: Alignment.center,
                child: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: RemahColors.accent,
                        ),
                      )
                    : Icon(
                        Icons.arrow_upward_rounded,
                        size: 22,
                        color: _hasText
                            ? RemahColors.text
                            : RemahColors.onSurface40,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalorieStat extends StatelessWidget {
  const _CalorieStat({
    required this.value,
    required this.label,
    this.subLabel,
  });

  final String value;
  final String label;
  final String? subLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, maxLines: 1, style: RemahTypography.display),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: RemahTypography.label,
        ),
        if (subLabel != null && subLabel!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subLabel!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RemahTypography.caption.copyWith(
              fontSize: 10.5,
              color: RemahColors.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _MacroColumn extends StatelessWidget {
  const _MacroColumn({
    required this.label,
    required this.eaten,
    required this.goal,
  });

  final String label;
  final int eaten;
  final int goal;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: RemahTypography.label),
        const SizedBox(height: 4),
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: '$eaten',
                style: RemahTypography.number.copyWith(
                  color: RemahColors.onSurface,
                ),
              ),
              TextSpan(
                text: ' / $goal g',
                style: RemahTypography.label,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        RemahProgressBar(progress: goal > 0 ? eaten / goal : 0),
      ],
    );
  }
}

class _EditGramsDialog extends StatefulWidget {
  const _EditGramsDialog({
    required this.title,
    required this.initialGrams,
  });

  final String title;
  final double initialGrams;

  @override
  State<_EditGramsDialog> createState() => _EditGramsDialogState();
}

class _EditGramsDialogState extends State<_EditGramsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialGrams.round().toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        cursorColor: RemahColors.accent,
        decoration: const InputDecoration(
          labelText: 'Grams',
          labelStyle: RemahTypography.label,
          suffixText: 'g',
          suffixStyle: RemahTypography.label,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: () {
            final v =
                double.tryParse(_controller.text.trim().replaceAll(',', '.'));
            if (v != null && v > 0) Navigator.of(context).pop(v);
          },
          child: Text(
            'Save',
            style:
                RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}

class _DiaryDateHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _DiaryDateHeaderDelegate({
    required this.lang,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onOpenCalendar,
    required this.daySummaries,
    required this.overGoalDates,
    required this.primaryAction,
    required this.secondaryAction,
    this.tertiaryAction,
  });

  final AppLang lang;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenCalendar;
  final Map<String, String> daySummaries;
  final Set<String> overGoalDates;
  final Widget primaryAction;
  final Widget secondaryAction;
  final Widget? tertiaryAction;

  @override
  double get maxExtent => RemahDateWheel.expandedHeight;

  @override
  double get minExtent => RemahDateWheel.collapsedHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = maxExtent - minExtent;
    final progress = range > 0 ? (shrinkOffset / range).clamp(0.0, 1.0) : 0.0;
    return RemahDateWheel(
      selectedDate: selectedDate,
      onSelectDate: onSelectDate,
      onOpenCalendar: onOpenCalendar,
      collapseProgress: progress,
      daySummaries: daySummaries,
      overGoalDates: overGoalDates,
      primaryAction: primaryAction,
      secondaryAction: secondaryAction,
      tertiaryAction: tertiaryAction,
    );
  }

  @override
  bool shouldRebuild(covariant _DiaryDateHeaderDelegate oldDelegate) {
    return oldDelegate.lang != lang ||
        oldDelegate.selectedDate != selectedDate ||
        oldDelegate.daySummaries != daySummaries ||
        oldDelegate.overGoalDates != overGoalDates;
  }
}
