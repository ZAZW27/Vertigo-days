import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/body_detail_screen.dart';
import 'package:remah/ui/screens/first_launch_screen.dart';
import 'package:remah/ui/screens/sub_screens.dart';
import 'package:remah/ui/widgets/api_key_tutorial_modal.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  late final Stream<UserSetting> _settingsStream = _repo.watchSettings();
  final AiConfigStore _aiStore = AiConfigStore();
  final FoodLookupService _lookupService = FoodLookupService();

  AiConfig _aiConfig = const AiConfig();
  bool _fetchingModels = false;
  bool _checkingModel = false;
  bool? _lastCheckOk;
  String? _aiStatus;

  @override
  void initState() {
    super.initState();
    _loadAiConfig();
  }

  Future<void> _loadAiConfig() async {
    final cfg = await _aiStore.load();
    if (!mounted) return;
    setState(() => _aiConfig = cfg);
  }

  Future<void> _editIntGoal({
    required String title,
    required String suffix,
    required int currentValue,
    required int minValue,
    required Future<void> Function(int value) onSave,
  }) async {
    final saved = await showDialog<int>(
      context: context,
      builder: (context) => _EditIntDialog(
        title: title,
        suffix: suffix,
        currentValue: currentValue,
        minValue: minValue,
      ),
    );
    if (saved != null) {
      await onSave(saved);
    }
  }

  Future<void> _editAiKey() async {
    final updated = await showDialog<_ApiKeyDialogResult>(
      context: context,
      builder: (_) => _SmartApiKeyDialog(initial: _aiConfig),
    );
    if (updated == null) return;

    if (updated.cleared) {
      await _aiStore.save(const AiConfig());
      if (!mounted) return;
      setState(() {
        _aiConfig = const AiConfig();
        _aiStatus = 'API key removed.';
      });
      return;
    }

    final draftConfig = AiConfig(
      apiKey: updated.apiKey,
      provider: updated.provider,
      customProviderName: updated.customProviderName,
      customBaseUrl: updated.customBaseUrl,
      selectedModel: _aiConfig.selectedModel,
      cachedModels: const [],
    );

    await _fetchAndCacheModels(draftConfig);
  }

  Future<void> _fetchAndCacheModels(AiConfig baseConfig) async {
    setState(() {
      _fetchingModels = true;
      _aiStatus = 'Checking ${baseConfig.providerDisplayName} models...';
    });

    try {
      final models = await _lookupService.discoverModels(baseConfig);
      final chosenModel = models.any((m) => m.id == baseConfig.selectedModel)
          ? baseConfig.selectedModel
          : (models.isNotEmpty ? models.first.id : baseConfig.selectedModel);

      final savedConfig = AiConfig(
        apiKey: baseConfig.apiKey,
        provider: baseConfig.provider,
        customProviderName: baseConfig.customProviderName,
        customBaseUrl: baseConfig.customBaseUrl,
        selectedModel: chosenModel,
        cachedModels: models,
      );
      await _aiStore.save(savedConfig);
      await _repo.updateSettings(
        UserSettingsCompanion(geminiModel: Value(chosenModel)),
      );
      if (!mounted) return;
      setState(() {
        _aiConfig = savedConfig;
        _fetchingModels = false;
        _aiStatus = models.isEmpty
            ? 'Key saved, but no models were returned.'
            : 'Detected ${savedConfig.providerDisplayName} · ${models.length} models cached.';
      });
    } on FoodLookupException catch (e) {
      // Save key anyway so user doesn't lose it if offline
      await _aiStore.save(baseConfig);
      if (!mounted) return;
      setState(() {
        _aiConfig = baseConfig;
        _fetchingModels = false;
        _aiStatus = e.message;
      });
    } catch (e) {
      await _aiStore.save(baseConfig);
      if (!mounted) return;
      setState(() {
        _aiConfig = baseConfig;
        _fetchingModels = false;
        _aiStatus = 'Could not load models: $e';
      });
    }
  }

  Future<void> _openModelPicker() async {
    if (!_aiConfig.hasKey) {
      await _editAiKey();
      return;
    }

    // Only fetch if not cached yet! Otherwise opens instantly from cache.
    if (_aiConfig.cachedModels.isEmpty) {
      await _fetchAndCacheModels(_aiConfig);
      if (!mounted || _aiConfig.cachedModels.isEmpty) return;
    }

    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _CachedModelPickerSheet(
        providerName: _aiConfig.providerDisplayName,
        models: _aiConfig.cachedModels,
        selectedModelId: _aiConfig.selectedModel,
        onRefresh: () async {
          Navigator.of(context).pop();
          await _fetchAndCacheModels(_aiConfig);
          if (mounted && _aiConfig.cachedModels.isNotEmpty) {
            _openModelPicker();
          }
        },
      ),
    );

    if (picked != null && picked.isNotEmpty) {
      final updated = AiConfig(
        apiKey: _aiConfig.apiKey,
        provider: _aiConfig.provider,
        customProviderName: _aiConfig.customProviderName,
        customBaseUrl: _aiConfig.customBaseUrl,
        selectedModel: picked,
        cachedModels: _aiConfig.cachedModels,
      );
      await _aiStore.save(updated);
      await _repo.updateSettings(
        UserSettingsCompanion(geminiModel: Value(picked)),
      );
      if (!mounted) return;
      setState(() {
        _aiConfig = updated;
        _lastCheckOk = null;
        _aiStatus = null;
      });
    }
  }

  Future<void> _checkSelectedModel() async {
    if (!_aiConfig.hasKey) {
      setState(() {
        _lastCheckOk = false;
        _aiStatus = 'Add an API key first.';
      });
      return;
    }
    setState(() {
      _checkingModel = true;
      _lastCheckOk = null;
      _aiStatus = 'Testing ${_aiConfig.selectedModel}...';
    });
    try {
      final ms = await _lookupService.testSelectedModel(_aiConfig);
      if (!mounted) return;
      setState(() {
        _checkingModel = false;
        _lastCheckOk = true;
        _aiStatus = 'Working! (${ms} ms)';
      });
    } on FoodLookupException catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingModel = false;
        _lastCheckOk = false;
        _aiStatus = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingModel = false;
        _lastCheckOk = false;
        _aiStatus = 'Check failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final numFmt = NumberFormat('#,###');
    return StreamBuilder<UserSetting>(
      stream: _settingsStream,
      builder: (context, snapshot) {
        final settings = snapshot.data;
        final kcal = settings?.calorieGoal ?? 2000;
        final carbs = settings?.carbsGoalG ?? 250;
        final protein = settings?.proteinGoalG ?? 100;
        final fat = settings?.fatGoalG ?? 65;
        final saveLocally = settings?.saveFoodsLocally ?? true;

        return Column(
          children: [
            RemahPageHeader(title: S.tabSettings, showBack: false),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.language, style: RemahTypography.bodyStrong),
                        const SizedBox(height: 10),
                        RemahSegmentedControl(
                          options: const ['English', 'Indonesia'],
                          selectedIndex:
                              AppLanguageController.instance.isId ? 1 : 0,
                          onSelect: (i) {
                            AppLanguageController.instance
                                .setLang(i == 1 ? AppLang.id : AppLang.en);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.dailyGoals, style: RemahTypography.bodyStrong),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: RemahInputTile(
                                label: S.calories,
                                value: '${numFmt.format(kcal)} kcal',
                                onTap: () => _editIntGoal(
                                  title: S.calories,
                                  suffix: 'kcal',
                                  currentValue: kcal,
                                  minValue: 800,
                                  onSave: (v) => _repo.updateSettings(
                                    UserSettingsCompanion(
                                      calorieGoal: Value(v),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: RemahInputTile(
                                label: S.carbs,
                                value: '$carbs g',
                                onTap: () => _editIntGoal(
                                  title: S.carbs,
                                  suffix: 'g',
                                  currentValue: carbs,
                                  minValue: 10,
                                  onSave: (v) => _repo.updateSettings(
                                    UserSettingsCompanion(carbsGoalG: Value(v)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: RemahInputTile(
                                label: S.protein,
                                value: '$protein g',
                                onTap: () => _editIntGoal(
                                  title: S.protein,
                                  suffix: 'g',
                                  currentValue: protein,
                                  minValue: 10,
                                  onSave: (v) => _repo.updateSettings(
                                    UserSettingsCompanion(
                                      proteinGoalG: Value(v),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: RemahInputTile(
                                label: S.fat,
                                value: '$fat g',
                                onTap: () => _editIntGoal(
                                  title: S.fat,
                                  suffix: 'g',
                                  currentValue: fat,
                                  minValue: 10,
                                  onSave: (v) => _repo.updateSettings(
                                    UserSettingsCompanion(fatGoalG: Value(v)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _SettingsLinkRow(
                          icon: Icons.calculate_outlined,
                          label: S.goalCalculator,
                          onTap: () {
                            Navigator.of(context).push(
                              RemahPageRoute(
                                builder: (_) =>
                                    GoalCalculatorScreen(db: widget.db),
                              ),
                            );
                          },
                        ),
                        const Divider(color: RemahColors.onSurface14),
                        _SettingsLinkRow(
                          icon: Icons.accessibility_new_rounded,
                          label: S.bodyAndMeasurements,
                          onTap: () {
                            Navigator.of(context).push(
                              RemahPageRoute(
                                builder: (_) => BodyDetailScreen(db: widget.db),
                              ),
                            );
                          },
                        ),
                        const Divider(color: RemahColors.onSurface14),
                        _SettingsLinkRow(
                          icon: Icons.notifications_none_rounded,
                          label: S.reminders,
                          onTap: () {
                            Navigator.of(context).push(
                              RemahPageRoute(
                                builder: (_) => RemindersScreen(db: widget.db),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                S.saveFoodsTitle,
                                style: RemahTypography.bodyStrong,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                S.saveFoodsSubtitle,
                                style: RemahTypography.caption,
                              ),
                            ],
                          ),
                        ),
                        RemahToggle(
                          value: saveLocally,
                          onChanged: (v) => _repo.updateSettings(
                            UserSettingsCompanion(saveFoodsLocally: Value(v)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<bool>(
                    valueListenable: photoLoggingEnabledNotifier,
                    builder: (context, photoEnabled, _) => RemahSurfaceCard(
                      child: Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Photo food logging',
                                  style: RemahTypography.bodyStrong,
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Off by default for low-end devices. Uses internet & a (+ camera) AI model.',
                                  style: RemahTypography.label,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          RemahToggle(
                            value: photoEnabled,
                            onChanged: (v) =>
                                _aiStore.setPhotoLoggingEnabled(v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'AI Provider (optional fallback)',
                                style: RemahTypography.bodyStrong,
                              ),
                            ),
                            RemahTapScale(
                              onTap: () => showApiKeyTutorialModal(context),
                              haptic: true,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: RemahColors.onSurface14,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.help_outline_rounded,
                                      size: 13,
                                      color: RemahColors.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Guide',
                                      style: RemahTypography.caption.copyWith(
                                        color: RemahColors.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_aiConfig.hasKey) ...[
                              const SizedBox(width: 6),
                              RemahNutrientChip(
                                label: _aiConfig.providerDisplayName,
                                highlighted: true,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        RemahInputTile(
                          label:
                              'API key (auto-detects Gemini, Claude, GPT, Groq, Grok, OpenRouter)',
                          value: AiConfig.maskKey(_aiConfig.apiKey),
                          onTap: _fetchingModels ? null : _editAiKey,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: RemahInputTile(
                                label: _aiConfig.cachedModels.isNotEmpty
                                    ? 'Model (${_aiConfig.cachedModels.length} cached · tap to pick)'
                                    : 'Model (tap to load available models)',
                                value: _fetchingModels
                                    ? 'Loading models...'
                                    : (_aiConfig.hasKey
                                        ? _aiConfig.selectedModelDisplay
                                        : 'Add API key first'),
                                onTap: _fetchingModels || _checkingModel
                                    ? null
                                    : _openModelPicker,
                              ),
                            ),
                            if (_aiConfig.hasKey) ...[
                              const SizedBox(width: 8),
                              RemahTapScale(
                                onTap: _fetchingModels || _checkingModel
                                    ? null
                                    : _checkSelectedModel,
                                haptic: true,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 15,
                                  ),
                                  decoration: BoxDecoration(
                                    color: RemahColors.accent,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: _checkingModel
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: RemahColors.text,
                                          ),
                                        )
                                      : Text(
                                          'Check',
                                          style: RemahTypography.bodyStrong
                                              .copyWith(
                                            color: RemahColors.text,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (_aiStatus != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_lastCheckOk != null) ...[
                                Icon(
                                  _lastCheckOk!
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                  size: 15,
                                  color: RemahColors.accent,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  _aiStatus!,
                                  style: RemahTypography.caption.copyWith(
                                    color: RemahColors.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        const Text(
                          'Keys stay encrypted on your phone. Free-tier limits can change, and providers may use free-tier prompts to improve their products.',
                          style: RemahTypography.caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    onTap: () {
                      Navigator.of(context).push(
                        RemahPageRoute(
                          builder: (_) => FirstLaunchScreen(db: widget.db),
                        ),
                      );
                    },
                    child: const Row(
                      children: [
                        Icon(
                          Icons.waving_hand_outlined,
                          size: 20,
                          color: RemahColors.onSurface,
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Re-open First Launch setup',
                            style: RemahTypography.bodyStrong,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: RemahColors.onSurface72,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SettingsLinkRow extends StatelessWidget {
  const _SettingsLinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: RemahColors.onSurface),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: RemahTypography.bodyStrong)),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: RemahColors.onSurface72,
            ),
          ],
        ),
      ),
    );
  }
}

class _EditIntDialog extends StatefulWidget {
  const _EditIntDialog({
    required this.title,
    required this.suffix,
    required this.currentValue,
    required this.minValue,
  });

  final String title;
  final String suffix;
  final int currentValue;
  final int minValue;

  @override
  State<_EditIntDialog> createState() => _EditIntDialogState();
}

class _EditIntDialogState extends State<_EditIntDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.currentValue.toString());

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
        keyboardType: TextInputType.number,
        autofocus: true,
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          suffixText: widget.suffix,
          suffixStyle: RemahTypography.label,
          enabledBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: RemahColors.onSurface40),
          ),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: RemahColors.accent),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: () {
            final parsed = int.tryParse(_controller.text.trim());
            if (parsed != null && parsed >= widget.minValue) {
              Navigator.of(context).pop(parsed);
            }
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

class _ApiKeyDialogResult {
  const _ApiKeyDialogResult({
    this.cleared = false,
    this.apiKey = '',
    this.provider = AiProviderKind.gemini,
    this.customProviderName,
    this.customBaseUrl,
  });

  final bool cleared;
  final String apiKey;
  final AiProviderKind provider;
  final String? customProviderName;
  final String? customBaseUrl;
}

/// Auto-detects provider as the user pastes/types an API key.
/// Only shows custom host name & base URL inputs if the key prefix is unrecognized.
class _SmartApiKeyDialog extends StatefulWidget {
  const _SmartApiKeyDialog({required this.initial});

  final AiConfig initial;

  @override
  State<_SmartApiKeyDialog> createState() => _SmartApiKeyDialogState();
}

class _SmartApiKeyDialogState extends State<_SmartApiKeyDialog> {
  late final TextEditingController _keyC =
      TextEditingController(text: widget.initial.apiKey ?? '');
  late final TextEditingController _hostNameC =
      TextEditingController(text: widget.initial.customProviderName ?? '');
  late final TextEditingController _baseUrlC =
      TextEditingController(text: widget.initial.customBaseUrl ?? '');
  bool _obscure = true;
  late AiProviderKind _detected = widget.initial.hasKey
      ? AiConfig.detectProvider(widget.initial.apiKey!)
      : AiProviderKind.gemini;

  @override
  void dispose() {
    _keyC.dispose();
    _hostNameC.dispose();
    _baseUrlC.dispose();
    super.dispose();
  }

  void _onKeyChanged(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    final next = AiConfig.detectProvider(trimmed);
    if (next != _detected) {
      setState(() => _detected = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasInput = _keyC.text.trim().isNotEmpty;
    final isCustom = hasInput && _detected == AiProviderKind.custom;

    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        'AI API Key',
        style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _keyC,
              obscureText: _obscure,
              autofocus: true,
              onChanged: _onKeyChanged,
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              cursorColor: RemahColors.accent,
              decoration: InputDecoration(
                hintText: 'Paste API key (AIza, AQ., sk-, gsk_, xai-...)',
                hintStyle: RemahTypography.caption,
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: RemahColors.onSurface72,
                    size: 20,
                  ),
                ),
                enabledBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: RemahColors.onSurface40),
                ),
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: RemahColors.accent),
                ),
              ),
            ),
            if (hasInput) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Detected: ', style: RemahTypography.caption),
                  RemahNutrientChip(
                    label: isCustom
                        ? 'Unrecognized key (Custom)'
                        : AiConfig.defaultProviderName(_detected),
                    highlighted: !isCustom,
                  ),
                ],
              ),
            ],
            if (isCustom) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _hostNameC,
                style:
                    RemahTypography.body.copyWith(color: RemahColors.onSurface),
                cursorColor: RemahColors.accent,
                decoration: const InputDecoration(
                  labelText: 'Provider / Hoster name',
                  labelStyle: RemahTypography.caption,
                  hintText: 'e.g. DeepSeek, Together, Ollama',
                  hintStyle: RemahTypography.caption,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _baseUrlC,
                style:
                    RemahTypography.body.copyWith(color: RemahColors.onSurface),
                cursorColor: RemahColors.accent,
                decoration: const InputDecoration(
                  labelText: 'OpenAI-compatible Base URL',
                  labelStyle: RemahTypography.caption,
                  hintText: 'https://api.example.com/v1',
                  hintStyle: RemahTypography.caption,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.initial.hasKey)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const _ApiKeyDialogResult(cleared: true)),
            child: Text(
              'Remove',
              style: RemahTypography.label.copyWith(color: RemahColors.accent),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: RemahTypography.label),
        ),
        TextButton(
          onPressed: () {
            final key = _keyC.text.trim();
            if (key.isEmpty) return;
            Navigator.of(context).pop(
              _ApiKeyDialogResult(
                apiKey: key,
                provider: AiConfig.detectProvider(key),
                customProviderName: _hostNameC.text.trim(),
                customBaseUrl: _baseUrlC.text.trim(),
              ),
            );
          },
          child: Text(
            'Change',
            style:
                RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}

/// Bottom sheet showing cached models (no network call) with "(+ camera)" badges
/// and a Refresh button if the user wants to re-fetch.
class _CachedModelPickerSheet extends StatelessWidget {
  const _CachedModelPickerSheet({
    required this.providerName,
    required this.models,
    required this.selectedModelId,
    required this.onRefresh,
  });

  final String providerName;
  final List<AiModelInfo> models;
  final String selectedModelId;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$providerName models',
                      style: RemahTypography.title.copyWith(
                        color: RemahColors.onSurface,
                      ),
                    ),
                    const Text(
                      'Cached on device · (+ camera) supports meal photos',
                      style: RemahTypography.caption,
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onRefresh,
                tooltip: 'Refresh models',
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: RemahColors.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: models.length,
              separatorBuilder: (_, _) =>
                  const Divider(color: RemahColors.onSurface14, height: 1),
              itemBuilder: (context, index) {
                final m = models[index];
                final selected = m.id == selectedModelId;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    m.displayName,
                    style: RemahTypography.bodyStrong.copyWith(
                      color:
                          selected ? RemahColors.accent : RemahColors.onSurface,
                    ),
                  ),
                  trailing: selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: RemahColors.accent,
                          size: 20,
                        )
                      : null,
                  onTap: () => Navigator.of(context).pop(m.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
