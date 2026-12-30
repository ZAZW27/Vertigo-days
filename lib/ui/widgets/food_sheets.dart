import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/services/ai_provider_config.dart';
import 'package:remah/core/services/food_lookup_service.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class FoodPricingSnapshot {
  const FoodPricingSnapshot({
    required this.isBoughtByPieces,
    required this.minRp,
    required this.maxRp,
    required this.perGrams,
    required this.packPrice,
    required this.totalPieces,
    required this.piecesLeft,
    required this.gramsPerPiece,
  });

  final bool isBoughtByPieces;
  final String minRp;
  final String maxRp;
  final String perGrams;
  final String packPrice;
  final String totalPieces;
  final String piecesLeft;
  final String gramsPerPiece;
}

/// Shared form controller for manual Rupiah price range OR "Bought by pieces / pack"
/// (syncs directly with `food_prices`, `pantry_stock`, and `food_portions`).
class FoodPricingFormController {
  FoodPricingFormController({
    String initialMinRp = '',
    String initialMaxRp = '',
    String initialPerGrams = '100',
    String initialPackPriceRp = '',
    String initialTotalPieces = '10',
    String initialPiecesLeft = '10',
    String initialGramsPerPiece = '35',
    this.isBoughtByPieces = false,
  })  : minRpC = TextEditingController(text: initialMinRp),
        maxRpC = TextEditingController(text: initialMaxRp),
        perGramsC = TextEditingController(text: initialPerGrams),
        packPriceC = TextEditingController(text: initialPackPriceRp),
        totalPiecesC = TextEditingController(text: initialTotalPieces),
        piecesLeftC = TextEditingController(text: initialPiecesLeft),
        gramsPerPieceC = TextEditingController(text: initialGramsPerPiece);

  final TextEditingController minRpC;
  final TextEditingController maxRpC;
  final TextEditingController perGramsC;
  final TextEditingController packPriceC;
  final TextEditingController totalPiecesC;
  final TextEditingController piecesLeftC;
  final TextEditingController gramsPerPieceC;
  bool isBoughtByPieces;
  bool userTouched = false;
  FoodPricingSnapshot? _baseline;

  FoodPricingSnapshot takeSnapshot() => FoodPricingSnapshot(
        isBoughtByPieces: isBoughtByPieces,
        minRp: minRpC.text.trim(),
        maxRp: maxRpC.text.trim(),
        perGrams: perGramsC.text.trim(),
        packPrice: packPriceC.text.trim(),
        totalPieces: totalPiecesC.text.trim(),
        piecesLeft: piecesLeftC.text.trim(),
        gramsPerPiece: gramsPerPieceC.text.trim(),
      );

  void captureBaseline() {
    _baseline = takeSnapshot();
  }

  void restoreSnapshot(FoodPricingSnapshot snap) {
    isBoughtByPieces = snap.isBoughtByPieces;
    minRpC.text = snap.minRp;
    maxRpC.text = snap.maxRp;
    perGramsC.text = snap.perGrams;
    packPriceC.text = snap.packPrice;
    totalPiecesC.text = snap.totalPieces;
    piecesLeftC.text = snap.piecesLeft;
    gramsPerPieceC.text = snap.gramsPerPiece;
    userTouched = false;
  }

  static bool _sameNumStr(String a, String b) {
    final na = double.tryParse(a.trim().replaceAll(',', '.'));
    final nb = double.tryParse(b.trim().replaceAll(',', '.'));
    if (na == null && nb == null) return a.trim() == b.trim();
    if (na == null || nb == null) return false;
    return (na - nb).abs() < 0.05;
  }

  bool get isDirty {
    final base = _baseline;
    if (base == null) return userTouched;
    if (isBoughtByPieces != base.isBoughtByPieces) return true;
    if (isBoughtByPieces) {
      return !_sameNumStr(packPriceC.text, base.packPrice) ||
          !_sameNumStr(totalPiecesC.text, base.totalPieces) ||
          !_sameNumStr(piecesLeftC.text, base.piecesLeft) ||
          !_sameNumStr(gramsPerPieceC.text, base.gramsPerPiece);
    }
    return !_sameNumStr(minRpC.text, base.minRp) ||
        !_sameNumStr(maxRpC.text, base.maxRp) ||
        !_sameNumStr(perGramsC.text, base.perGrams);
  }

  void prefillEstimated({
    required String foodName,
    double? defaultPortionGrams,
  }) {
    final est = VertigoRepository.estimateDefaultPriceForFoodName(
      foodId: 0,
      name: foodName,
      portionGrams: defaultPortionGrams,
    );
    minRpC.text = est.priceMinRp.toString();
    maxRpC.text = est.priceMaxRp.toString();
    perGramsC.text = est.perGrams.round().toString();
    if (defaultPortionGrams != null && defaultPortionGrams > 0) {
      gramsPerPieceC.text = defaultPortionGrams.round().toString();
    }
  }

  /// Clears any old food's price / piece-pack state after a rename and prefills
  /// fresh defaults for [foodName].
  void resetForRenamedFood({
    required String foodName,
    double? defaultPortionGrams,
  }) {
    isBoughtByPieces = false;
    userTouched = false;
    packPriceC.clear();
    totalPiecesC.text = '10';
    piecesLeftC.text = '10';
    gramsPerPieceC.text =
        (defaultPortionGrams != null && defaultPortionGrams > 0)
            ? defaultPortionGrams.round().toString()
            : '35';
    prefillEstimated(
      foodName: foodName,
      defaultPortionGrams: defaultPortionGrams,
    );
  }

  Future<void> loadExisting(
    VertigoRepository repo,
    int foodId, {
    double? fallbackPieceGrams,
  }) async {
    final pantry = await repo.getPantryForFood(foodId);
    final price = await repo.getFoodPrice(foodId);
    if (pantry != null) {
      isBoughtByPieces = true;
      totalPiecesC.text = pantry.piecesTotal.round().toString();
      piecesLeftC.text = pantry.piecesLeft == pantry.piecesLeft.roundToDouble()
          ? pantry.piecesLeft.round().toString()
          : pantry.piecesLeft.toStringAsFixed(1);
      gramsPerPieceC.text = pantry.gramsPerPiece.round().toString();
      packPriceC.text = pantry.packPriceRp?.toString() ?? '';
    } else {
      isBoughtByPieces = false;
      packPriceC.clear();
      if (fallbackPieceGrams != null && fallbackPieceGrams > 0) {
        gramsPerPieceC.text = fallbackPieceGrams.round().toString();
      }
    }
    if (price != null) {
      minRpC.text = price.priceMinRp.toString();
      maxRpC.text = price.priceMaxRp.toString();
      perGramsC.text = price.perGrams.round().toString();
    }
  }

  int? _intOpt(TextEditingController c) {
    final raw = c.text.trim();
    if (raw.isEmpty) return null;
    // Handle Indonesian Rupiah thousands separators like "15.000" or "1.500.000"
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(raw)) {
      return int.tryParse(raw.replaceAll('.', ''));
    }
    final normalized = raw.replaceAll(',', '.');
    final asDouble = double.tryParse(normalized);
    if (asDouble != null && asDouble.isFinite) {
      return asDouble.round().clamp(0, 100000000);
    }
    return int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), ''));
  }

  double? _dblOpt(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  int? get parsedPackPriceRp => _intOpt(packPriceC);
  double? get parsedTotalPieces => _dblOpt(totalPiecesC);

  Future<void> persistForFood({
    required VertigoRepository repo,
    int? foodId,
    required String foodName,
  }) async {
    final validFoodId = (foodId != null && foodId > 0) ? foodId : null;
    if (isBoughtByPieces) {
      final total = (_dblOpt(totalPiecesC) ?? 10).clamp(1.0, 999.0);
      final left = (_dblOpt(piecesLeftC) ?? total).clamp(0.0, 999.0);
      final gPerPc = (_dblOpt(gramsPerPieceC) ?? 35).clamp(1.0, 2000.0);
      final packRp = _intOpt(packPriceC);

      await repo.upsertPantryStock(
        foodId: validFoodId,
        foodName: foodName,
        piecesLeft: left,
        piecesTotal: total >= left ? total : left,
        gramsPerPiece: gPerPc,
        packPriceRp: (packRp != null && packRp > 0) ? packRp : null,
      );
      if (validFoodId != null) {
        await repo.upsertDefaultPortion(
          validFoodId,
          label: '1 pcs',
          grams: gPerPc,
        );
        if (packRp != null && packRp > 0) {
          final perPcRp = (packRp / total).round().clamp(100, 999999);
          await repo.saveFoodPrice(
            FoodPriceRange(
              foodId: validFoodId,
              priceMinRp: perPcRp,
              priceMaxRp: perPcRp,
              perGrams: gPerPc,
            ),
          );
        }
      }
    } else if (validFoodId != null) {
      final mn = _intOpt(minRpC);
      if (mn != null && mn > 0) {
        final mx = _intOpt(maxRpC) ?? mn;
        final perG = (_dblOpt(perGramsC) ?? 100.0).clamp(1.0, 5000.0);
        await repo.saveFoodPrice(
          FoodPriceRange(
            foodId: validFoodId,
            priceMinRp: mn,
            priceMaxRp: mx >= mn ? mx : mn,
            perGrams: perG,
          ),
        );
      }
    }
  }

  void dispose() {
    minRpC.dispose();
    maxRpC.dispose();
    perGramsC.dispose();
    packPriceC.dispose();
    totalPiecesC.dispose();
    piecesLeftC.dispose();
    gramsPerPieceC.dispose();
  }
}

/// Reusable UI block for manual Rupiah price range OR bought-by-pieces pack tracking.
class FoodPricingSection extends StatefulWidget {
  const FoodPricingSection({
    super.key,
    required this.controller,
    this.onChanged,
    this.onGoldSurface = false,
  });

  final FoodPricingFormController controller;
  final VoidCallback? onChanged;
  final bool onGoldSurface;

  @override
  State<FoodPricingSection> createState() => _FoodPricingSectionState();
}

class _FoodPricingSectionState extends State<FoodPricingSection> {
  Widget _miniField(String label, TextEditingController c) {
    final onGold = widget.onGoldSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: onGold
            ? RemahColors.text.withValues(alpha: 0.11)
            : RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(11),
      ),
      child: TextField(
        controller: c,
        onChanged: (_) {
          widget.controller.userTouched = true;
          setState(() {});
          widget.onChanged?.call();
        },
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.bodyStrong.copyWith(
          fontSize: 13.5,
          color: onGold ? RemahColors.text : RemahColors.onSurface,
        ),
        cursorColor: onGold ? RemahColors.text : RemahColors.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          labelText: label,
          labelStyle: RemahTypography.caption.copyWith(
            fontSize: 11,
            color: onGold ? RemahColors.text64 : RemahColors.onSurface72,
          ),
        ),
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final onGold = widget.onGoldSurface;
    final bg = onGold
        ? (selected
            ? RemahColors.text
            : RemahColors.text.withValues(alpha: 0.11))
        : (selected ? RemahColors.accent : RemahColors.onSurface10);
    final fg = onGold
        ? (selected ? RemahColors.onSurface : RemahColors.text)
        : (selected ? RemahColors.text : RemahColors.onSurface);

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RemahTypography.caption.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final onGold = widget.onGoldSurface;
    final packRp = c.parsedPackPriceRp;
    final totalPcs = c.parsedTotalPieces ?? 0;
    final perPcRp = (packRp != null && packRp > 0 && totalPcs > 0)
        ? (packRp / totalPcs).round()
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Price & Piece Pack (optional · Rupiah)',
          style: RemahTypography.caption.copyWith(
            color: onGold ? RemahColors.text64 : RemahColors.onSurface72,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _modeChip(
              label: 'Price range (Rp)',
              selected: !c.isBoughtByPieces,
              onTap: () {
                setState(() {
                  c.isBoughtByPieces = false;
                  c.userTouched = true;
                });
                widget.onChanged?.call();
              },
            ),
            const SizedBox(width: 8),
            _modeChip(
              label: 'Bought by pieces / pack',
              selected: c.isBoughtByPieces,
              onTap: () {
                setState(() {
                  c.isBoughtByPieces = true;
                  c.userTouched = true;
                });
                widget.onChanged?.call();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!c.isBoughtByPieces)
          Row(
            children: [
              Expanded(child: _miniField('Min Rp', c.minRpC)),
              const SizedBox(width: 6),
              Expanded(child: _miniField('Max Rp', c.maxRpC)),
              const SizedBox(width: 6),
              Expanded(child: _miniField('Per grams (g)', c.perGramsC)),
            ],
          )
        else ...[
          Row(
            children: [
              Expanded(child: _miniField('Pack price (Rp)', c.packPriceC)),
              const SizedBox(width: 6),
              Expanded(child: _miniField('Grams / pc (g)', c.gramsPerPieceC)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _miniField('Pcs in pack', c.totalPiecesC)),
              const SizedBox(width: 6),
              Expanded(child: _miniField('Pcs left now', c.piecesLeftC)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            perPcRp != null
                ? '~Rp $perPcRp / pc · Synced to Pantry stock (Rp 0 extra cash when planning)'
                : 'Synced to Pantry stock — counts down automatically as you eat',
            style: RemahTypography.caption.copyWith(
              color: onGold ? RemahColors.text : RemahColors.accent,
              fontWeight: onGold ? FontWeight.w600 : FontWeight.w500,
              fontSize: 11,
            ),
          ),
        ],
      ],
    );
  }
}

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

class SavedMatchChoice {
  const SavedMatchChoice.food(this.food) : searchInstead = false;
  const SavedMatchChoice.searchInstead()
      : food = null,
        searchInstead = true;

  final Food? food;
  final bool searchInstead;
}

/// Shown when saved foods only partially match [query] (never auto-picked).
/// Lets the user pick one of the saved matches OR tap `Search "<query>" instead`
/// to skip saved foods and search online -> AI. Cancelling returns `null`.
Future<SavedMatchChoice?> showSavedMatchChoiceSheet(
  BuildContext context, {
  required String query,
  required List<Food> matches,
}) {
  return showModalBottomSheet<SavedMatchChoice>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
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
              'Closest saved foods',
              style:
                  RemahTypography.title.copyWith(color: RemahColors.onSurface),
            ),
            const SizedBox(height: 4),
            Text(
              'No exact saved match for "$query". Pick one below or search online instead.',
              style: RemahTypography.caption,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const ValueKey('choice_search_instead_btn'),
                onPressed: () => Navigator.of(context)
                    .pop(const SavedMatchChoice.searchInstead()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RemahColors.accent,
                  foregroundColor: RemahColors.text,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.search_rounded, size: 18),
                label: Text(
                  'Search "$query" instead',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RemahTypography.bodyStrong.copyWith(
                    color: RemahColors.text,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: matches.length,
                separatorBuilder: (_, _) =>
                    const Divider(color: RemahColors.onSurface14, height: 1),
                itemBuilder: (context, index) {
                  final food = matches[index];
                  final kcalText = food.kcalPer100g != null
                      ? '${food.kcalPer100g!.round()} kcal / 100 g'
                      : '- kcal / 100 g';
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(food.name, style: RemahTypography.bodyStrong),
                    trailing: Text(kcalText, style: RemahTypography.caption),
                    onTap: () => Navigator.of(context)
                        .pop(SavedMatchChoice.food(food)),
                  );
                },
              ),
            ),
          ],
        ),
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
  late final TextEditingController _gramsC;
  late final TextEditingController _qtyC;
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
  final FoodPricingFormController _pricingC = FoodPricingFormController();

  bool _showAdvanced = true;
  bool _syncing = false;

  double get _pieceGrams =>
      (widget.result.defaultPortionGrams != null &&
              widget.result.defaultPortionGrams! > 0)
          ? widget.result.defaultPortionGrams!
          : 100.0;

  @override
  void initState() {
    super.initState();
    final initialG =
        widget.initialGrams ?? widget.result.defaultPortionGrams ?? 100.0;
    final initialQty = initialG / _pieceGrams;
    _gramsC = TextEditingController(text: _fmtNum(initialG));
    _qtyC = TextEditingController(text: _fmtNum(initialQty));
    _pricingC.prefillEstimated(
      foodName: widget.result.name,
      defaultPortionGrams: widget.result.defaultPortionGrams,
    );
  }

  @override
  void dispose() {
    _nameC.dispose();
    _gramsC.dispose();
    _qtyC.dispose();
    _kcalC.dispose();
    _carbsC.dispose();
    _proteinC.dispose();
    _fatC.dispose();
    _noteC.dispose();
    _pricingC.dispose();
    super.dispose();
  }

  String _fmtNum(double v) =>
      (v - v.round()).abs() < 0.05 ? '${v.round()}' : v.toStringAsFixed(1);

  double? _opt(TextEditingController c) {
    final t = c.text.trim().replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
  }

  void _onQtyChanged(String text) {
    if (_syncing) return;
    final q = double.tryParse(text.trim().replaceAll(',', '.'));
    if (q == null || q <= 0) {
      setState(() {});
      return;
    }
    _syncing = true;
    _gramsC.text = _fmtNum(q * _pieceGrams);
    _syncing = false;
    setState(() {});
  }

  void _onGramsChanged(String text) {
    if (_syncing) return;
    final g = double.tryParse(text.trim().replaceAll(',', '.'));
    if (g == null || g <= 0) {
      setState(() {});
      return;
    }
    _syncing = true;
    _qtyC.text = _fmtNum(g / _pieceGrams);
    _syncing = false;
    setState(() {});
  }

  bool _confirming = false;

  Future<void> _confirm() async {
    if (_confirming) return;
    final name = _nameC.text.trim();
    if (name.isEmpty) return;
    final rawGrams = _opt(_gramsC);
    final grams = (rawGrams != null && rawGrams.isFinite && rawGrams > 0)
        ? rawGrams.clamp(0.1, 100000.0)
        : 100.0;
    final kcal100 = _opt(_kcalC);
    final carbs100 = _opt(_carbsC);
    final protein100 = _opt(_proteinC);
    final fat100 = _opt(_fatC);
    final note = _noteC.text.trim().isEmpty ? null : _noteC.text.trim();

    setState(() => _confirming = true);
    try {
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
      if (savedFoodId != null || _pricingC.isBoughtByPieces) {
        await _pricingC.persistForFood(
          repo: widget.repo,
          foodId: savedFoodId,
          foodName: name,
        );
      }

      final customPieceG = _pricingC.isBoughtByPieces
          ? double.tryParse(
              _pricingC.gramsPerPieceC.text.trim().replaceAll(',', '.'),
            )
          : null;
      final pieceGrams = (customPieceG != null && customPieceG > 0)
          ? customPieceG
          : widget.result.defaultPortionGrams;
      String? computedPortionLabel = widget.result.defaultPortionLabel;
      if (pieceGrams != null && pieceGrams > 0) {
        final pcs = grams / pieceGrams;
        if ((pcs - 1.0).abs() >= 0.05) {
          computedPortionLabel = '${_fmtNum(pcs)} pcs';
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
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController c, {
    bool isText = false,
    ValueChanged<String>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: c,
        onChanged: onChanged ?? (_) => setState(() {}),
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
    final grams = _opt(_gramsC) ?? 0;
    final f = grams / 100.0;
    final kcal100 = _opt(_kcalC);
    final carbs100 = _opt(_carbsC);
    final protein100 = _opt(_proteinC);
    final fat100 = _opt(_fatC);
    final pieceLabel = widget.result.defaultPortionLabel ?? '1 piece';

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
            Text(
              '$pieceLabel = ${_fmtNum(_pieceGrams)} g',
              style: RemahTypography.caption,
            ),
            const SizedBox(height: 10),
            _field('Food name', _nameC, isText: true),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _field(
                    'Quantity (pcs)',
                    _qtyC,
                    onChanged: _onQtyChanged,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _field(
                    'Grams eaten (g)',
                    _gramsC,
                    onChanged: _onGramsChanged,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                RemahNutrientChip(
                  label: kcal100 != null
                      ? '${(kcal100 * f).round()} kcal'
                      : '- kcal',
                  highlighted: true,
                ),
                RemahNutrientChip(
                  label: carbs100 != null
                      ? 'C ${(carbs100 * f).toStringAsFixed(1)}g'
                      : 'C -',
                ),
                RemahNutrientChip(
                  label: protein100 != null
                      ? 'P ${(protein100 * f).toStringAsFixed(1)}g'
                      : 'P -',
                ),
                RemahNutrientChip(
                  label: fat100 != null
                      ? 'F ${(fat100 * f).toStringAsFixed(1)}g'
                      : 'F -',
                ),
              ],
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => setState(() => _showAdvanced = !_showAdvanced),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showAdvanced
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: RemahColors.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _showAdvanced
                          ? 'Hide advanced options'
                          : 'Advanced options (macros / 100g & benefit note)',
                      style: RemahTypography.caption.copyWith(
                        color: RemahColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showAdvanced) ...[
              const SizedBox(height: 8),
              _field('kcal / 100g', _kcalC),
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
            ],
            const SizedBox(height: 12),
            FoodPricingSection(controller: _pricingC),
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

/// Stacked multi-food Diary Entry Editor:
/// - Edits EVERY food item in a Diary entry as a physical stack of cards.
/// - 1 food: single card, no stack. 2-4 foods: inactive cards peek behind with
///   food names (darker & narrower by depth). 5+ foods: up to 3 behind + "+N".
/// - Tap a background card or swipe horizontally to bring it smoothly to the front.
/// - Modified cards turn from green (#4B5A47) to gold (#C7A74F) with dark (#2E3A2D)
///   high-contrast chips/tabs/links/buttons, returning to green when reverted.
/// - Editable food name title (no "Edit " prefix) triggers lookup ONLY on keyboard
///   Done or leaving the field: local SQLite -> Open Food Facts -> AI.
/// - Never creates new `foods` rows until "Save changes" (atomic transaction),
///   never overwrites old saved foods on rename, ignores stale/post-close lookups,
///   and intercepts swipe-down, outside tap, and back navigation before discarding.
Future<bool?> showEditDiaryEntrySheet(
  BuildContext context, {
  required VertigoRepository repo,
  required List<EntryItem> items,
  int initialIndex = 0,
  FoodLookupService? lookupService,
  Future<AiConfig> Function()? loadAiConfig,
}) {
  if (items.isEmpty) return Future.value(false);
  final safeIndex = initialIndex.clamp(0, items.length - 1);
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (context) => _MultiFoodEditSheet(
      repo: repo,
      items: items,
      initialIndex: safeIndex,
      lookupService: lookupService,
      loadAiConfig: loadAiConfig,
    ),
  );
}

class _RenameCandidateChoice {
  const _RenameCandidateChoice.local(this.localFood)
      : remoteFood = null,
        useAiFallback = false;
  const _RenameCandidateChoice.remote(this.remoteFood)
      : localFood = null,
        useAiFallback = false;
  const _RenameCandidateChoice.aiFallback()
      : localFood = null,
        remoteFood = null,
        useAiFallback = true;

  final Food? localFood;
  final RemoteFoodResult? remoteFood;
  final bool useAiFallback;
}

class _FoodCardDraft {
  _FoodCardDraft({
    required this.originalItem,
    required VoidCallback onTitleFocusLost,
    required VoidCallback onStateChanged,
  }) : _onStateChanged = onStateChanged {
    final g = (originalItem.grams != null && originalItem.grams! > 0)
        ? originalItem.grams!
        : 100.0;
    final factor = 100.0 / g;

    // Infer initial piece weight from portionLabel if available (e.g. "10 pcs", "2 × 1 butir")
    final multMatch =
        RegExp(r'^(\d+(?:[.,]\d+)?)\s*(?:pcs|x|×)\b', caseSensitive: false)
            .firstMatch((originalItem.portionLabel ?? '').trim());
    if (multMatch != null) {
      final parsedQty =
          double.tryParse(multMatch.group(1)!.replaceAll(',', '.'));
      if (parsedQty != null && parsedQty > 0) {
        pieceGrams = g / parsedQty;
      }
    } else if (originalItem.portionLabel != null &&
        originalItem.portionLabel!.trim().isNotEmpty) {
      pieceGrams = g;
      basePortionLabel = originalItem.portionLabel!.trim();
    }

    origPieceGrams = pieceGrams;
    origBasePortionLabel = basePortionLabel;

    origName = originalItem.name;
    lastResolvedName = originalItem.name;
    origGrams = g;
    origFoodId = originalItem.foodId;
    linkedFoodId = originalItem.foodId;
    origIsAiEstimate = originalItem.isAiEstimate;
    isAiEstimate = originalItem.isAiEstimate;
    origSource = originalItem.source;
    source = originalItem.source;
    origItemStatus = originalItem.itemStatus;
    itemStatus = originalItem.itemStatus;
    origVitaminsJson = originalItem.vitaminsJson;
    vitaminsJson = originalItem.vitaminsJson;
    origMineralsJson = originalItem.mineralsJson;
    mineralsJson = originalItem.mineralsJson;

    origKcal100 = originalItem.kcal != null ? originalItem.kcal! * factor : null;
    origCarbs100 =
        originalItem.carbs != null ? originalItem.carbs! * factor : null;
    origProtein100 =
        originalItem.protein != null ? originalItem.protein! * factor : null;
    origFat100 = originalItem.fat != null ? originalItem.fat! * factor : null;
    origFiber100 =
        originalItem.fiber != null ? originalItem.fiber! * factor : null;
    origSugar100 =
        originalItem.sugar != null ? originalItem.sugar! * factor : null;
    origSodiumMg100 =
        originalItem.sodiumMg != null ? originalItem.sodiumMg! * factor : null;
    sodiumMg100 = origSodiumMg100;

    nameC = TextEditingController(text: origName);
    gramsC = TextEditingController(text: fmtNum(g));
    qtyC = TextEditingController(text: fmtNum(g / pieceGrams));
    kcalC = TextEditingController(
      text: origKcal100 != null ? origKcal100!.round().toString() : '',
    );
    carbsC = TextEditingController(
      text: origCarbs100 != null ? origCarbs100!.toStringAsFixed(1) : '',
    );
    proteinC = TextEditingController(
      text: origProtein100 != null ? origProtein100!.toStringAsFixed(1) : '',
    );
    fatC = TextEditingController(
      text: origFat100 != null ? origFat100!.toStringAsFixed(1) : '',
    );
    fiberC = TextEditingController(
      text: origFiber100 != null ? origFiber100!.toStringAsFixed(1) : '',
    );
    sugarC = TextEditingController(
      text: origSugar100 != null ? origSugar100!.toStringAsFixed(1) : '',
    );
    noteC = TextEditingController();

    pricingC.prefillEstimated(
      foodName: origName,
      defaultPortionGrams: pieceGrams,
    );
    pricingC.captureBaseline();

    nameFocus.addListener(() {
      if (!nameFocus.hasFocus) {
        onTitleFocusLost();
      }
    });
  }

  final EntryItem originalItem;
  final VoidCallback _onStateChanged;

  late final TextEditingController nameC;
  final FocusNode nameFocus = FocusNode();
  late final TextEditingController gramsC;
  late final TextEditingController qtyC;
  late final TextEditingController kcalC;
  late final TextEditingController carbsC;
  late final TextEditingController proteinC;
  late final TextEditingController fatC;
  late final TextEditingController fiberC;
  late final TextEditingController sugarC;
  late final TextEditingController noteC;
  final FoodPricingFormController pricingC = FoodPricingFormController();

  late String origName;
  late double origGrams;
  late double origPieceGrams;
  String? origBasePortionLabel;
  int? origFoodId;
  late bool origIsAiEstimate;
  String? origSource;
  late String origItemStatus;
  String? origVitaminsJson;
  String? origMineralsJson;
  double? origKcal100;
  double? origCarbs100;
  double? origProtein100;
  double? origFat100;
  double? origFiber100;
  double? origSugar100;
  double? origSodiumMg100;
  String origNote = '';

  double pieceGrams = 100.0;
  String? basePortionLabel;
  int? linkedFoodId;
  StagedNewFoodSpec? stagedNewFood;
  bool isAiEstimate = false;
  String? source;
  String itemStatus = 'ready';
  double? sodiumMg100;
  String? vitaminsJson;
  String? mineralsJson;

  late String lastResolvedName;
  bool manualNutritionConfirmedForRename = false;
  bool isLookingUp = false;
  int lookupGeneration = 0;
  String? lookupError;
  bool showAdvanced = false;
  bool updateGlobally = false;
  bool syncing = false;

  static String fmtNum(double v) =>
      (v - v.round()).abs() < 0.05 ? '${v.round()}' : v.toStringAsFixed(1);

  static double? parseOpt(TextEditingController c) {
    final t = c.text.trim().replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
  }

  static bool _sameOpt(double? a, double? b, {double tol = 0.11}) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return (a - b).abs() <= tol;
  }

  String get displayTitle {
    final t = nameC.text.trim();
    return t.isEmpty ? origName : t;
  }

  double? get currentGrams => parseOpt(gramsC);

  bool get wasRenamed =>
      displayTitle.toLowerCase() != origName.trim().toLowerCase() ||
      linkedFoodId != origFoodId ||
      stagedNewFood != null;

  bool get hasUnresolvedRename {
    final cur = nameC.text.trim();
    if (cur.isEmpty) return false;
    if (cur.toLowerCase() == lastResolvedName.trim().toLowerCase()) {
      return false;
    }
    return !manualNutritionConfirmedForRename;
  }

  bool get hasAnyNutritionValue =>
      parseOpt(kcalC) != null ||
      parseOpt(carbsC) != null ||
      parseOpt(proteinC) != null ||
      parseOpt(fatC) != null;

  String get effectiveItemStatus {
    if (origItemStatus == 'planned' && itemStatus == 'planned') {
      return 'planned';
    }
    if (origItemStatus == 'pending') {
      return hasAnyNutritionValue ? 'ready' : 'pending';
    }
    return itemStatus;
  }

  bool get isDirty {
    if (nameC.text.trim() != origName.trim()) return true;
    if (!_sameOpt(parseOpt(gramsC), origGrams, tol: 0.06)) return true;
    if (!_sameOpt(parseOpt(kcalC), origKcal100, tol: 0.6)) return true;
    if (!_sameOpt(parseOpt(carbsC), origCarbs100)) return true;
    if (!_sameOpt(parseOpt(proteinC), origProtein100)) return true;
    if (!_sameOpt(parseOpt(fatC), origFat100)) return true;
    if (!_sameOpt(parseOpt(fiberC), origFiber100)) return true;
    if (!_sameOpt(parseOpt(sugarC), origSugar100)) return true;
    if (noteC.text.trim() != origNote.trim()) return true;
    if (linkedFoodId != origFoodId || stagedNewFood != null) return true;
    if (effectiveItemStatus != origItemStatus) return true;
    if (pricingC.isDirty) return true;
    if (updateGlobally) return true;
    return false;
  }

  void onQtyChanged(String text) {
    if (syncing) return;
    final q = double.tryParse(text.trim().replaceAll(',', '.'));
    if (q == null || q <= 0) {
      _onStateChanged();
      return;
    }
    syncing = true;
    gramsC.text = fmtNum(q * pieceGrams);
    syncing = false;
    _onStateChanged();
  }

  void onGramsChanged(String text) {
    if (syncing) return;
    final g = double.tryParse(text.trim().replaceAll(',', '.'));
    if (g == null || g <= 0) {
      _onStateChanged();
      return;
    }
    syncing = true;
    qtyC.text = fmtNum(g / pieceGrams);
    syncing = false;
    _onStateChanged();
  }

  void revertToOriginal() {
    lookupGeneration++; // cancel any in-flight lookup on this card
    isLookingUp = false;
    lookupError = null;
    manualNutritionConfirmedForRename = false;
    linkedFoodId = origFoodId;
    stagedNewFood = null;
    isAiEstimate = origIsAiEstimate;
    source = origSource;
    itemStatus = origItemStatus;
    sodiumMg100 = origSodiumMg100;
    vitaminsJson = origVitaminsJson;
    mineralsJson = origMineralsJson;
    pieceGrams = origPieceGrams;
    basePortionLabel = origBasePortionLabel;
    lastResolvedName = origName;
    updateGlobally = false;

    syncing = true;
    nameC.text = origName;
    gramsC.text = fmtNum(origGrams);
    qtyC.text = fmtNum(origGrams / pieceGrams);
    kcalC.text = origKcal100 != null ? origKcal100!.round().toString() : '';
    carbsC.text =
        origCarbs100 != null ? origCarbs100!.toStringAsFixed(1) : '';
    proteinC.text =
        origProtein100 != null ? origProtein100!.toStringAsFixed(1) : '';
    fatC.text = origFat100 != null ? origFat100!.toStringAsFixed(1) : '';
    fiberC.text =
        origFiber100 != null ? origFiber100!.toStringAsFixed(1) : '';
    sugarC.text =
        origSugar100 != null ? origSugar100!.toStringAsFixed(1) : '';
    noteC.text = origNote;
    syncing = false;

    if (pricingC._baseline != null) {
      pricingC.restoreSnapshot(pricingC._baseline!);
    }
    _onStateChanged();
  }

  String? computePortionLabel(double grams) {
    final pcs = pieceGrams > 0 ? grams / pieceGrams : 1.0;
    if ((pcs - 1.0).abs() < 0.05 && basePortionLabel != null) {
      return basePortionLabel;
    }
    if (pieceGrams != 100.0 ||
        (originalItem.portionLabel ?? '').trim().isNotEmpty) {
      return '${fmtNum(pcs)} pcs';
    }
    return null;
  }

  void dispose() {
    nameFocus.dispose();
    nameC.dispose();
    gramsC.dispose();
    qtyC.dispose();
    kcalC.dispose();
    carbsC.dispose();
    proteinC.dispose();
    fatC.dispose();
    fiberC.dispose();
    sugarC.dispose();
    noteC.dispose();
    pricingC.dispose();
  }
}

class _MultiFoodEditSheet extends StatefulWidget {
  const _MultiFoodEditSheet({
    required this.repo,
    required this.items,
    required this.initialIndex,
    this.lookupService,
    this.loadAiConfig,
  });

  final VertigoRepository repo;
  final List<EntryItem> items;
  final int initialIndex;
  final FoodLookupService? lookupService;
  final Future<AiConfig> Function()? loadAiConfig;

  @override
  State<_MultiFoodEditSheet> createState() => _MultiFoodEditSheetState();
}

class _MultiFoodEditSheetState extends State<_MultiFoodEditSheet> {
  late final FoodLookupService _lookupService =
      widget.lookupService ?? FoodLookupService();
  final AiConfigStore _aiStore = AiConfigStore();

  late final List<_FoodCardDraft> _cards;
  late int _activeIndex = widget.initialIndex;
  int _slideDirection = 1;
  double _dragOffsetY = 0.0;
  bool _listExpanded = false;
  double _peekDragUp = 0.0;
  double _listHeaderDragDown = 0.0;
  bool _saving = false;
  bool _closingPromptOpen = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _cards = List.generate(widget.items.length, (i) {
      return _FoodCardDraft(
        originalItem: widget.items[i],
        onTitleFocusLost: () => _onTitleEditingFinished(i),
        onStateChanged: () {
          if (!_disposed && mounted) setState(() {});
        },
      );
    });
    _loadInitialFoodMetadata();
  }

  Future<void> _loadInitialFoodMetadata() async {
    for (final card in _cards) {
      final foodId = card.origFoodId;
      if (foodId == null) continue;
      final food = await (widget.repo.db.select(widget.repo.db.foods)
            ..where((t) => t.id.equals(foodId)))
          .getSingleOrNull();
      final portions = await widget.repo.getPortions(foodId);
      if (_disposed || !mounted) return;
      // Only hydrate initial metadata if the user hasn't already renamed/edited this card!
      if (!card.wasRenamed && !card.pricingC.userTouched) {
        await card.pricingC.loadExisting(
          widget.repo,
          foodId,
          fallbackPieceGrams:
              portions.isNotEmpty ? portions.first.grams : card.pieceGrams,
        );
        card.pricingC.captureBaseline();
      }
      if (_disposed || !mounted) return;
      if (!card.wasRenamed) {
        setState(() {
          if (food?.benefitNote != null && card.noteC.text.isEmpty) {
            card.origNote = food!.benefitNote!;
            card.noteC.text = food.benefitNote!;
          }
          if (portions.isNotEmpty && portions.first.grams > 0) {
            card.pieceGrams = portions.first.grams;
            card.origPieceGrams = portions.first.grams;
            card.basePortionLabel = portions.first.label;
            card.origBasePortionLabel = portions.first.label;
            final currentG = card.currentGrams ?? card.origGrams;
            card.syncing = true;
            card.qtyC.text = _FoodCardDraft.fmtNum(currentG / card.pieceGrams);
            card.syncing = false;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final c in _cards) {
      c.lookupGeneration++;
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasAnyUnsavedChanges =>
      _cards.any((c) => c.isDirty || c.hasUnresolvedRename);

  bool _isStale(_FoodCardDraft card, int gen) =>
      _disposed || !mounted || card.lookupGeneration != gen;

  Future<AiConfig> _getAiConfig() =>
      widget.loadAiConfig != null ? widget.loadAiConfig!() : _aiStore.load();

  void _bringCardToFront(int nextIndex) {
    if (nextIndex < 0 ||
        nextIndex >= _cards.length ||
        nextIndex == _activeIndex) {
      return;
    }
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      _slideDirection = nextIndex > _activeIndex ? 1 : -1;
      _activeIndex = nextIndex;
    });
  }

  void _cycleCard(int delta) {
    if (_cards.length <= 1) return;
    final next = (_activeIndex + delta + _cards.length) % _cards.length;
    _bringCardToFront(next);
  }

  void _expandFoodList() {
    if (_cards.length <= 1 || _listExpanded) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      _listExpanded = true;
      _peekDragUp = 0.0;
      _listHeaderDragDown = 0.0;
    });
  }

  void _collapseFoodList() {
    if (!_listExpanded) return;
    setState(() {
      _listExpanded = false;
      _listHeaderDragDown = 0.0;
    });
  }

  Future<void> _attemptClose() async {
    if (_closingPromptOpen || _disposed || !mounted) return;
    FocusScope.of(context).unfocus();

    if (!_hasAnyUnsavedChanges) {
      Navigator.of(context).pop(false);
      return;
    }

    _closingPromptOpen = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RemahColors.surface,
        title: Text(
          'Discard unsaved changes?',
          style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
        ),
        content: const Text(
          'You have edited items in this entry that have not been saved yet.',
          style: RemahTypography.label,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing', style: RemahTypography.label),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Discard',
              style: RemahTypography.bodyStrong.copyWith(
                color: RemahColors.accent,
              ),
            ),
          ),
        ],
      ),
    );
    _closingPromptOpen = false;

    if (discard == true && !_disposed && mounted) {
      _disposed = true;
      for (final c in _cards) {
        c.lookupGeneration++;
      }
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _onTitleEditingFinished(int cardIndex) async {
    if (_disposed || !mounted) return;
    final card = _cards[cardIndex];
    final typed = card.nameC.text.trim();
    if (typed.isEmpty) {
      setState(() {
        card.nameC.text = card.lastResolvedName;
        card.lookupError = null;
      });
      return;
    }
    if (typed.toLowerCase() == card.lastResolvedName.trim().toLowerCase()) {
      if (card.lookupError != null) {
        setState(() => card.lookupError = null);
      }
      return;
    }
    await _performRenameLookup(cardIndex, typed);
  }

  Future<void> _performRenameLookup(int cardIndex, String rawQuery) async {
    if (_disposed || !mounted) return;
    final card = _cards[cardIndex];
    final query = rawQuery.trim();
    if (query.isEmpty) return;

    final gen = ++card.lookupGeneration;
    setState(() {
      card.isLookingUp = true;
      card.lookupError = null;
      card.manualNutritionConfirmedForRename = false;
    });

    try {
      // 1. Saved local foods first (vague variants + FTS5 prefix matches)
      final variants = await widget.repo.findVariantsForVagueQuery(query);
      if (_isStale(card, gen)) return;
      final ftsMatches = await widget.repo.searchFoods(query, limit: 6);
      if (_isStale(card, gen)) return;

      final localMap = <int, Food>{
        for (final v in variants) v.id: v,
        for (final m in ftsMatches) m.id: m,
      };
      final localCandidates = localMap.values.toList();

      if (localCandidates.isNotEmpty) {
        final exactLocal = localCandidates
            .where((f) => f.name.trim().toLowerCase() == query.toLowerCase())
            .firstOrNull;
        if (exactLocal != null && variants.length <= 1) {
          await _applyLocalFoodToCard(card, exactLocal, gen);
          return;
        }
        if (localCandidates.length == 1 &&
            variants.isEmpty &&
            FoodLookupService.matchesProductName(
                query, localCandidates.first.name)) {
          await _applyLocalFoodToCard(card, localCandidates.first, gen);
          return;
        }

        // Multiple local matches -> let user pick (or choose online/AI fallback)
        if (_isStale(card, gen)) return;
        final choice = await _showRenameCandidatePicker(
          query: query,
          localCandidates: localCandidates,
          remoteCandidates: const [],
          offerOnlineFallback: true,
        );
        if (_isStale(card, gen)) return;
        if (choice == null) {
          setState(() {
            card.isLookingUp = false;
            card.lookupError =
                'Selection cancelled — still using "${card.lastResolvedName}" nutrition.';
          });
          return;
        }
        if (choice.localFood != null) {
          await _applyLocalFoodToCard(card, choice.localFood!, gen);
          return;
        }
        // Otherwise user chose "Search online / AI" -> fall through to Step 2
      }

      // 2. Online Open Food Facts
      final offCandidates =
          await _lookupService.searchOpenFoodFactsCandidates(query);
      if (_isStale(card, gen)) return;

      if (offCandidates.isNotEmpty) {
        final exactOff = offCandidates
            .where((c) => FoodLookupService.isExactProductMatch(query, c.name))
            .firstOrNull;
        if (exactOff != null && offCandidates.length == 1) {
          _applyRemoteFoodToCard(card, exactOff, gen);
          return;
        }

        final choice = await _showRenameCandidatePicker(
          query: query,
          localCandidates: const [],
          remoteCandidates: offCandidates,
          offerOnlineFallback: true,
        );
        if (_isStale(card, gen)) return;
        if (choice == null) {
          setState(() {
            card.isLookingUp = false;
            card.lookupError =
                'Selection cancelled — still using "${card.lastResolvedName}" nutrition.';
          });
          return;
        }
        if (choice.remoteFood != null) {
          _applyRemoteFoodToCard(card, choice.remoteFood!, gen);
          return;
        }
        // Otherwise user chose AI estimate -> fall through to Step 3
      }

      // 3. AI fallback
      final aiConfig = await _getAiConfig();
      if (_isStale(card, gen)) return;
      if (!aiConfig.hasKey) {
        throw const FoodLookupException(
          LookupFailureKind.missingApiKey,
          'Not found locally or online, and no AI API key is set in Settings.',
        );
      }

      var remote = await _lookupService.lookupWithAi(
        query: query,
        config: aiConfig,
        isCancelled: () => _isStale(card, gen),
      );
      if (_isStale(card, gen)) return;

      if (remote.didYouMean.isNotEmpty && mounted) {
        final chosenSpelling = await showTypoConfirmationSheet(
          context,
          typedQuery: query,
          suggestions: remote.didYouMean,
        );
        if (_isStale(card, gen)) return;
        if (chosenSpelling != null &&
            chosenSpelling.toLowerCase() != remote.name.toLowerCase()) {
          remote = RemoteFoodResult(
            name: chosenSpelling,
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

      _applyRemoteFoodToCard(card, remote, gen);
    } on FoodLookupException catch (e) {
      if (_isStale(card, gen)) return;
      setState(() {
        card.isLookingUp = false;
        card.lookupError = e.message;
      });
    } catch (e) {
      if (_isStale(card, gen)) return;
      setState(() {
        card.isLookingUp = false;
        card.lookupError = 'Lookup failed: $e';
      });
    }
  }

  Future<void> _applyLocalFoodToCard(
    _FoodCardDraft card,
    Food food,
    int gen,
  ) async {
    final portions = await widget.repo.getPortions(food.id);
    if (_isStale(card, gen)) return;

    final keepGrams = card.currentGrams ?? card.origGrams;
    final newPieceG = (portions.isNotEmpty && portions.first.grams > 0)
        ? portions.first.grams
        : 100.0;
    final newBaseLabel = portions.isNotEmpty ? portions.first.label : null;

    // Reset old food's price completely, then load the new local food's price/pantry
    card.pricingC.resetForRenamedFood(
      foodName: food.name,
      defaultPortionGrams: newPieceG,
    );
    await card.pricingC.loadExisting(
      widget.repo,
      food.id,
      fallbackPieceGrams: newPieceG,
    );
    if (_isStale(card, gen)) return;

    setState(() {
      card.isLookingUp = false;
      card.lookupError = null;
      card.manualNutritionConfirmedForRename = false;
      card.linkedFoodId = food.id;
      card.stagedNewFood = null; // already exists in local DB
      card.isAiEstimate = food.isAiEstimate;
      card.source = food.source;
      card.sodiumMg100 = food.sodiumMgPer100g;
      card.vitaminsJson = food.vitaminsJson;
      card.mineralsJson = food.mineralsJson;
      card.pieceGrams = newPieceG;
      card.basePortionLabel = newBaseLabel;
      card.lastResolvedName = food.name;
      card.updateGlobally = false;
      if (card.itemStatus == 'pending' && food.kcalPer100g != null) {
        card.itemStatus = 'ready';
      }

      card.syncing = true;
      card.nameC.text = food.name;
      card.gramsC.text = _FoodCardDraft.fmtNum(keepGrams);
      card.qtyC.text = _FoodCardDraft.fmtNum(keepGrams / newPieceG);
      card.kcalC.text =
          food.kcalPer100g != null ? food.kcalPer100g!.round().toString() : '';
      card.carbsC.text = food.carbsPer100g != null
          ? food.carbsPer100g!.toStringAsFixed(1)
          : '';
      card.proteinC.text = food.proteinPer100g != null
          ? food.proteinPer100g!.toStringAsFixed(1)
          : '';
      card.fatC.text =
          food.fatPer100g != null ? food.fatPer100g!.toStringAsFixed(1) : '';
      card.fiberC.text = food.fiberPer100g != null
          ? food.fiberPer100g!.toStringAsFixed(1)
          : '';
      card.sugarC.text = food.sugarPer100g != null
          ? food.sugarPer100g!.toStringAsFixed(1)
          : '';
      card.noteC.text = food.benefitNote ?? '';
      card.syncing = false;
    });
  }

  void _applyRemoteFoodToCard(
    _FoodCardDraft card,
    RemoteFoodResult remote,
    int gen,
  ) {
    if (_isStale(card, gen)) return;

    final keepGrams = card.currentGrams ?? card.origGrams;
    final newPieceG =
        (remote.defaultPortionGrams != null && remote.defaultPortionGrams! > 0)
            ? remote.defaultPortionGrams!
            : 100.0;

    // Do NOT carry old food's price over — prefill fresh estimate for the renamed food
    card.pricingC.resetForRenamedFood(
      foodName: remote.name,
      defaultPortionGrams: newPieceG,
    );

    setState(() {
      card.isLookingUp = false;
      card.lookupError = null;
      card.manualNutritionConfirmedForRename = false;
      card.linkedFoodId = null;
      // Stage in memory ONLY — created in SQLite strictly when pressing Save!
      card.stagedNewFood = StagedNewFoodSpec(
        name: remote.name,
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
        source: remote.source,
        sourceId: remote.sourceId,
        isAiEstimate: remote.isAiEstimate,
        defaultPortionLabel: remote.defaultPortionLabel,
        defaultPortionGrams: remote.defaultPortionGrams,
      );
      card.isAiEstimate = remote.isAiEstimate;
      card.source = remote.source;
      card.sodiumMg100 = remote.sodiumMgPer100g;
      card.vitaminsJson = remote.vitaminsJson;
      card.mineralsJson = remote.mineralsJson;
      card.pieceGrams = newPieceG;
      card.basePortionLabel = remote.defaultPortionLabel;
      card.lastResolvedName = remote.name;
      card.updateGlobally = false;
      if (card.itemStatus == 'pending' && remote.kcalPer100g != null) {
        card.itemStatus = 'ready';
      }

      card.syncing = true;
      card.nameC.text = remote.name;
      card.gramsC.text = _FoodCardDraft.fmtNum(keepGrams);
      card.qtyC.text = _FoodCardDraft.fmtNum(keepGrams / newPieceG);
      card.kcalC.text = remote.kcalPer100g != null
          ? remote.kcalPer100g!.round().toString()
          : '';
      card.carbsC.text = remote.carbsPer100g != null
          ? remote.carbsPer100g!.toStringAsFixed(1)
          : '';
      card.proteinC.text = remote.proteinPer100g != null
          ? remote.proteinPer100g!.toStringAsFixed(1)
          : '';
      card.fatC.text = remote.fatPer100g != null
          ? remote.fatPer100g!.toStringAsFixed(1)
          : '';
      card.fiberC.text = remote.fiberPer100g != null
          ? remote.fiberPer100g!.toStringAsFixed(1)
          : '';
      card.sugarC.text = remote.sugarPer100g != null
          ? remote.sugarPer100g!.toStringAsFixed(1)
          : '';
      card.noteC.text = remote.benefitNote ?? '';
      card.syncing = false;
    });
  }

  Future<_RenameCandidateChoice?> _showRenameCandidatePicker({
    required String query,
    required List<Food> localCandidates,
    required List<RemoteFoodResult> remoteCandidates,
    required bool offerOnlineFallback,
  }) {
    return showModalBottomSheet<_RenameCandidateChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RemahColors.surface,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Matches for "$query"',
                style:
                    RemahTypography.title.copyWith(color: RemahColors.onSurface),
              ),
              const SizedBox(height: 4),
              const Text(
                'Pick the food to apply its nutrition to your current grams.',
                style: RemahTypography.caption,
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in localCandidates)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(f.name, style: RemahTypography.bodyStrong),
                        subtitle: Text(
                          '${f.kcalPer100g != null ? "${f.kcalPer100g!.round()} kcal / 100 g" : "- kcal / 100 g"} · Saved',
                          style: RemahTypography.caption,
                        ),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: RemahColors.onSurface72,
                        ),
                        onTap: () => Navigator.of(ctx)
                            .pop(_RenameCandidateChoice.local(f)),
                      ),
                    for (final r in remoteCandidates)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(r.name, style: RemahTypography.bodyStrong),
                        subtitle: Text(
                          '${r.kcalPer100g != null ? "${r.kcalPer100g!.round()} kcal / 100 g" : "- kcal / 100 g"} · Open Food Facts',
                          style: RemahTypography.caption,
                        ),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: RemahColors.onSurface72,
                        ),
                        onTap: () => Navigator.of(ctx)
                            .pop(_RenameCandidateChoice.remote(r)),
                      ),
                  ],
                ),
              ),
              if (offerOnlineFallback) ...[
                const SizedBox(height: 10),
                RemahSecondaryButton(
                  label: localCandidates.isNotEmpty
                      ? 'Search online / AI for "$query"'
                      : 'Estimate generic "$query" with AI',
                  onPressed: () => Navigator.of(ctx)
                      .pop(const _RenameCandidateChoice.aiFallback()),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedFoodList(double maxListHeight) {
    return Container(
      key: const ValueKey('expanded_food_list_sheet'),
      constraints: BoxConstraints(maxHeight: maxListHeight),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              key: const ValueKey('expanded_food_list_header'),
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => _listHeaderDragDown = 0.0,
              onVerticalDragUpdate: (d) {
                _listHeaderDragDown += d.delta.dy;
              },
              onVerticalDragEnd: (d) {
                final vy = d.primaryVelocity ?? 0.0;
                final shouldCollapse = _listHeaderDragDown > 30.0 || vy > 300.0;
                _listHeaderDragDown = 0.0;
                if (shouldCollapse) {
                  _collapseFoodList();
                }
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: RemahColors.onSurface40,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            S.allFoodsCount(_cards.length),
                            style: RemahTypography.bodyStrong.copyWith(
                              color: RemahColors.onSurface,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: _collapseFoodList,
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 22,
                              color: RemahColors.onSurface72,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const Divider(color: RemahColors.onSurface14, height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                itemCount: _cards.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final c = _cards[idx];
                  final isEdited = c.isDirty;
                  final isActive = idx == _activeIndex;
                  final rowBg = isEdited
                      ? RemahColors.accent
                      : (isActive
                          ? RemahColors.onSurface14
                          : RemahColors.onSurface10);
                  final titleColor =
                      isEdited ? RemahColors.text : RemahColors.onSurface;
                  final spinnerColor =
                      isEdited ? RemahColors.text : RemahColors.accent;
                  return GestureDetector(
                    key: ValueKey('expanded_food_row_${c.originalItem.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      _bringCardToFront(idx);
                      _collapseFoodList();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: rowBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              c.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: RemahTypography.bodyStrong.copyWith(
                                color: titleColor,
                                fontWeight: isEdited || isActive
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (c.isLookingUp) ...[
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: spinnerColor,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveAll() async {
    if (_saving || _disposed || !mounted) return;
    FocusScope.of(context).unfocus();

    // 1. If any card has a newly typed title that hasn't run its lookup yet
    //    (e.g. user typed a new name and tapped Save directly), run it now.
    for (var i = 0; i < _cards.length; i++) {
      final c = _cards[i];
      if (!c.isLookingUp &&
          c.lookupError == null &&
          c.hasUnresolvedRename) {
        await _performRenameLookup(i, c.nameC.text.trim());
        if (_disposed || !mounted) return;
      }
    }

    if (_cards.any((c) => c.isLookingUp)) return;

    // 2. Never silently save a new name with the old food's nutrition!
    final unresolvedIdx =
        _cards.indexWhere((c) => c.hasUnresolvedRename);
    if (unresolvedIdx != -1) {
      _bringCardToFront(unresolvedIdx);
      final problemCard = _cards[unresolvedIdx];
      final newTitle = problemCard.displayTitle;
      final oldTitle = problemCard.lastResolvedName;
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: RemahColors.surface,
          title: Text(
            'Nutrition not updated for "$newTitle"',
            style:
                RemahTypography.title.copyWith(color: RemahColors.onSurface),
          ),
          content: Text(
            'The lookup for "$newTitle" did not complete, so its calories and macros still belong to "$oldTitle". What would you like to do?',
            style: RemahTypography.label,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('revert'),
              child: Text(
                'Revert to "$oldTitle"',
                style: RemahTypography.label,
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('retry'),
              child: Text(
                'Retry lookup',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.accent,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('confirm_keep'),
              child: const Text(
                'Save with current numbers',
                style: RemahTypography.label,
              ),
            ),
          ],
        ),
      );
      if (_disposed || !mounted || action == null) return;
      if (action == 'revert') {
        setState(() {
          problemCard.nameC.text = problemCard.lastResolvedName;
          problemCard.lookupError = null;
        });
        return;
      }
      if (action == 'retry') {
        await _performRenameLookup(unresolvedIdx, newTitle);
        return;
      }
      if (action == 'confirm_keep') {
        setState(() {
          problemCard.manualNutritionConfirmedForRename = true;
          // Detach from old foodId so renaming never overwrites the old saved food!
          problemCard.linkedFoodId = null;
          problemCard.updateGlobally = false;
          problemCard.lookupError = null;
        });
      }
    }

    setState(() => _saving = true);
    try {
      final commits = <DiaryItemEditCommit>[];
      for (final c in _cards) {
        final grams = (c.currentGrams ?? c.origGrams).clamp(0.5, 50000.0);
        commits.add(
          DiaryItemEditCommit(
            originalItem: c.originalItem,
            name: c.displayTitle,
            grams: grams,
            portionLabel: c.computePortionLabel(grams),
            linkedFoodId: c.wasRenamed && c.stagedNewFood == null &&
                    c.linkedFoodId == c.origFoodId
                ? null // safety: never stay linked to old foodId after a manual rename
                : c.linkedFoodId,
            stagedNewFood: c.stagedNewFood,
            kcalPer100g: _FoodCardDraft.parseOpt(c.kcalC),
            carbsPer100g: _FoodCardDraft.parseOpt(c.carbsC),
            proteinPer100g: _FoodCardDraft.parseOpt(c.proteinC),
            fatPer100g: _FoodCardDraft.parseOpt(c.fatC),
            fiberPer100g: _FoodCardDraft.parseOpt(c.fiberC),
            sugarPer100g: _FoodCardDraft.parseOpt(c.sugarC),
            sodiumMgPer100g: c.sodiumMg100,
            vitaminsJson: c.vitaminsJson,
            mineralsJson: c.mineralsJson,
            benefitNote:
                c.noteC.text.trim().isEmpty ? null : c.noteC.text.trim(),
            source: c.source,
            isAiEstimate: c.isAiEstimate,
            itemStatus: c.effectiveItemStatus,
            wasRenamed: c.wasRenamed,
            updateSavedFoodGlobally: !c.wasRenamed && c.updateGlobally,
          ),
        );
      }

      await widget.repo.saveEditedDiaryEntryBatch(
        commits,
        onPersistPricing: (index, finalFoodId, finalName) async {
          final c = _cards[index];
          if (c.pricingC.isDirty ||
              c.pricingC.isBoughtByPieces ||
              c.stagedNewFood != null) {
            if (finalFoodId != null || c.pricingC.isBoughtByPieces) {
              await c.pricingC.persistForFood(
                repo: widget.repo,
                foodId: finalFoodId,
                foodName: finalName,
              );
            }
          }
        },
      );

      if (_disposed || !mounted) return;
      _disposed = true;
      Navigator.of(context).pop(true);
    } finally {
      if (!_disposed && mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _cardField({
    required String label,
    required TextEditingController controller,
    required bool onGold,
    bool isText = false,
    ValueChanged<String>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: onGold
            ? RemahColors.text.withValues(alpha: 0.11)
            : RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged ?? (_) => setState(() {}),
        keyboardType: isText
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.bodyStrong.copyWith(
          color: onGold ? RemahColors.text : RemahColors.onSurface,
        ),
        cursorColor: onGold ? RemahColors.text : RemahColors.accent,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          labelText: label,
          labelStyle: RemahTypography.caption.copyWith(
            color: onGold ? RemahColors.text64 : RemahColors.onSurface72,
          ),
        ),
      ),
    );
  }

  Widget _buildActiveCardBody(_FoodCardDraft card, {required bool onGold}) {
    final grams = card.currentGrams ?? 0;
    final f = grams / 100.0;
    final isPending = card.effectiveItemStatus == 'pending';
    final kcal100 = _FoodCardDraft.parseOpt(card.kcalC);
    final carbs100 = _FoodCardDraft.parseOpt(card.carbsC);
    final protein100 = _FoodCardDraft.parseOpt(card.proteinC);
    final fat100 = _FoodCardDraft.parseOpt(card.fatC);

    final fgPrimary = onGold ? RemahColors.text : RemahColors.onSurface;
    final fgMuted = onGold ? RemahColors.text64 : RemahColors.onSurface72;
    final linkColor = onGold ? RemahColors.text : RemahColors.accent;

    return Column(
      key: ValueKey('active_food_card_${card.originalItem.id}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Editable Food Name Title (no "Edit " prefix!) + per-card loading / badges
        Row(
          children: [
            Expanded(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: onGold
                      ? RemahColors.text.withValues(alpha: 0.09)
                      : RemahColors.onSurface10,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: ValueKey(
                            'food_title_input_${card.originalItem.id}'),
                        controller: card.nameC,
                        focusNode: card.nameFocus,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) =>
                            _onTitleEditingFinished(_activeIndex),
                        style: RemahTypography.title.copyWith(
                          color: fgPrimary,
                          fontSize: 17.5,
                        ),
                        cursorColor:
                            onGold ? RemahColors.text : RemahColors.accent,
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Food name',
                          hintStyle: RemahTypography.title.copyWith(
                            color: fgMuted,
                            fontSize: 17.5,
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 5),
                        ),
                      ),
                    ),
                    if (card.isLookingUp)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color:
                                onGold ? RemahColors.text : RemahColors.accent,
                          ),
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: () => _performRenameLookup(
                            _activeIndex, card.nameC.text.trim()),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.manage_search_rounded,
                            size: 19,
                            color: fgMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (card.isDirty) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: card.revertToOriginal,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: RemahColors.onSurface14,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Reset',
                    style: RemahTypography.caption.copyWith(
                      color: RemahColors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: Text(
                '${card.basePortionLabel ?? '1 piece'} = ${_FoodCardDraft.fmtNum(card.pieceGrams)} g'
                '${_cards.length > 1 ? ' · Item ${_activeIndex + 1} of ${_cards.length}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RemahTypography.caption.copyWith(color: fgMuted),
              ),
            ),
            if (isPending)
              RemahNutrientChip(
                label: 'Pending lookup',
                highlighted: true,
                onGoldSurface: onGold,
              )
            else if (card.isAiEstimate)
              RemahNutrientChip(
                label: 'AI estimate',
                highlighted: true,
                onGoldSurface: onGold,
              ),
          ],
        ),

        // Inline lookup failure / offline notice with Retry & Revert
        if (card.lookupError != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: onGold
                  ? RemahColors.text.withValues(alpha: 0.13)
                  : RemahColors.onSurface14,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${card.lookupError!} Keeping "${card.lastResolvedName}" nutrition for now.',
                  style: RemahTypography.caption.copyWith(color: fgPrimary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    GestureDetector(
                      onTap: () => _performRenameLookup(
                          _activeIndex, card.nameC.text.trim()),
                      child: Text(
                        'Retry',
                        style: RemahTypography.caption.copyWith(
                          color: linkColor,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() {
                        card.nameC.text = card.lastResolvedName;
                        card.lookupError = null;
                      }),
                      child: Text(
                        'Revert name',
                        style: RemahTypography.caption.copyWith(
                          color: fgMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() {
                        card.showAdvanced = true;
                        card.manualNutritionConfirmedForRename = true;
                        card.linkedFoodId = null;
                        card.updateGlobally = false;
                        card.lookupError = null;
                      }),
                      child: Text(
                        'Edit macros manually',
                        style: RemahTypography.caption.copyWith(
                          color: fgMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _cardField(
                label: 'Quantity (pcs)',
                controller: card.qtyC,
                onGold: onGold,
                onChanged: card.onQtyChanged,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _cardField(
                label: 'Grams eaten (g)',
                controller: card.gramsC,
                onGold: onGold,
                onChanged: card.onGramsChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            RemahNutrientChip(
              label: !isPending && kcal100 != null
                  ? '${(kcal100 * f).round()} kcal'
                  : '- kcal',
              highlighted: true,
              onGoldSurface: onGold,
            ),
            RemahNutrientChip(
              label: !isPending && carbs100 != null
                  ? 'C ${(carbs100 * f).toStringAsFixed(1)}g'
                  : 'C -',
              onGoldSurface: onGold,
            ),
            RemahNutrientChip(
              label: !isPending && protein100 != null
                  ? 'P ${(protein100 * f).toStringAsFixed(1)}g'
                  : 'P -',
              onGoldSurface: onGold,
            ),
            RemahNutrientChip(
              label: !isPending && fat100 != null
                  ? 'F ${(fat100 * f).toStringAsFixed(1)}g'
                  : 'F -',
              onGoldSurface: onGold,
            ),
          ],
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => setState(() => card.showAdvanced = !card.showAdvanced),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  card.showAdvanced
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: linkColor,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    card.showAdvanced
                        ? 'Hide advanced options'
                        : 'Advanced options (macros / 100g & price)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RemahTypography.caption.copyWith(
                      color: linkColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (card.showAdvanced) ...[
          const SizedBox(height: 8),
          _cardField(
            label: 'kcal / 100g',
            controller: card.kcalC,
            onGold: onGold,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _cardField(
                  label: 'Carbs / 100g',
                  controller: card.carbsC,
                  onGold: onGold,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _cardField(
                  label: 'Protein / 100g',
                  controller: card.proteinC,
                  onGold: onGold,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _cardField(
                  label: 'Fat / 100g',
                  controller: card.fatC,
                  onGold: onGold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _cardField(
                  label: 'Fiber / 100g',
                  controller: card.fiberC,
                  onGold: onGold,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _cardField(
                  label: 'Sugar / 100g',
                  controller: card.sugarC,
                  onGold: onGold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _cardField(
            label: 'Benefit note',
            controller: card.noteC,
            onGold: onGold,
            isText: true,
          ),
          // Only offer "Also update saved food library" when NOT renamed!
          if (!card.wasRenamed && card.linkedFoodId != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Checkbox(
                  value: card.updateGlobally,
                  activeColor: onGold ? RemahColors.text : RemahColors.accent,
                  checkColor:
                      onGold ? RemahColors.onSurface : RemahColors.text,
                  side: BorderSide(color: fgMuted),
                  onChanged: (v) =>
                      setState(() => card.updateGlobally = v ?? false),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(
                        () => card.updateGlobally = !card.updateGlobally),
                    child: Text(
                      'Also update saved food library (for future logs)',
                      style: RemahTypography.caption.copyWith(
                        color: fgPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          FoodPricingSection(
            controller: card.pricingC,
            onGoldSurface: onGold,
            onChanged: () => setState(() {}),
          ),
        ] else if (card.linkedFoodId != null ||
            card.stagedNewFood != null ||
            card.pricingC.isBoughtByPieces) ...[
          const SizedBox(height: 8),
          FoodPricingSection(
            controller: card.pricingC,
            onGoldSurface: onGold,
            onChanged: () => setState(() {}),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final kbHeight = media.viewInsets.bottom;
    final keyboardOpen = kbHeight > 40;
    final maxTotalHeight = (media.size.height - kbHeight - 24).clamp(
      240.0,
      media.size.height * 0.90,
    );

    final totalCards = _cards.length;
    final activeCard = _cards[_activeIndex];
    final activeEdited = activeCard.isDirty;

    // Up to 3 inactive cards peek tightly behind above the front card (full width).
    final otherIndices = <int>[
      for (int step = 1; step < totalCards; step++)
        (_activeIndex + step) % totalCards,
    ];
    final visibleBehind = otherIndices.take(3).toList();
    final extraHiddenCount =
        (totalCards - 1 - visibleBehind.length).clamp(0, 999);
    // Tight deck spacing: just enough height to read each food name, zero gaps.
    final peekStep = keyboardOpen ? 24.0 : 30.0;
    final stackHeaderReserve = visibleBehind.length * peekStep;

    final stripBg = activeEdited ? RemahColors.accent : RemahColors.surface;
    final stripIconColor =
        activeEdited ? RemahColors.text : RemahColors.onSurface72;
    final handleColor = activeEdited
        ? RemahColors.text.withValues(alpha: 0.72)
        : RemahColors.onSurface40;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_listExpanded) {
            _collapseFoodList();
          } else {
            _attemptClose();
          }
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: kbHeight),
        child: SizedBox.expand(
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              // 1. Custom barrier catching taps outside the sheet before discarding
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('edit_sheet_outside_barrier'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _attemptClose,
                  child: const SizedBox.expand(),
                ),
              ),

              // 2. Expanded full food list OR tight full-width card deck + front active card
              if (_listExpanded)
                _buildExpandedFoodList(
                  (media.size.height * 0.60).clamp(200.0, maxTotalHeight),
                )
              else
                Transform.translate(
                offset: Offset(0, _dragOffsetY),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxTotalHeight),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Tucked background cards (deepest -> shallowest), full width, no side insets
                      for (int d = visibleBehind.length; d >= 1; d--)
                        Builder(
                          builder: (context) {
                            final cardIdx = visibleBehind[d - 1];
                            final bgCard = _cards[cardIdx];
                            final isDeepest = d == visibleBehind.length;
                            // Show depth with color only: deeper cards are progressively darker.
                            // Edited tucked cards turn gold, slightly darker the deeper they are.
                            final shadedCol = bgCard.isDirty
                                ? Color.lerp(
                                    RemahColors.accent,
                                    const Color(0xFF6B551F),
                                    (d * 0.14).clamp(0.0, 0.45),
                                  )!
                                : Color.lerp(
                                    RemahColors.surface,
                                    const Color(0xFF161D15),
                                    (d * 0.22).clamp(0.0, 0.68),
                                  )!;
                            final fgCol = bgCard.isDirty
                                ? RemahColors.text
                                : RemahColors.onSurface;
                            final topPos =
                                (visibleBehind.length - d) * peekStep;

                            return Positioned(
                              top: topPos,
                              left: 0,
                              right: 0,
                              // Overlap 22.5px beneath the next card's 22px rounded top corners so zero gaps exist,
                              // while keeping center < peekStep so taps hit the visible peek strip cleanly.
                              height: peekStep + 22.5,
                              child: GestureDetector(
                                key: ValueKey(
                                    'stacked_bg_card_${bgCard.originalItem.id}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _bringCardToFront(cardIdx),
                                onVerticalDragStart: (_) => _peekDragUp = 0.0,
                                onVerticalDragUpdate: (d) {
                                  _peekDragUp += -d.delta.dy;
                                },
                                onVerticalDragEnd: (d) {
                                  final vy = d.primaryVelocity ?? 0.0;
                                  final shouldExpand =
                                      _peekDragUp > 30.0 || vy < -300.0;
                                  _peekDragUp = 0.0;
                                  if (shouldExpand) {
                                    _expandFoodList();
                                  }
                                },
                                onHorizontalDragEnd: (details) {
                                  final vx =
                                      details.primaryVelocity ?? 0.0;
                                  if (vx.abs() > 180) {
                                    _cycleCard(vx < 0 ? 1 : -1);
                                  }
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  decoration: BoxDecoration(
                                    color: shadedCol,
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(22),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.20),
                                        blurRadius: 4,
                                        offset: const Offset(0, -1),
                                      ),
                                    ],
                                    border: Border.all(
                                      color: bgCard.isDirty
                                          ? RemahColors.text
                                              .withValues(alpha: 0.20)
                                          : Colors.white
                                              .withValues(alpha: 0.09),
                                      width: 0.75,
                                    ),
                                  ),
                                  alignment: Alignment.topCenter,
                                  child: SizedBox(
                                    height: peekStep,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              bgCard.displayTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: RemahTypography.bodyStrong
                                                  .copyWith(
                                                fontSize: 12.8,
                                                fontWeight: bgCard.isDirty
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                                color: bgCard.isDirty
                                                    ? RemahColors.text
                                                    : fgCol.withValues(
                                                        alpha: 0.93),
                                              ),
                                            ),
                                          ),
                                          if (bgCard.isLookingUp) ...[
                                            const SizedBox(width: 6),
                                            SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1.8,
                                                color: fgCol,
                                              ),
                                            ),
                                          ],
                                          if (isDeepest &&
                                              extraHiddenCount > 0) ...[
                                            const SizedBox(width: 6),
                                            GestureDetector(
                                              key: const ValueKey(
                                                  'stacked_plus_more_badge'),
                                              onTap: _expandFoodList,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: bgCard.isDirty
                                                      ? RemahColors.text
                                                      : RemahColors.accent,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  '+$extraHiddenCount',
                                                  style: RemahTypography.caption
                                                      .copyWith(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: bgCard.isDirty
                                                        ? RemahColors.onSurface
                                                        : RemahColors.text,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),

                      // Front Active Card (always stays green; ONLY top strip turns gold when edited)
                      Padding(
                        padding: EdgeInsets.only(top: stackHeaderReserve),
                        child: Container(
                          key: const ValueKey('active_edit_card_surface'),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: RemahColors.surface,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(22),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.24),
                                blurRadius: 6,
                                offset: const Offset(0, -1.5),
                              ),
                            ],
                          ),
                          foregroundDecoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(22),
                            ),
                            border: Border.all(
                              color: activeEdited
                                  ? RemahColors.text.withValues(alpha: 0.16)
                                  : Colors.white.withValues(alpha: 0.10),
                              width: 0.75,
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Top strip (drag handle & arrows): turns gold with dark arrows/handle when edited
                                GestureDetector(
                                  key: const ValueKey('edit_sheet_drag_handle'),
                                  behavior: HitTestBehavior.opaque,
                                  onVerticalDragUpdate: (d) {
                                    setState(() {
                                      _dragOffsetY = (_dragOffsetY + d.delta.dy)
                                          .clamp(0.0, 240.0);
                                    });
                                  },
                                  onVerticalDragEnd: (d) {
                                    final vy = d.primaryVelocity ?? 0.0;
                                    final shouldDismiss =
                                        _dragOffsetY > 56.0 || vy > 480.0;
                                    setState(() => _dragOffsetY = 0.0);
                                    if (shouldDismiss) {
                                      _attemptClose();
                                    }
                                  },
                                  onHorizontalDragEnd: totalCards > 1
                                      ? (d) {
                                          final vx = d.primaryVelocity ?? 0.0;
                                          if (vx.abs() > 160) {
                                            _cycleCard(vx < 0 ? 1 : -1);
                                          }
                                        }
                                      : null,
                                  child: AnimatedContainer(
                                    key: const ValueKey(
                                        'active_edit_top_strip'),
                                    duration:
                                        const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: stripBg,
                                      border: activeEdited
                                          ? Border(
                                              bottom: BorderSide(
                                                color: RemahColors.text
                                                    .withValues(alpha: 0.14),
                                                width: 0.8,
                                              ),
                                            )
                                          : null,
                                    ),
                                    child: Row(
                                      children: [
                                        if (totalCards > 1)
                                          GestureDetector(
                                            onTap: () => _cycleCard(-1),
                                            child: Icon(
                                              Icons.chevron_left_rounded,
                                              size: 20,
                                              color: stripIconColor,
                                            ),
                                          )
                                        else
                                          const SizedBox(width: 20),
                                        Expanded(
                                          child: Center(
                                            child: Container(
                                              width: 38,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                color: handleColor,
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (totalCards > 1)
                                          GestureDetector(
                                            onTap: () => _cycleCard(1),
                                            child: Icon(
                                              Icons.chevron_right_rounded,
                                              size: 20,
                                              color: stripIconColor,
                                            ),
                                          )
                                        else
                                          GestureDetector(
                                            onTap: _attemptClose,
                                            child: Icon(
                                              Icons.close_rounded,
                                              size: 19,
                                              color: stripIconColor,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Scrollable active card form (always green with normal fields & buttons)
                                Flexible(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onHorizontalDragEnd: totalCards > 1
                                        ? (d) {
                                            final vx = d.primaryVelocity ?? 0.0;
                                            if (vx.abs() > 240) {
                                              _cycleCard(vx < 0 ? 1 : -1);
                                            }
                                          }
                                        : null,
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.fromLTRB(
                                          16, 10, 16, 10),
                                      child: AnimatedSwitcher(
                                        duration:
                                            const Duration(milliseconds: 220),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, anim) {
                                          final slide = Tween<Offset>(
                                            begin: Offset(
                                                0.06 * _slideDirection, 0),
                                            end: Offset.zero,
                                          ).animate(anim);
                                          return FadeTransition(
                                            opacity: anim,
                                            child: SlideTransition(
                                              position: slide,
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: _buildActiveCardBody(
                                          activeCard,
                                          onGold: false,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Pinned Save Footer (normal gold primary CTA on green active card)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 16),
                                  child: RemahPrimaryButton(
                                    label:
                                        _saving ? 'Saving...' : 'Save changes',
                                    onPressed: _saving ? null : _saveAll,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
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
  final FoodPricingFormController _pricingC = FoodPricingFormController();
  bool _manualMode = false;

  @override
  void initState() {
    super.initState();
    _pricingC.prefillEstimated(
      foodName: widget.query,
      defaultPortionGrams: widget.parsedGrams,
    );
  }

  @override
  void dispose() {
    _nameC.dispose();
    _gramsC.dispose();
    _kcalC.dispose();
    _carbsC.dispose();
    _proteinC.dispose();
    _fatC.dispose();
    _noteC.dispose();
    _pricingC.dispose();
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
    await _pricingC.persistForFood(
      repo: widget.repo,
      foodId: id,
      foodName: name,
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
              const SizedBox(height: 10),
              FoodPricingSection(controller: _pricingC),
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
