import 'package:flutter/material.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Screen 10: "Want something specific?" bottom sheet for vague food names.
/// Returns `true` for Yes (show variants), `false` for No (use generic), `null` if dismissed.
Future<bool?> showVagueFoodSheet(
  BuildContext context, {
  required String query,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Want something specific?',
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            '"$query" has several varieties in your library. Pick one, or use the generic version?',
            style: RemahTypography.label,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: RemahSecondaryButton(
                  label: 'No, generic',
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: RemahPrimaryButton(
                  label: 'Yes, pick',
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Screen 11: Searchable variant list bottom sheet.
Future<Food?> showVariantPickerSheet(
  BuildContext context, {
  required String title,
  required List<Food> variants,
}) {
  return showModalBottomSheet<Food>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _VariantPickerBody(title: title, variants: variants),
  );
}

class _VariantPickerBody extends StatefulWidget {
  const _VariantPickerBody({required this.title, required this.variants});

  final String title;
  final List<Food> variants;

  @override
  State<_VariantPickerBody> createState() => _VariantPickerBodyState();
}

class _VariantPickerBodyState extends State<_VariantPickerBody> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.variants
        .where((f) => f.name.toLowerCase().contains(_filter.toLowerCase()))
        .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Choose ${widget.title}',
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            decoration: BoxDecoration(
              color: RemahColors.onSurface10,
              borderRadius: BorderRadius.circular(18),
            ),
            child: TextField(
              onChanged: (v) => setState(() => _filter = v),
              style:
                  RemahTypography.body.copyWith(color: RemahColors.onSurface),
              cursorColor: RemahColors.accent,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Filter variants...',
                hintStyle: RemahTypography.label,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filtered.length,
              separatorBuilder: (_, _) =>
                  const Divider(color: RemahColors.onSurface14),
              itemBuilder: (context, index) {
                final food = filtered[index];
                final kcalText = food.kcalPer100g != null
                    ? '${food.kcalPer100g!.round()} kcal / 100 g'
                    : '- kcal / 100 g';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(food.name, style: RemahTypography.bodyStrong),
                  subtitle: Text(kcalText, style: RemahTypography.caption),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: RemahColors.onSurface72,
                  ),
                  onTap: () => Navigator.of(context).pop(food),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class AmountSelection {
  const AmountSelection({required this.grams, this.portionLabel});

  final double grams;
  final String? portionLabel;
}

/// Screen 12: Amount sheet with grams field, portion shortcuts, and live macros.
Future<AmountSelection?> showAmountSheet(
  BuildContext context, {
  required Food food,
  required List<FoodPortion> portions,
  double? initialGrams,
}) {
  return showModalBottomSheet<AmountSelection>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _AmountSheetBody(
      food: food,
      portions: portions,
      initialGrams: initialGrams,
    ),
  );
}

class _AmountSheetBody extends StatefulWidget {
  const _AmountSheetBody({
    required this.food,
    required this.portions,
    this.initialGrams,
  });

  final Food food;
  final List<FoodPortion> portions;
  final double? initialGrams;

  @override
  State<_AmountSheetBody> createState() => _AmountSheetBodyState();
}

class _AmountSheetBodyState extends State<_AmountSheetBody> {
  late final TextEditingController _gramsController;
  late final TextEditingController _piecesController;
  String? _selectedPortion;
  late double _gramsPerUnit;
  late String _unitName;

  /// Extracts (gramsPerSingleUnit, unitName) from a portion like "3 keping" (30g) -> (10g, "keping")
  /// or "1 butir" (50g) -> (50g, "butir").
  static ({double gramsPerUnit, String unitName}) _parseUnitInfo(
    FoodPortion? portion,
  ) {
    if (portion == null || portion.grams <= 0) {
      return (gramsPerUnit: 100.0, unitName: 'serving');
    }
    final match = RegExp(r'^(\d+(?:[.,]\d+)?)\s*(.+)$')
        .firstMatch(portion.label.trim());
    if (match != null) {
      final qty =
          double.tryParse(match.group(1)!.replaceAll(',', '.')) ?? 1.0;
      final name = match.group(2)!.trim();
      if (qty > 0 && name.isNotEmpty) {
        return (gramsPerUnit: portion.grams / qty, unitName: name);
      }
    }
    return (gramsPerUnit: portion.grams, unitName: portion.label.trim());
  }

  @override
  void initState() {
    super.initState();
    final defaultPortion =
        widget.portions.isNotEmpty ? widget.portions.first : null;
    final info = _parseUnitInfo(defaultPortion);
    _gramsPerUnit = info.gramsPerUnit;
    _unitName = info.unitName;

    final startGrams = widget.initialGrams ?? defaultPortion?.grams ?? 100.0;
    _selectedPortion =
        widget.initialGrams == null ? defaultPortion?.label : null;

    _gramsController = TextEditingController(text: _fmtNum(startGrams));
    _piecesController = TextEditingController(
      text: _fmtNum(startGrams / _gramsPerUnit),
    );
  }

  @override
  void dispose() {
    _gramsController.dispose();
    _piecesController.dispose();
    super.dispose();
  }

  String _fmtNum(double v) {
    if ((v - v.roundToDouble()).abs() < 0.05) return v.round().toString();
    return v.toStringAsFixed(1);
  }

  double get _grams =>
      double.tryParse(_gramsController.text.trim().replaceAll(',', '.')) ?? 0;

  double get _pieces =>
      _gramsPerUnit > 0 ? _grams / _gramsPerUnit : 0;

  void _onGramsChanged(String raw) {
    final g = double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;
    setState(() {
      _selectedPortion = null;
      final pText = _fmtNum(g / _gramsPerUnit);
      _piecesController.value = TextEditingValue(
        text: pText,
        selection: TextSelection.collapsed(offset: pText.length),
      );
    });
  }

  void _onPiecesChanged(String raw) {
    final p = double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;
    setState(() {
      _selectedPortion = null;
      final gText = _fmtNum(p * _gramsPerUnit);
      _gramsController.value = TextEditingValue(
        text: gText,
        selection: TextSelection.collapsed(offset: gText.length),
      );
    });
  }

  void _stepPieces(double delta) {
    final next = (_pieces + delta).clamp(0.5, 999.0);
    final pText = _fmtNum(next);
    final gText = _fmtNum(next * _gramsPerUnit);
    setState(() {
      _selectedPortion = null;
      _piecesController.text = pText;
      _gramsController.text = gText;
    });
  }

  String _fmtValForGrams(double? per100, double grams, {String unit = ''}) {
    if (per100 == null) return '-';
    final v = per100 * grams / 100.0;
    final text = v >= 10 ? v.round().toString() : v.toStringAsFixed(1);
    return unit.isEmpty ? text : '$text$unit';
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.food;
    final unitKcal = _fmtValForGrams(f.kcalPer100g, _gramsPerUnit);
    final unitC = _fmtValForGrams(f.carbsPer100g, _gramsPerUnit, unit: 'g');
    final unitP = _fmtValForGrams(f.proteinPer100g, _gramsPerUnit, unit: 'g');
    final unitF = _fmtValForGrams(f.fatPer100g, _gramsPerUnit, unit: 'g');

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              f.name,
              style:
                  RemahTypography.title.copyWith(color: RemahColors.onSurface),
            ),
            if (f.benefitNote != null && f.benefitNote!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(f.benefitNote!, style: RemahTypography.caption),
            ],
            const SizedBox(height: 12),
            // Grams input (updates Pieces live)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _gramsController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: _onGramsChanged,
                      style: RemahTypography.display.copyWith(fontSize: 24),
                      cursorColor: RemahColors.accent,
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        labelText: 'Grams',
                        labelStyle: RemahTypography.caption,
                      ),
                    ),
                  ),
                  const Text('g', style: RemahTypography.bodyStrong),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Bidirectional Pieces / Units input (updates Grams live)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _piecesController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: _onPiecesChanged,
                      style: RemahTypography.display.copyWith(fontSize: 22),
                      cursorColor: RemahColors.accent,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        labelText: 'Pieces ($_unitName · ${_fmtNum(_gramsPerUnit)}g each)',
                        labelStyle: RemahTypography.caption,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _stepPieces(-1),
                    icon: const Icon(
                      Icons.remove_circle_outline_rounded,
                      color: RemahColors.onSurface72,
                      size: 22,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _stepPieces(1),
                    icon: const Icon(
                      Icons.add_circle_outline_rounded,
                      color: RemahColors.accent,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.portions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.portions.map((p) {
                  final active = _selectedPortion == p.label;
                  return GestureDetector(
                    onTap: () {
                      final info = _parseUnitInfo(p);
                      setState(() {
                        _selectedPortion = p.label;
                        _gramsPerUnit = info.gramsPerUnit;
                        _unitName = info.unitName;
                        _gramsController.text = _fmtNum(p.grams);
                        _piecesController.text =
                            _fmtNum(p.grams / _gramsPerUnit);
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? RemahColors.accent
                            : RemahColors.onSurface10,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '${p.label} (${p.grams.round()}g)',
                        style: RemahTypography.caption.copyWith(
                          color:
                              active ? RemahColors.text : RemahColors.onSurface,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            // Per-1-piece composition & multiplier indicator
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '1 $_unitName (${_fmtNum(_gramsPerUnit)}g): $unitKcal kcal · C $unitC · P $unitP · F $unitF\n'
                '× ${_fmtNum(_pieces)} $_unitName = ${_fmtNum(_grams)}g total',
                style: RemahTypography.caption,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                RemahNutrientChip(
                  label: '${_fmtValForGrams(f.kcalPer100g, _grams)} kcal',
                  highlighted: true,
                ),
                RemahNutrientChip(
                  label:
                      'C ${_fmtValForGrams(f.carbsPer100g, _grams, unit: 'g')}',
                ),
                RemahNutrientChip(
                  label:
                      'P ${_fmtValForGrams(f.proteinPer100g, _grams, unit: 'g')}',
                ),
                RemahNutrientChip(
                  label:
                      'F ${_fmtValForGrams(f.fatPer100g, _grams, unit: 'g')}',
                ),
              ],
            ),
            const SizedBox(height: 18),
            RemahPrimaryButton(
              label: 'Add to Diary',
              onPressed: _grams > 0
                  ? () => Navigator.of(context).pop(
                        AmountSelection(
                          grams: _grams,
                          portionLabel: _selectedPortion ??
                              '${_fmtNum(_pieces)} $_unitName',
                        ),
                      )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Typo confirmation sheet shown ONLY when the AI flags a possible typo or brand ambiguity
/// (e.g. "roti bondi" -> "Roti Bondy", "Roti Bonti", or keep original spelling).
Future<String?> showTypoConfirmationSheet(
  BuildContext context, {
  required String typedQuery,
  required List<String> suggestions,
}) {
  final options = <String>[
    ...suggestions.where((s) => s.toLowerCase() != typedQuery.toLowerCase()),
  ];
  return showModalBottomSheet<String>(
    context: context,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Did you mean...?',
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            'Pick the right spelling for "$typedQuery", or keep your original wording.',
            style: RemahTypography.label,
          ),
          const SizedBox(height: 12),
          ...options.map(
            (opt) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RemahPrimaryButton(
                label: opt,
                onPressed: () => Navigator.of(context).pop(opt),
              ),
            ),
          ),
          RemahSecondaryButton(
            label: 'Keep "$typedQuery"',
            onPressed: () => Navigator.of(context).pop(typedQuery),
          ),
        ],
      ),
    ),
  );
}

/// Screen 11 (online variant picker): lets user pick from Open Food Facts matches
/// without auto-renaming their generic query (e.g. "ikan bakar" vs "Perencah Ikan Bakar").
Future<RemoteFoodResult?> showRemoteVariantPickerSheet(
  BuildContext context, {
  required String title,
  required List<RemoteFoodResult> candidates,
}) {
  return showModalBottomSheet<RemoteFoodResult>(
    context: context,
    isScrollControlled: true,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Packaged matches for "$title"',
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pick one from Open Food Facts, or close to estimate the generic dish instead.',
            style: RemahTypography.caption,
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: candidates.length,
              separatorBuilder: (_, _) =>
                  const Divider(color: RemahColors.onSurface14),
              itemBuilder: (context, index) {
                final item = candidates[index];
                final kcalText = item.kcalPer100g != null
                    ? '${item.kcalPer100g!.round()} kcal / 100 g'
                    : '- kcal / 100 g';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name, style: RemahTypography.bodyStrong),
                  subtitle: Text(kcalText, style: RemahTypography.caption),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: RemahColors.onSurface72,
                  ),
                  onTap: () => Navigator.of(context).pop(item),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Sheet for reviewing & editing an online lookup result (Open Food Facts or Gemini AI)
/// before saving to the diary (and local library if enabled).
Future<PendingFoodDraft?> showReviewRemoteFoodSheet(
  BuildContext context, {
  required VertigoRepository repo,
  required RemoteFoodResult result,
  double? initialGrams,
}) {
  return showModalBottomSheet<PendingFoodDraft>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ReviewRemoteFoodBody(
      repo: repo,
      result: result,
      initialGrams: initialGrams,
    ),
  );
}

class _ReviewRemoteFoodBody extends StatefulWidget {
  const _ReviewRemoteFoodBody({
    required this.repo,
    required this.result,
    this.initialGrams,
  });

  final VertigoRepository repo;
  final RemoteFoodResult result;
  final double? initialGrams;

  @override
  State<_ReviewRemoteFoodBody> createState() => _ReviewRemoteFoodBodyState();
}

class _ReviewRemoteFoodBodyState extends State<_ReviewRemoteFoodBody> {
  late final TextEditingController _nameC =
      TextEditingController(text: widget.result.name);
  late final TextEditingController _gramsC = TextEditingController(
    text: (widget.initialGrams ?? widget.result.defaultPortionGrams ?? 100)
        .round()
        .toString(),
  );
  late final TextEditingController _kcalC = TextEditingController(
    text: widget.result.kcalPer100g?.round().toString() ?? '',
  );
  late final TextEditingController _carbsC = TextEditingController(
    text: widget.result.carbsPer100g?.toStringAsFixed(1) ?? '',
  );
  late final TextEditingController _proteinC = TextEditingController(
    text: widget.result.proteinPer100g?.toStringAsFixed(1) ?? '',
  );
  late final TextEditingController _fatC = TextEditingController(
    text: widget.result.fatPer100g?.toStringAsFixed(1) ?? '',
  );
  late final TextEditingController _noteC =
      TextEditingController(text: widget.result.benefitNote ?? '');

  @override
  void dispose() {
    _nameC.dispose();
    _gramsC.dispose();
    _kcalC.dispose();
    _carbsC.dispose();
    _proteinC.dispose();
    _fatC.dispose();
    _noteC.dispose();
    super.dispose();
  }

  double? _opt(TextEditingController c) {
    final t = c.text.trim().replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
  }

  Future<void> _confirm() async {
    final name = _nameC.text.trim();
    if (name.isEmpty) return;
    final grams = _opt(_gramsC) ?? 100;
    final kcal100 = _opt(_kcalC);
    final carbs100 = _opt(_carbsC);
    final protein100 = _opt(_proteinC);
    final fat100 = _opt(_fatC);
    final note = _noteC.text.trim().isEmpty ? null : _noteC.text.trim();

    final settings = await widget.repo.db.getSettings();
    int? savedFoodId;
    if (settings.saveFoodsLocally) {
      savedFoodId = await widget.repo.saveCustomFood(
        name: name,
        kcalPer100g: kcal100,
        carbsPer100g: carbs100,
        proteinPer100g: protein100,
        fatPer100g: fat100,
        fiberPer100g: widget.result.fiberPer100g,
        sugarPer100g: widget.result.sugarPer100g,
        sodiumMgPer100g: widget.result.sodiumMgPer100g,
        vitaminsJson: widget.result.vitaminsJson,
        mineralsJson: widget.result.mineralsJson,
        benefitNote: note,
        source: widget.result.source,
        sourceId: widget.result.sourceId,
        isAiEstimate: widget.result.isAiEstimate,
        defaultPortionLabel: widget.result.defaultPortionLabel,
        defaultPortionGrams: widget.result.defaultPortionGrams,
      );
    }

    final pieceGrams = widget.result.defaultPortionGrams;
    String? computedPortionLabel = widget.result.defaultPortionLabel;
    if (pieceGrams != null && pieceGrams > 0) {
      final pcs = grams / pieceGrams;
      if ((pcs - 1.0).abs() >= 0.05) {
        final pcsStr =
            (pcs - pcs.round()).abs() < 0.05 ? '${pcs.round()}' : pcs.toStringAsFixed(1);
        computedPortionLabel = '$pcsStr pcs';
      }
    }

    final f = grams / 100.0;
    if (!mounted) return;
    Navigator.of(context).pop(
      PendingFoodDraft(
        foodId: savedFoodId,
        name: name,
        portionLabel: computedPortionLabel,
        grams: grams,
        kcal: kcal100 != null ? kcal100 * f : null,
        carbs: carbs100 != null ? carbs100 * f : null,
        protein: protein100 != null ? protein100 * f : null,
        fat: fat100 != null ? fat100 * f : null,
        fiber: widget.result.fiberPer100g != null
            ? widget.result.fiberPer100g! * f
            : null,
        sugar: widget.result.sugarPer100g != null
            ? widget.result.sugarPer100g! * f
            : null,
        sodiumMg: widget.result.sodiumMgPer100g != null
            ? widget.result.sodiumMgPer100g! * f
            : null,
        vitaminsJson: widget.result.vitaminsJson,
        mineralsJson: widget.result.mineralsJson,
        source: widget.result.source,
        isAiEstimate: widget.result.isAiEstimate,
      ),
    );
  }

  Widget _field(String label, TextEditingController c, {bool isText = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: c,
        keyboardType: isText
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.bodyStrong,
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          labelText: label,
          labelStyle: RemahTypography.caption,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final badge =
        widget.result.isAiEstimate ? 'AI estimate' : 'Open Food Facts';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Review before saving',
                    style: RemahTypography.title.copyWith(
                      color: RemahColors.onSurface,
                    ),
                  ),
                ),
                RemahNutrientChip(
                  label: badge,
                  highlighted: widget.result.isAiEstimate,
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Check and adjust any numbers (per 100 g) before adding to your Diary.',
              style: RemahTypography.caption,
            ),
            const SizedBox(height: 12),
            _field('Food name', _nameC, isText: true),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('Grams eaten', _gramsC)),
                const SizedBox(width: 8),
                Expanded(child: _field('kcal / 100g', _kcalC)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('Carbs / 100g', _carbsC)),
                const SizedBox(width: 8),
                Expanded(child: _field('Protein / 100g', _proteinC)),
                const SizedBox(width: 8),
                Expanded(child: _field('Fat / 100g', _fatC)),
              ],
            ),
            const SizedBox(height: 8),
            _field('Benefit note', _noteC, isText: true),
            const SizedBox(height: 16),
            RemahPrimaryButton(
              label: 'Confirm & add to Diary',
              onPressed: _confirm,
            ),
          ],
        ),
      ),
    );
  }
}

/// Sheet when a food isn't found locally yet (or online lookup failed):
/// offers Retry, Enter manually, or Save as Pending lookup.
Future<PendingFoodDraft?> showUnknownFoodSheet(
  BuildContext context, {
  required VertigoRepository repo,
  required String query,
  double? parsedGrams,
  String? errorMessage,
}) {
  return showModalBottomSheet<PendingFoodDraft>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _UnknownFoodBody(
      repo: repo,
      query: query,
      parsedGrams: parsedGrams,
      errorMessage: errorMessage,
    ),
  );
}

class _UnknownFoodBody extends StatefulWidget {
  const _UnknownFoodBody({
    required this.repo,
    required this.query,
    this.parsedGrams,
    this.errorMessage,
  });

  final VertigoRepository repo;
  final String query;
  final double? parsedGrams;
  final String? errorMessage;

  @override
  State<_UnknownFoodBody> createState() => _UnknownFoodBodyState();
}

class _UnknownFoodBodyState extends State<_UnknownFoodBody> {
  late final TextEditingController _nameC =
      TextEditingController(text: widget.query);
  late final TextEditingController _gramsC = TextEditingController(
    text: (widget.parsedGrams ?? 100).round().toString(),
  );
  final _kcalC = TextEditingController();
  final _carbsC = TextEditingController();
  final _proteinC = TextEditingController();
  final _fatC = TextEditingController();
  final _noteC = TextEditingController();
  bool _manualMode = false;

  @override
  void dispose() {
    _nameC.dispose();
    _gramsC.dispose();
    _kcalC.dispose();
    _carbsC.dispose();
    _proteinC.dispose();
    _fatC.dispose();
    _noteC.dispose();
    super.dispose();
  }

  double? _parseOpt(TextEditingController c) {
    final t = c.text.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  Future<void> _saveManual() async {
    final name = _nameC.text.trim();
    if (name.isEmpty) return;
    final grams = _parseOpt(_gramsC) ?? 100;
    final kcal100 = _parseOpt(_kcalC);
    final carbs100 = _parseOpt(_carbsC);
    final protein100 = _parseOpt(_proteinC);
    final fat100 = _parseOpt(_fatC);

    final id = await widget.repo.saveCustomFood(
      name: name,
      kcalPer100g: kcal100,
      carbsPer100g: carbs100,
      proteinPer100g: protein100,
      fatPer100g: fat100,
      benefitNote: _noteC.text.trim().isEmpty ? null : _noteC.text.trim(),
    );

    final factor = grams / 100.0;
    if (!mounted) return;
    Navigator.of(context).pop(
      PendingFoodDraft(
        foodId: id,
        name: name,
        grams: grams,
        kcal: kcal100 != null ? kcal100 * factor : null,
        carbs: carbs100 != null ? carbs100 * factor : null,
        protein: protein100 != null ? protein100 * factor : null,
        fat: fat100 != null ? fat100 * factor : null,
        source: 'user',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _manualMode ? 'Add custom food' : 'Not in local library yet',
              style:
                  RemahTypography.title.copyWith(color: RemahColors.onSurface),
            ),
            const SizedBox(height: 6),
            if (!_manualMode) ...[
              Text(
                widget.errorMessage ??
                    '"${widget.query}" was not found. You can enter it manually or save it as Pending lookup.',
                style: RemahTypography.label,
              ),
              const SizedBox(height: 16),
              RemahPrimaryButton(
                label: 'Enter nutrition manually',
                onPressed: () => setState(() => _manualMode = true),
              ),
              const SizedBox(height: 10),
              RemahSecondaryButton(
                label: 'Save as Pending lookup',
                onPressed: () {
                  Navigator.of(context).pop(
                    PendingFoodDraft(
                      name: widget.query,
                      grams: widget.parsedGrams,
                      itemStatus: 'pending',
                    ),
                  );
                },
              ),
            ] else ...[
              const Text(
                'Enter values per 100 g (leave blank if unknown — shown as "-")',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 10),
              _field('Food name', _nameC, isText: true),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _field('Grams eaten', _gramsC)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('kcal / 100g', _kcalC)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _field('Carbs / 100g', _carbsC)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('Protein / 100g', _proteinC)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('Fat / 100g', _fatC)),
                ],
              ),
              const SizedBox(height: 8),
              _field('Short benefit note (optional)', _noteC, isText: true),
              const SizedBox(height: 16),
              RemahPrimaryButton(
                label: 'Save & add to Diary',
                onPressed: _saveManual,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController c, {bool isText = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: c,
        keyboardType: isText
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.bodyStrong,
        cursorColor: RemahColors.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          labelText: label,
          labelStyle: RemahTypography.caption,
        ),
      ),
    );
  }
}
