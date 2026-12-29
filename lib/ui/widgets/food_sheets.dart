import 'package:flutter/material.dart';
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
  String? _selectedPortion;

  @override
  void initState() {
    super.initState();
    final defaultPortion =
        widget.portions.isNotEmpty ? widget.portions.first : null;
    final startGrams = widget.initialGrams ?? defaultPortion?.grams ?? 100.0;
    _selectedPortion =
        widget.initialGrams == null ? defaultPortion?.label : null;
    _gramsController = TextEditingController(
      text: startGrams == startGrams.roundToDouble()
          ? startGrams.round().toString()
          : startGrams.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    _gramsController.dispose();
    super.dispose();
  }

  double get _grams =>
      double.tryParse(_gramsController.text.trim().replaceAll(',', '.')) ?? 0;

  String _fmtVal(double? per100, {String unit = ''}) {
    if (per100 == null) return '-';
    final v = per100 * _grams / 100.0;
    final text = v >= 10 ? v.round().toString() : v.toStringAsFixed(1);
    return unit.isEmpty ? text : '$text$unit';
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.food;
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
            f.name,
            style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          if (f.benefitNote != null && f.benefitNote!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(f.benefitNote!, style: RemahTypography.caption),
          ],
          const SizedBox(height: 14),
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
                    onChanged: (_) => setState(() => _selectedPortion = null),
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
          if (widget.portions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: widget.portions.map((p) {
                final active = _selectedPortion == p.label;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedPortion = p.label;
                      _gramsController.text = p.grams.round().toString();
                    });
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color:
                          active ? RemahColors.accent : RemahColors.onSurface10,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${p.label} (${p.grams.round()}g)',
                      style: RemahTypography.caption.copyWith(
                        color: active ? RemahColors.text : RemahColors.onSurface,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              RemahNutrientChip(
                label: '${_fmtVal(f.kcalPer100g)} kcal',
                highlighted: true,
              ),
              RemahNutrientChip(label: 'C ${_fmtVal(f.carbsPer100g, unit: 'g')}'),
              RemahNutrientChip(
                  label: 'P ${_fmtVal(f.proteinPer100g, unit: 'g')}'),
              RemahNutrientChip(label: 'F ${_fmtVal(f.fatPer100g, unit: 'g')}'),
            ],
          ),
          const SizedBox(height: 18),
          RemahPrimaryButton(
            label: 'Add to Diary',
            onPressed: _grams > 0
                ? () => Navigator.of(context).pop(
                      AmountSelection(
                        grams: _grams,
                        portionLabel: _selectedPortion,
                      ),
                    )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Sheet when a food isn't found locally yet: save as Pending Lookup or add manually.
Future<PendingFoodDraft?> showUnknownFoodSheet(
  BuildContext context, {
  required VertigoRepository repo,
  required String query,
  double? parsedGrams,
}) {
  return showModalBottomSheet<PendingFoodDraft>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _UnknownFoodBody(
      repo: repo,
      query: query,
      parsedGrams: parsedGrams,
    ),
  );
}

class _UnknownFoodBody extends StatefulWidget {
  const _UnknownFoodBody({
    required this.repo,
    required this.query,
    this.parsedGrams,
  });

  final VertigoRepository repo;
  final String query;
  final double? parsedGrams;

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
                '"${widget.query}" isn\'t saved on this phone yet. Online lookup & Gemini arrive in Phase 3 — for now you can enter it manually or save as Pending lookup.',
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
