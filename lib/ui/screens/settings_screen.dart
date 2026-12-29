import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/secure_key_store.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/body_detail_screen.dart';
import 'package:remah/ui/screens/first_launch_screen.dart';
import 'package:remah/ui/screens/sub_screens.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  final SecureKeyStore _keyStore = SecureKeyStore();
  String? _maskedGeminiKey;

  @override
  void initState() {
    super.initState();
    _loadKeyMask();
  }

  Future<void> _loadKeyMask() async {
    final key = await _keyStore.getGeminiApiKey();
    if (!mounted) return;
    setState(() => _maskedGeminiKey = SecureKeyStore.maskKey(key));
  }

  Future<void> _editGeminiKey() async {
    final existing = await _keyStore.getGeminiApiKey();
    if (!mounted) return;
    final result = await showDialog<String?>(
      context: context,
      builder: (_) => _EditTextDialog(
        title: 'Gemini API key',
        hint: 'Paste your Google AI Studio key',
        initialValue: existing ?? '',
        obscure: true,
        allowClear: existing != null && existing.isNotEmpty,
      ),
    );
    if (result != null) {
      await _keyStore.setGeminiApiKey(result.isEmpty ? null : result);
      await _loadKeyMask();
    }
  }

  Future<void> _editGeminiModel(String currentModel) async {
    final result = await showDialog<String?>(
      context: context,
      builder: (_) => _EditTextDialog(
        title: 'Gemini model name',
        hint: 'e.g. gemini-2.5-flash',
        initialValue: currentModel,
      ),
    );
    if (result != null && result.trim().isNotEmpty) {
      await _repo.updateSettings(
        UserSettingsCompanion(geminiModel: Value(result.trim())),
      );
    }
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

  @override
  Widget build(BuildContext context) {
    final numFmt = NumberFormat('#,###');
    return StreamBuilder<UserSetting>(
      stream: _repo.watchSettings(),
      builder: (context, snapshot) {
        final settings = snapshot.data;
        final kcal = settings?.calorieGoal ?? 2000;
        final carbs = settings?.carbsGoalG ?? 250;
        final protein = settings?.proteinGoalG ?? 100;
        final fat = settings?.fatGoalG ?? 65;
        final saveLocally = settings?.saveFoodsLocally ?? true;
        final model = settings?.geminiModel ?? 'gemini-2.5-flash';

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
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Gemini AI (optional fallback)',
                          style: RemahTypography.bodyStrong,
                        ),
                        const SizedBox(height: 10),
                        RemahInputTile(
                          label: 'API key (stored securely on device)',
                          value: _maskedGeminiKey ?? 'Not set',
                          onTap: _editGeminiKey,
                        ),
                        const SizedBox(height: 8),
                        RemahInputTile(
                          label: 'Model',
                          value: model,
                          onTap: () => _editGeminiModel(model),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Free-tier limits can change, and Google may use free-tier prompts to improve its products.',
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

class _EditTextDialog extends StatefulWidget {
  const _EditTextDialog({
    required this.title,
    required this.hint,
    required this.initialValue,
    this.obscure = false,
    this.allowClear = false,
  });

  final String title;
  final String hint;
  final String initialValue;
  final bool obscure;
  final bool allowClear;

  @override
  State<_EditTextDialog> createState() => _EditTextDialogState();
}

class _EditTextDialogState extends State<_EditTextDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);
  late bool _obscure = widget.obscure;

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
        obscureText: _obscure,
        autofocus: true,
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: RemahTypography.label,
          suffixIcon: widget.obscure
              ? IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: RemahColors.onSurface72,
                    size: 20,
                  ),
                )
              : null,
          enabledBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: RemahColors.onSurface40),
          ),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: RemahColors.accent),
          ),
        ),
      ),
      actions: [
        if (widget.allowClear)
          TextButton(
            onPressed: () => Navigator.of(context).pop(''),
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
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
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
