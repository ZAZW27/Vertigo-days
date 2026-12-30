import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:remah/ui/widgets/day_plan_card.dart';
import 'package:remah/ui/widgets/exercise_picker_sheet.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
import 'package:remah/ui/widgets/remah_date_wheel.dart';
import 'package:remah/ui/widgets/smart_meal_picker_modal.dart';

class DiaryScreen extends StatefulWidget {
  const DiaryScreen({
    super.key,
    required this.db,
    this.initialDate,
    this.openTodayPanelOnInit = false,
    this.scrollToPlanCardOnInit = false,
    this.lookupService,
    this.loadAiConfig,
  });

  final AppDatabase db;
  final DateTime? initialDate;
  final bool openTodayPanelOnInit;
  final bool scrollToPlanCardOnInit;
  final FoodLookupService? lookupService;
  final Future<AiConfig> Function()? loadAiConfig;

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen>
    with WidgetsBindingObserver {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  late final FoodLookupService _lookupService =
      widget.lookupService ?? FoodLookupService();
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
  bool _canRetrySubmit = false;
  bool _lastFailedForceAi = false;
  bool _lastFailedSkipSaved = false;
  Future<void> Function()? _pendingRetryAction;
  String _suggestionCleanQuery = '';
  ParsedFoodItem? _suggestionParsed;

  UserSetting? _settings;
  DayTargetConfig? _dayTarget;
  List<DiaryEntryWithItems> _entries = [];
  List<DiaryEntryWithItems> _plannedEntries = [];
  List<PlannedExerciseItem> _plannedExercises = [];
  int _planRefreshToken = 0;
  int _loadGeneration = 0;
  int _searchGeneration = 0;
  Timer? _searchDebounce;
  bool _pastPlanUnlocked = false;
  bool _busyAction = false;
  bool _todayPanelOpen = false;
  bool _generatingPlan = false;
  final GlobalKey _inlinePlanCardKey = GlobalKey();
  int _waterGlasses = 0;

  DateTime get _todayClean {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _selectedClean =>
      DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);

  bool get _isPastDate => _selectedClean.isBefore(_todayClean);

  bool get _isFutureDate => _selectedClean.isAfter(_todayClean);

  bool get _isTodayDate => !_isPastDate && !_isFutureDate;
  List<Food> _recentFoods = [];
  List<Favorite> _favorites = [];
  List<Food> _suggestions = [];
  Map<String, String> _daySummaries = {};
  Set<String> _overGoalDates = {};

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_selectedDate);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inputController.addListener(_onInputChanged);
    _aiStore.load();
    _loadAll().then((_) {
      if (!mounted) return;
      if (widget.openTodayPanelOnInit) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openTodayPlanPanel();
        });
      } else if (widget.scrollToPlanCardOnInit) {
        _scrollToInlinePlanCard();
      }
    });
  }

  void _scrollToInlinePlanCard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _inlinePlanCardKey.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: 0.08,
        );
      }
    });
  }

  Future<void> _handlePlanGeneratedForSelectedDate() async {
    await _loadAll();
    if (!mounted) return;
    if (_isTodayDate) {
      await _openTodayPlanPanel();
    } else {
      _scrollToInlinePlanCard();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _pastPlanUnlocked) {
      setState(() => _pastPlanUnlocked = false);
    } else if (state == AppLifecycleState.resumed) {
      // Refresh if the calendar crossed midnight while the app was backgrounded.
      _loadAll();
    }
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

  void _onInputChanged() {
    final text = _inputController.text;
    final nonEmpty = text.trim().isNotEmpty;
    if (nonEmpty != _hasText) {
      setState(() => _hasText = nonEmpty);
    }

    _searchDebounce?.cancel();
    // Extract the last comma/"dan"/"and"/"dengan"-separated token and strip
    // amount words so "indomie goreng 1 bungkus" searches "indomie goreng".
    final lastSegment = text
        .split(RegExp(
          r'(?:(?<!\d),|,(?!\d)|\+|&|\band\b|\bdan\b|\bdengan\b)',
          caseSensitive: false,
        ))
        .last
        .trim();
    final parsedList =
        lastSegment.isEmpty ? const <ParsedFoodItem>[] : FoodInputParser.parse(lastSegment);
    final parsedLast = parsedList.isNotEmpty ? parsedList.last : null;
    final cleanQuery = parsedLast?.query.trim() ?? '';
    if (cleanQuery.length < 2) {
      _searchGeneration++;
      if (_suggestions.isNotEmpty || _suggestionCleanQuery.isNotEmpty) {
        setState(() {
          _suggestions = [];
          _suggestionCleanQuery = '';
          _suggestionParsed = null;
        });
      }
      return;
    }
    final gen = ++_searchGeneration;
    _searchDebounce = Timer(const Duration(milliseconds: 120), () async {
      final matches = await _repo.searchFoods(cleanQuery, limit: 6);
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _suggestions = matches;
        _suggestionCleanQuery = cleanQuery;
        _suggestionParsed = parsedLast;
      });
    });
  }

  Future<void> _reloadWaterOnly() async {
    final targetDateKey = _dateKey;
    final water = await _repo.getWaterGlassesForDate(targetDateKey);
    if (!mounted || targetDateKey != _dateKey) return;
    setState(() => _waterGlasses = water);
    final settings = _settings;
    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (settings != null && targetDateKey == todayKey) {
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

  Future<void> _loadAll() async {
    final targetDateKey = _dateKey;
    final gen = ++_loadGeneration;
    final settings = await widget.db.getSettings();
    final results = await Future.wait<dynamic>([
      _repo.getDayTarget(targetDateKey),
      _repo.getEntriesForDate(targetDateKey),
      _repo.getPlannedEntriesForDate(targetDateKey),
      _repo.getPlannedExercisesForDate(targetDateKey),
      _repo.getWaterGlassesForDate(targetDateKey),
      _repo.getRecentFoods(limit: 8),
      _repo.getFavorites(),
      _repo.getDailySummaryLabels(calorieGoal: settings.calorieGoal),
      _repo.getOverGoalDates(calorieGoal: settings.calorieGoal),
    ]);
    if (!mounted || gen != _loadGeneration || targetDateKey != _dateKey) return;
    final dayTarget = results[0] as DayTargetConfig;
    final entries = results[1] as List<DiaryEntryWithItems>;
    final planned = results[2] as List<DiaryEntryWithItems>;
    final plannedEx = results[3] as List<PlannedExerciseItem>;
    final water = results[4] as int;
    final recent = results[5] as List<Food>;
    final favs = results[6] as List<Favorite>;
    final summaries = results[7] as Map<String, String>;
    final overGoal = results[8] as Set<String>;
    setState(() {
      _settings = settings;
      _dayTarget = dayTarget;
      _entries = entries;
      _plannedEntries = planned;
      _plannedExercises = plannedEx;
      _planRefreshToken++;
      _waterGlasses = water;
      _recentFoods = recent;
      _favorites = favs;
      _daySummaries = summaries;
      _overGoalDates = overGoal;
    });

    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (targetDateKey == todayKey) {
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
      _pastPlanUnlocked = false;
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
            colorScheme: ColorScheme.light(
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
    if (_busyAction) return;
    _busyAction = true;
    try {
      final portions = await _repo.getPortions(food.id);
      if (!mounted) return;
      final selection = await showAmountSheet(
        context,
        food: food,
        portions: portions,
        initialGrams: presetGrams,
      );
      if (selection == null || !mounted) return;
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
      if (!mounted) return;
      _inputController.clear();
      setState(() {
        _suggestions = [];
        _suggestionCleanQuery = '';
        _suggestionParsed = null;
      });
      await _loadAll();
    } finally {
      _busyAction = false;
    }
  }

  Future<AiConfig> _loadAiConfig() =>
      widget.loadAiConfig != null ? widget.loadAiConfig!() : _aiStore.load();

  static double? _fallbackUnitGrams(String? unit) {
    return switch (unit) {
      'biji' => 12.0,
      'butir' => 50.0,
      'potong' => 50.0,
      'sdm' => 15.0,
      'sdt' => 5.0,
      'gelas' => 240.0,
      'piring' => 200.0,
      'mangkuk' => 250.0,
      'bungkus' => 80.0,
      'saset' || 'sachet' => 25.0,
      'botol' => 330.0,
      'kotak' => 250.0,
      'buah' => 100.0,
      _ => null,
    };
  }

  Future<void> _submitInput({
    bool forceAi = false,
    bool skipSaved = false,
  }) async {
    if (_submitting) return;
    final raw = _inputController.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _submitting = true;
      _canRetrySubmit = false;
      _pendingRetryAction = null;
    });
    try {
      await _submitInputInternal(
        raw,
        forceAi: forceAi,
        skipSaved: skipSaved,
      );
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _lookingUpOnline = false;
        });
      }
    }
  }

  Future<void> _submitInputInternal(
    String raw, {
    bool forceAi = false,
    bool skipSaved = false,
  }) async {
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
          _suggestionCleanQuery = '';
          _suggestionParsed = null;
          _statusBanner = null;
          _canRetrySubmit = false;
          _pendingRetryAction = null;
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
      var userPickedExplicitly = false;

      if (!forceAi && !skipSaved) {
        // 1. Check vague group (e.g. "nasi goreng", "mie goreng", "bakso")
        final variants = await _repo.findVariantsForVagueQuery(parsed.query);
        if (variants.isNotEmpty && mounted) {
          final wantSpecific =
              await showVagueFoodSheet(context, query: parsed.query);
          if (wantSpecific == null) return; // cancelled, keep text
          if (wantSpecific) {
            if (!mounted) return;
            chosenFood = await showVariantPickerSheet(
              context,
              title: parsed.query,
              variants: variants,
            );
            if (chosenFood == null) return; // cancelled, keep text
            userPickedExplicitly = true;
          } else {
            chosenFood = variants.firstWhere(
              (v) => v.isGeneric,
              orElse: () => variants.first,
            );
            userPickedExplicitly = true;
          }
        }

        // 2. Local FTS5 search: auto-use ONLY on a strict strong match (same
        //    normalized name or alias). Offer weak/different matches as choices.
        if (chosenFood == null) {
          final matches = await _repo.searchFoods(parsed.query, limit: 6);
          if (matches.isNotEmpty) {
            final aliasesMap = await _repo.getAliasesForFoods(
              matches.map((m) => m.id).toList(),
            );
            Food? strongMatch;
            for (final m in matches) {
              if (FoodLookupService.isStrongSavedMatch(
                parsed.query,
                m.name,
                aliases: aliasesMap[m.id] ?? const [],
              )) {
                strongMatch = m;
                break;
              }
            }
            if (strongMatch != null) {
              chosenFood = strongMatch;
            } else if (mounted) {
              final choice = await showSavedMatchChoiceSheet(
                context,
                query: parsed.query,
                matches: matches,
              );
              if (choice == null) return; // cancelled, keep typed text
              if (choice.food != null) {
                chosenFood = choice.food;
                userPickedExplicitly = true;
              }
              // else choice.searchInstead == true -> fall through to online/AI
            }
          }
        }
      }

      // 3. Online sources -> AI (or straight to AI when forceAi == true)
      if (chosenFood == null) {
        final aiConfig = await _loadAiConfig();
        if (!mounted) return;

        _lookupCancelled = false;
        setState(() {
          _lookingUpOnline = true;
          _statusBanner = forceAi
              ? 'Estimating "${parsed.query}" with ${aiConfig.providerDisplayName}...'
              : 'Looking up "${parsed.query}" online...';
        });

        RemoteFoodResult? remote;
        String? lookupError;

        try {
          if (!forceAi) {
            final offCandidates =
                await _lookupService.searchOpenFoodFactsCandidates(parsed.query);
            if (_lookupCancelled || !mounted) return;

            setState(() {
              _lookingUpOnline = false;
              _statusBanner = null;
            });

            if (offCandidates.isNotEmpty) {
              final exact = offCandidates
                  .where((c) => FoodLookupService.isExactProductMatch(
                      parsed.query, c.name))
                  .firstOrNull;
              if (exact != null) {
                remote = exact;
              } else if (mounted) {
                final wantSpecific =
                    await showVagueFoodSheet(context, query: parsed.query);
                if (wantSpecific == null || _lookupCancelled || !mounted) {
                  return;
                }
                if (wantSpecific) {
                  remote = await showRemoteVariantPickerSheet(
                    context,
                    title: parsed.query,
                    candidates: offCandidates,
                  );
                  if (remote == null) return; // cancelled, keep text
                  userPickedExplicitly = true;
                }
              }
            }
          }

          if (_lookupCancelled || !mounted) return;

          // Straight to AI (forceAi) or AI fallback when OFF had no match / generic chosen
          if (remote == null) {
            if (!aiConfig.hasKey) {
              lookupError = forceAi
                  ? 'No AI API key is set in Settings.'
                  : 'No exact Open Food Facts match, and no AI API key is set in Settings.';
            } else {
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
        } catch (e) {
          lookupError = 'Lookup failed: $e';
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
          if (remote.didYouMean.isNotEmpty && mounted) {
            final chosenName = await showTypoConfirmationSheet(
              context,
              typedQuery: parsed.query,
              suggestions: remote.didYouMean,
            );
            if (chosenName == null) return; // cancelled, keep text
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

          // Use the new result's own pack/portion size first; fallback default if unknown.
          final unitGrams =
              remote.defaultPortionGrams ?? _fallbackUnitGrams(parsed.unit);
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
          if (reviewed == null) return; // cancelled, keep text

          // Save typed query/amount ONLY if result differs from typed name and
          // wasn't explicitly picked from a variant/suggestion list.
          final meta = (!userPickedExplicitly &&
                  !FoodLookupService.isStrongSavedMatch(
                    parsed.query,
                    reviewed.name,
                  ))
              ? TypedItemMeta(
                  typedQuery: parsed.query,
                  grams: parsed.grams,
                  quantity: parsed.quantity,
                  unit: parsed.unit,
                )
              : null;
          drafts.add(reviewed.withTypedMeta(meta));
          continue;
        }

        // Offline / missing API key / error -> keep user's text and offer Retry
        final unknownDraft = await showUnknownFoodSheet(
          context,
          repo: _repo,
          query: parsed.query,
          parsedGrams: parsed.grams,
          errorMessage: lookupError,
        );
        if (unknownDraft == null) {
          if (mounted && lookupError != null) {
            setState(() {
              _statusBanner = lookupError;
              _canRetrySubmit = true;
              _lastFailedForceAi = forceAi;
              _lastFailedSkipSaved = skipSaved;
              _pendingRetryAction = () => _submitInput(
                    forceAi: _lastFailedForceAi,
                    skipSaved: _lastFailedSkipSaved,
                  );
            });
          }
          return; // keeps typed text intact for instant Retry!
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
        if (selection == null) return; // cancelled, keep text
        grams = selection.grams;
        portionLabel = selection.portionLabel;
      }

      final meta = (!userPickedExplicitly &&
              !FoodLookupService.isStrongSavedMatch(
                parsed.query,
                chosenFood.name,
              ))
          ? TypedItemMeta(
              typedQuery: parsed.query,
              grams: parsed.grams,
              quantity: parsed.quantity,
              unit: parsed.unit,
            )
          : null;
      drafts.add(
        PendingFoodDraft.fromFood(
          chosenFood,
          grams: grams,
          portionLabel: portionLabel,
        ).withTypedMeta(meta),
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
          _suggestionCleanQuery = '';
          _suggestionParsed = null;
          _statusBanner = null;
          _canRetrySubmit = false;
          _pendingRetryAction = null;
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
      _suggestionCleanQuery = '';
      _suggestionParsed = null;
      _statusBanner = null;
      _canRetrySubmit = false;
      _pendingRetryAction = null;
    });
    await _loadAll();
  }

  /// Replaces a single logged item via "Search instead":
  /// skips saved foods, searches online -> AI, reapplies the saved amount
  /// (using the new result's pack size or default), opens Review, and updates
  /// ONLY that item without touching the old saved food or past entries.
  Future<void> _replaceLoggedItemWithRemoteSearch(
    EntryItem item,
    TypedItemMeta meta, {
    required bool isFromPlan,
    required bool planLocked,
  }) async {
    if (_busyAction || _submitting) return;
    if (isFromPlan && planLocked) return; // past-day lock guard
    _busyAction = true;
    setState(() {
      _submitting = true;
      _lookingUpOnline = true;
      _lookupCancelled = false;
      _statusBanner = 'Looking up "${meta.typedQuery}" online...';
      _canRetrySubmit = false;
      _pendingRetryAction = null;
    });

    try {
      final aiConfig = await _loadAiConfig();
      if (!mounted) return;

      RemoteFoodResult? remote;
      String? lookupError;

      try {
        final offCandidates =
            await _lookupService.searchOpenFoodFactsCandidates(meta.typedQuery);
        if (_lookupCancelled || !mounted) return;

        setState(() {
          _lookingUpOnline = false;
          _statusBanner = null;
        });

        if (offCandidates.isNotEmpty) {
          final exact = offCandidates
              .where((c) => FoodLookupService.isExactProductMatch(
                  meta.typedQuery, c.name))
              .firstOrNull;
          if (exact != null) {
            remote = exact;
          } else if (mounted) {
            final wantSpecific =
                await showVagueFoodSheet(context, query: meta.typedQuery);
            if (wantSpecific == null || _lookupCancelled || !mounted) return;
            if (wantSpecific) {
              remote = await showRemoteVariantPickerSheet(
                context,
                title: meta.typedQuery,
                candidates: offCandidates,
              );
              if (remote == null) return;
            }
          }
        }

        if (_lookupCancelled || !mounted) return;

        if (remote == null) {
          if (!aiConfig.hasKey) {
            lookupError =
                'No exact Open Food Facts match, and no AI API key is set in Settings.';
          } else {
            if (mounted) {
              setState(() {
                _lookingUpOnline = true;
                _statusBanner =
                    'Estimating "${meta.typedQuery}" with ${aiConfig.providerDisplayName}...';
              });
            }
            remote = await _lookupService.lookupWithAi(
              query: meta.typedQuery,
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
      } catch (e) {
        lookupError = 'Lookup failed: $e';
      } finally {
        if (mounted) {
          setState(() {
            _lookingUpOnline = false;
            _statusBanner = null;
          });
        }
      }

      if (!mounted) return;
      if (remote == null) {
        if (lookupError != null) {
          setState(() {
            _statusBanner = lookupError;
            _canRetrySubmit = true;
            _pendingRetryAction = () => _replaceLoggedItemWithRemoteSearch(
                  item,
                  meta,
                  isFromPlan: isFromPlan,
                  planLocked: planLocked,
                );
          });
        }
        return;
      }

      final unitGrams =
          remote.defaultPortionGrams ?? _fallbackUnitGrams(meta.unit);
      final targetGrams = meta.grams ??
          (meta.quantity != null && unitGrams != null
              ? meta.quantity! * unitGrams
              : item.grams);

      final reviewed = await showReviewRemoteFoodSheet(
        context,
        repo: _repo,
        result: remote,
        initialGrams: targetGrams,
      );
      if (reviewed == null || !mounted) return;

      await _repo.replaceLoggedEntryItemWithDraft(
        originalItem: item,
        replacement: reviewed,
      );
      await _loadAll();
    } finally {
      _busyAction = false;
      if (mounted) {
        setState(() {
          _submitting = false;
          _lookingUpOnline = false;
        });
      }
    }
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
    if (_busyAction) return;
    _busyAction = true;
    try {
      final saved = await showEditDiaryEntrySheet(
        context,
        repo: _repo,
        items: items,
        initialIndex: initialIndex,
        lookupService: _lookupService,
      );
      if (saved == true && mounted) {
        await _loadAll();
      }
    } finally {
      _busyAction = false;
    }
  }

  Future<void> _openExercisePicker() async {
    if (_busyAction) return;
    _busyAction = true;
    try {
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
      if (mounted) await _loadAll();
    } finally {
      _busyAction = false;
    }
  }

  Future<void> _deleteEntry(int entryId) async {
    if (_busyAction) return;
    _busyAction = true;
    try {
      await _repo.deleteEntry(entryId);
      if (mounted) await _loadAll();
    } finally {
      _busyAction = false;
    }
  }

  Future<void> _uncheckPlannedMealCard(List<EntryItem> checkedItems) async {
    if (_busyAction || (_isPastDate && !_pastPlanUnlocked)) return;
    _busyAction = true;
    try {
      for (final it in checkedItems) {
        await _repo.togglePlannedMealItemCompleted(
          item: it,
          completed: false,
        );
      }
      if (mounted) await _loadAll();
    } finally {
      _busyAction = false;
    }
  }

  Future<void> _uncheckPlannedExercisesCard(
    List<PlannedExerciseItem> items,
  ) async {
    if (_busyAction || (_isPastDate && !_pastPlanUnlocked)) return;
    _busyAction = true;
    try {
      for (final ex in items) {
        await _repo.togglePlannedExerciseCompleted(ex.id, false);
      }
      if (mounted) await _loadAll();
    } finally {
      _busyAction = false;
    }
  }

  Future<void> _toggleStarForItem(EntryItem item) async {
    if (_busyAction || item.foodId == null) return;
    _busyAction = true;
    try {
      final food = await (widget.db.select(widget.db.foods)
            ..where((t) => t.id.equals(item.foodId!)))
          .getSingleOrNull();
      if (food == null) return;
      await _repo.toggleFoodFavorite(food, defaultGrams: item.grams ?? 100);
      if (mounted) await _loadAll();
    } finally {
      _busyAction = false;
    }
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
    final showPlanSection = _isPastDate || _isFutureDate;
    final pastPlanLocked = _isPastDate && !_pastPlanUnlocked;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 40;

    // Checked planned meals & exercises appear as normal Diary cards using the
    // plan rows as the single source of truth (no duplicate DB rows, counted once).
    final checkedPlannedMeals = <DiaryEntryWithItems>[];
    for (final pe in _plannedEntries) {
      final checkedItems =
          pe.items.where((i) => i.itemStatus == 'ready').toList();
      if (checkedItems.isEmpty) continue;
      final raw = pe.entry.rawText;
      final slotName =
          raw.startsWith('Plan · ') ? raw.substring('Plan · '.length) : raw;
      checkedPlannedMeals.add(
        DiaryEntryWithItems(
          entry: pe.entry.copyWith(rawText: 'From plan · $slotName'),
          items: checkedItems,
          typedMetaByItemId: pe.typedMetaByItemId,
        ),
      );
    }
    final completedPlanExercises =
        _plannedExercises.where((ex) => ex.isCompleted).toList();
    final hasAnyDiaryCards = _entries.isNotEmpty ||
        checkedPlannedMeals.isNotEmpty ||
        completedPlanExercises.isNotEmpty;

    final diaryCardWidgets = <Widget>[
      ..._entries.map((e) => _buildEntryCard(e, kcalGoal)),
      ...checkedPlannedMeals.map(
        (pe) => _buildEntryCard(
          pe,
          kcalGoal,
          isFromPlan: true,
          planLocked: pastPlanLocked,
        ),
      ),
      if (completedPlanExercises.isNotEmpty)
        _buildPlannedExerciseDiaryCard(
          completedPlanExercises,
          locked: pastPlanLocked,
        ),
    ];

    final midItems = <Widget>[
      _buildCaloriesCard(totals, kcalGoal, baseGoal),
      const SizedBox(height: 8),
      _buildMacrosCard(totals, carbsGoal, proteinGoal, fatGoal),
      const SizedBox(height: 8),
      _buildWaterCard(waterGoal),
      const SizedBox(height: 14),
      if (showPlanSection) ...[
        KeyedSubtree(
          key: _inlinePlanCardKey,
          child: DayPlanCard(
            repo: _repo,
            date: _selectedDate,
            locked: pastPlanLocked,
            showLockButton: _isPastDate,
            onToggleLock: () =>
                setState(() => _pastPlanUnlocked = !_pastPlanUnlocked),
            refreshToken: _planRefreshToken,
            onChanged: _loadAll,
            onPlanGenerated: _scrollToInlinePlanCard,
          ),
        ),
        if (hasAnyDiaryCards || !_isFutureDate) const SizedBox(height: 12),
      ],
      if (!hasAnyDiaryCards && !_isFutureDate)
        _buildEmptyDiaryState(kcalGoal, baseGoal)
      else
        ...List.generate(
          diaryCardWidgets.length,
          (i) => Padding(
            padding: EdgeInsets.only(
              bottom: i < diaryCardWidgets.length - 1 ? 10 : 0,
            ),
            child: diaryCardWidgets[i],
          ),
        ),
    ];

    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, viewportConstraints) {
              // Ensure short/empty days have just enough height to collapse the
              // pinned date header into Row mode (maxScrollExtent >= snapRange),
              // while long days have ONLY the 16 px bottom padding below the last card.
              const verticalPadding = 20.0; // top 4 + bottom 16
              final minBodyHeight = (viewportConstraints.maxHeight -
                      RemahDateWheel.collapsedHeight -
                      verticalPadding)
                  .ceilToDouble()
                  .clamp(0.0, double.infinity);

              return Stack(
                children: [
                  NotificationListener<ScrollEndNotification>(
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
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          Icons.bar_chart_rounded,
                          color: RemahColors.text,
                        ),
                      ),
                    ),
                    secondaryAction: ValueListenableBuilder<bool>(
                      valueListenable: AppThemeController.instance,
                      builder: (context, isDark, _) => Tooltip(
                        message: isDark ? 'Light mode' : 'Dark mode',
                        child: RemahTapScale(
                          key: const ValueKey('diary_dark_mode_toggle'),
                          onTap: AppThemeController.instance.toggle,
                          haptic: true,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(
                              isDark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_outlined,
                              color: RemahColors.text,
                              size: 22,
                            ),
                          ),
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
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minBodyHeight),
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
                ),
              ],
            ),
          ),
              if (!keyboardOpen)
                Positioned(
                  right: 0,
                  bottom: 8,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      GestureDetector(
                        key: const ValueKey('diary_quick_workout_tab'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _openExercisePicker,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 28,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(14),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.22),
                                    blurRadius: 6,
                                    offset: const Offset(-2, 2),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: const ExerciseGlyph(
                                kind: ExerciseIconKind.barbell,
                                size: 17,
                                color: RemahColors.onAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        key: const ValueKey('today_plan_pen_tab'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _openTodayPlanPanel,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 28,
                              height: 36,
                              decoration: BoxDecoration(
                                color: RemahColors.accent,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(14),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.22),
                                    blurRadius: 6,
                                    offset: const Offset(-2, 2),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.edit_rounded,
                                size: 16,
                                color: RemahColors.onAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ],
              );
            },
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
                else ...[
                  if (_canRetrySubmit && _pendingRetryAction != null)
                    GestureDetector(
                      key: const ValueKey('status_banner_retry_btn'),
                      onTap: _submitting ? null : () => _pendingRetryAction!(),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8, right: 8),
                        child: Text(
                          'Retry',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  GestureDetector(
                    onTap: () => setState(() {
                      _statusBanner = null;
                      _canRetrySubmit = false;
                      _pendingRetryAction = null;
                    }),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: RemahColors.onSurface72,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (_suggestions.isNotEmpty) _buildSuggestionsBar(),
        if (_suggestions.isEmpty) _buildRecentChips(),
        _buildChatInputBar(),
      ],
    );
  }

  Future<void> _openTodayPlanPanel() async {
    if (_todayPanelOpen || _busyAction) return;
    _todayPanelOpen = true;
    _busyAction = true;
    try {
      await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: S.openTodayPlan,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (dialogCtx, _, _) {
        final screenSize = MediaQuery.of(dialogCtx).size;
        final panelWidth = (screenSize.width * 0.78).clamp(0.0, 300.0);
        final maxPanelHeight = screenSize.height * 0.80;
        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onHorizontalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) > 260) {
                  Navigator.of(dialogCtx).pop();
                }
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: panelWidth,
                  minWidth: panelWidth,
                  maxHeight: maxPanelHeight,
                ),
                child: Container(
                  key: const ValueKey('today_plan_panel_surface'),
                  decoration: BoxDecoration(
                    color: RemahColors.surface.withValues(alpha: 0.94),
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(22),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.24),
                        blurRadius: 14,
                        offset: const Offset(-3, 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    type: MaterialType.transparency,
                    child: SingleChildScrollView(
                      child: DayPlanCard(
                        key: const ValueKey('today_plan_panel_card'),
                        repo: _repo,
                        date: _todayClean,
                        locked: false,
                        isPanel: true,
                        onChanged: _loadAll,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1.0, 0.0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
      if (mounted) {
        await _loadAll();
      }
    } finally {
      _todayPanelOpen = false;
      _busyAction = false;
    }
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
        if (_busyAction) return;
        _busyAction = true;
        try {
          await Navigator.of(context).push(
            RemahPageRoute(
              builder: (_) => WaterScreen(db: widget.db, entryDate: _dateKey),
            ),
          );
          if (mounted) await _loadAll();
        } finally {
          _busyAction = false;
        }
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
              if (_busyAction) return;
              _busyAction = true;
              try {
                await _repo.addWaterGlass(_dateKey);
                if (mounted) await _reloadWaterOnly();
              } finally {
                _busyAction = false;
              }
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
                color: RemahColors.onAccent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryCard(
    DiaryEntryWithItems data,
    int kcalGoal, {
    bool isFromPlan = false,
    bool planLocked = false,
  }) {
    if (data.isExercise) {
      return _buildExerciseCard(data);
    }
    final timeStr = DateFormat('HH:mm').format(data.entry.loggedAt);
    final fiberText =
        data.totalFiber != null ? '${data.totalFiber!.toStringAsFixed(1)} g' : '-';
    final sugarText =
        data.totalSugar != null ? '${data.totalSugar!.toStringAsFixed(1)} g' : '-';
    final favIds = _favorites.map((f) => f.foodId).whereType<int>().toSet();
    final editDisabled = isFromPlan && planLocked;
    final controlOpacity = editDisabled ? 0.42 : 1.0;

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
                          onTap: editDisabled
                              ? null
                              : () => _editDiaryEntryItems(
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
                        onTap: editDisabled
                            ? null
                            : () => _editDiaryEntryItems(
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
                  if (!isPending &&
                      !editDisabled &&
                      data.typedMetaByItemId[item.id] != null &&
                      !FoodLookupService.isStrongSavedMatch(
                        data.typedMetaByItemId[item.id]!.typedQuery,
                        item.name,
                      )) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      key: ValueKey('search_instead_item_${item.id}'),
                      onTap: (_busyAction || _submitting)
                          ? null
                          : () => _replaceLoggedItemWithRemoteSearch(
                                item,
                                data.typedMetaByItemId[item.id]!,
                                isFromPlan: isFromPlan,
                                planLocked: planLocked,
                              ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: RemahColors.onSurface10,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: RemahColors.accent32),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 13,
                              color: RemahColors.accent,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                'Search "${data.typedMetaByItemId[item.id]!.typedQuery}" instead',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: RemahTypography.caption.copyWith(
                                  color: RemahColors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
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
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Fiber $fiberText · Sugar $sugarText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: RemahTypography.caption,
                ),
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
                Opacity(
                  opacity: controlOpacity,
                  child: GestureDetector(
                    onTap: editDisabled
                        ? null
                        : () => _editDiaryEntryItems(data.items),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      child: Text('Edit', style: RemahTypography.caption),
                    ),
                  ),
                ),
              Opacity(
                opacity: controlOpacity,
                child: GestureDetector(
                  onTap: editDisabled
                      ? null
                      : () => isFromPlan
                          ? _uncheckPlannedMealCard(data.items)
                          : _deleteEntry(data.entry.id),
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
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlannedExerciseDiaryCard(
    List<PlannedExerciseItem> exercises, {
    bool locked = false,
  }) {
    final totalBurn = exercises
        .fold(0.0, (sum, ex) => sum + ex.estimatedKcal)
        .round();
    final controlOpacity = locked ? 0.42 : 1.0;

    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'From plan · Exercise',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.caption,
                ),
              ),
              SizedBox(width: 6),
              RemahNutrientChip(label: 'Estimate'),
            ],
          ),
          const SizedBox(height: 10),
          ...exercises.map((ex) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    ex.isStrength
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
                        Text(ex.subtitle, style: RemahTypography.caption),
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
                'Burned $totalBurn kcal',
                style: RemahTypography.caption,
              ),
              const Spacer(),
              Opacity(
                opacity: controlOpacity,
                child: GestureDetector(
                  onTap: locked
                      ? null
                      : () => _uncheckPlannedExercisesCard(exercises),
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

  Widget _buildEmptyDiaryState(int kcalGoal, int baseGoal) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Icon(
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
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_dayTarget?.autoGenerated == true) ...[
                Text(
                  'Plan already generated',
                  style: RemahTypography.caption.copyWith(
                    color: RemahColors.text64,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                GestureDetector(
                  onTap: _generatingPlan
                      ? null
                      : () async {
                          setState(() => _generatingPlan = true);
                          try {
                            final generated = await showAutoPlanConfigSheet(
                              context,
                              repo: _repo,
                              entryDate: _dateKey,
                              baseCalorieGoal: baseGoal,
                              confirmIfAlreadyGenerated: true,
                            );
                            if (generated == true && mounted) {
                              await _handlePlanGeneratedForSelectedDate();
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _generatingPlan = false);
                            }
                          }
                        },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: RemahColors.dayFill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: RemahColors.accent),
                    ),
                    child: Text(
                      'Generate again',
                      style: RemahTypography.caption.copyWith(
                        fontSize: 11.5,
                        color: RemahColors.onDayFill,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ] else
                GestureDetector(
                  onTap: _generatingPlan
                      ? null
                      : () async {
                          setState(() => _generatingPlan = true);
                          try {
                            final generated = await showAutoPlanConfigSheet(
                              context,
                              repo: _repo,
                              entryDate: _dateKey,
                              baseCalorieGoal: baseGoal,
                            );
                            if (generated == true && mounted) {
                              await _handlePlanGeneratedForSelectedDate();
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _generatingPlan = false);
                            }
                          }
                        },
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
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 13,
                          color: RemahColors.onAccent,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Auto-Plan Day',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.onAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              GestureDetector(
                onTap: _generatingPlan
                    ? null
                    : () async {
                        setState(() => _generatingPlan = true);
                        try {
                          final generated = await showSmartMealPickerModal(
                            context,
                            repo: _repo,
                            entryDate: _dateKey,
                            effectiveCalorieGoal: kcalGoal,
                            initialSlot: MealSlot.morning,
                            onChanged: _loadAll,
                          );
                          if (!mounted) return;
                          if (generated) {
                            await _handlePlanGeneratedForSelectedDate();
                          } else {
                            await _loadAll();
                          }
                        } finally {
                          if (mounted) {
                            setState(() => _generatingPlan = false);
                          }
                        }
                      },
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
                        color: RemahColors.onDayFill,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Pick meals',
                        style: RemahTypography.caption.copyWith(
                          color: RemahColors.onDayFill,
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
    final showSearchInstead = _suggestionCleanQuery.isNotEmpty &&
        (_suggestions.isEmpty ||
            !FoodLookupService.isStrongSavedMatch(
              _suggestionCleanQuery,
              _suggestions.first.name,
            ));
    final totalCount = _suggestions.length + (showSearchInstead ? 1 : 0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 204),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: totalCount,
            separatorBuilder: (_, _) =>
                const Divider(color: RemahColors.onSurface14, height: 1),
            itemBuilder: (context, index) {
              if (showSearchInstead && index == _suggestions.length) {
                return ListTile(
                  key: const ValueKey('suggestion_search_instead_row'),
                  dense: true,
                  leading: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: RemahColors.accent,
                  ),
                  title: Text(
                    'Search "$_suggestionCleanQuery" instead',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemahTypography.bodyStrong.copyWith(
                      color: RemahColors.accent,
                      fontSize: 13.5,
                    ),
                  ),
                  onTap: (_submitting || _busyAction)
                      ? null
                      : () => _submitInput(skipSaved: true),
                );
              }
              final food = _suggestions[index];
              final kcalText = food.kcalPer100g != null
                  ? '${food.kcalPer100g!.round()} kcal / 100g'
                  : '- kcal / 100g';
              return ListTile(
                dense: true,
                title: Text(food.name, style: RemahTypography.bodyStrong),
                trailing: Text(kcalText, style: RemahTypography.caption),
                onTap: () => _quickLogFood(
                  food,
                  presetGrams: _suggestionParsed?.grams,
                ),
              );
            },
          ),
        ),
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
                                color: RemahColors.onDayFill,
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
                        color: RemahColors.onDayFill,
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
          color: RemahColors.inputBar,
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
                            ? RemahColors.onAccent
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
