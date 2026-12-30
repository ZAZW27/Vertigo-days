import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class FoodDetailScreen extends StatefulWidget {
  const FoodDetailScreen({
    super.key,
    required this.db,
    required this.foodId,
  });

  final AppDatabase db;
  final int foodId;

  @override
  State<FoodDetailScreen> createState() => _FoodDetailScreenState();
}

class _FoodDetailScreenState extends State<FoodDetailScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  Food? _food;
  List<FoodPortion> _portions = [];
  FoodPriceRange? _price;
  PantryStockItem? _pantry;
  bool _isFavorite = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final food = await (widget.db.select(widget.db.foods)
          ..where((t) => t.id.equals(widget.foodId)))
        .getSingleOrNull();
    if (food == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final portions = await _repo.getPortions(food.id);
    final price = await _repo.getFoodPrice(food.id);
    final pantry = await _repo.getPantryForFood(food.id);
    final fav = await _repo.isFoodFavorited(food.id);
    if (!mounted) return;
    setState(() {
      _food = food;
      _portions = portions;
      _price = price;
      _pantry = pantry;
      _isFavorite = fav;
      _loading = false;
    });
  }

  String _fmt(double? value, String unit) {
    if (value == null) return '-';
    final s = value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
    return '$s $unit';
  }

  Map<String, String> _decodeJsonMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  Future<void> _editFood() async {
    final f = _food;
    if (f == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _EditFoodSheet(food: f, repo: _repo),
    );
    if (saved == true) _load();
  }

  Future<void> _deleteFood() async {
    final f = _food;
    if (f == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: RemahColors.surface,
        title: Text(
          'Delete "${f.name}"?',
          style: RemahTypography.title.copyWith(color: RemahColors.onSurface),
        ),
        content: const Text(
          'Past diary entries will keep their saved nutrition values.',
          style: RemahTypography.label,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel', style: RemahTypography.label),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Delete',
              style:
                  RemahTypography.bodyStrong.copyWith(color: RemahColors.accent),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _repo.deleteFood(f.id);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _food;
    if (_loading || f == null) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: RemahColors.accent),
        ),
      );
    }

    final vitamins = _decodeJsonMap(f.vitaminsJson);
    final minerals = _decodeJsonMap(f.mineralsJson);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: f.name,
              trailing: IconButton(
                onPressed: () async {
                  await _repo.toggleFoodFavorite(f);
                  _load();
                },
                icon: Icon(
                  _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: _isFavorite ? RemahColors.accent : RemahColors.text,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (f.benefitNote != null && f.benefitNote!.isNotEmpty) ...[
                    RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Benefits',
                                style: RemahTypography.bodyStrong,
                              ),
                              RemahNutrientChip(
                                label: f.isAiEstimate
                                    ? 'AI estimate'
                                    : f.source,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            f.benefitNote!,
                            style: RemahTypography.body.copyWith(
                              color: RemahColors.onSurface,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Nutrition per 100 g',
                          style: RemahTypography.bodyStrong,
                        ),
                        const SizedBox(height: 10),
                        _row('Calories', _fmt(f.kcalPer100g, 'kcal')),
                        _row('Carbs', _fmt(f.carbsPer100g, 'g')),
                        _row('Protein', _fmt(f.proteinPer100g, 'g')),
                        _row('Fat', _fmt(f.fatPer100g, 'g')),
                        _row('Fiber', _fmt(f.fiberPer100g, 'g')),
                        _row('Sugar', _fmt(f.sugarPer100g, 'g')),
                        _row('Sodium', _fmt(f.sodiumMgPer100g, 'mg')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Price & Piece Stock (Rupiah)',
                          style: RemahTypography.bodyStrong,
                        ),
                        const SizedBox(height: 8),
                        _row(
                          'Price range',
                          _price != null
                              ? (_price!.priceMinRp == _price!.priceMaxRp
                                  ? 'Rp ${_price!.priceMinRp} / ${_price!.perGrams.round()} g'
                                  : 'Rp ${_price!.priceMinRp} – ${_price!.priceMaxRp} / ${_price!.perGrams.round()} g')
                              : '-',
                        ),
                        if (_pantry != null) ...[
                          _row(
                            'Pantry stock',
                            '${_pantry!.piecesLeft == _pantry!.piecesLeft.roundToDouble() ? _pantry!.piecesLeft.round() : _pantry!.piecesLeft.toStringAsFixed(1)} / ${_pantry!.piecesTotal.round()} pcs left',
                          ),
                          _row(
                            'Piece weight',
                            '${_pantry!.gramsPerPiece.round()} g / pc',
                          ),
                          if (_pantry!.packPriceRp != null)
                            _row('Pack price', 'Rp ${_pantry!.packPriceRp}'),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Vitamins & Minerals (per 100 g)',
                          style: RemahTypography.bodyStrong,
                        ),
                        const SizedBox(height: 8),
                        if (vitamins.isEmpty && minerals.isEmpty)
                          const Text('-', style: RemahTypography.label)
                        else ...[
                          ...vitamins.entries.map((e) => _row(e.key, e.value)),
                          ...minerals.entries.map((e) => _row(e.key, e.value)),
                        ],
                      ],
                    ),
                  ),
                  if (_portions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Portion shortcuts',
                            style: RemahTypography.bodyStrong,
                          ),
                          const SizedBox(height: 8),
                          ..._portions.map(
                            (p) => _row(p.label, '${p.grams.round()} g'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: RemahPrimaryButton(
                          label: 'Edit',
                          onPressed: _editFood,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: RemahSecondaryButton(
                          label: 'Delete',
                          onPressed: _deleteFood,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: RemahTypography.label),
          Text(value, style: RemahTypography.bodyStrong),
        ],
      ),
    );
  }
}

class _EditFoodSheet extends StatefulWidget {
  const _EditFoodSheet({required this.food, required this.repo});

  final Food food;
  final VertigoRepository repo;

  @override
  State<_EditFoodSheet> createState() => _EditFoodSheetState();
}

class _EditFoodSheetState extends State<_EditFoodSheet> {
  late final TextEditingController _nameC =
      TextEditingController(text: widget.food.name);
  late final TextEditingController _kcalC = TextEditingController(
    text: widget.food.kcalPer100g?.toString() ?? '',
  );
  late final TextEditingController _carbsC = TextEditingController(
    text: widget.food.carbsPer100g?.toString() ?? '',
  );
  late final TextEditingController _proteinC = TextEditingController(
    text: widget.food.proteinPer100g?.toString() ?? '',
  );
  late final TextEditingController _fatC = TextEditingController(
    text: widget.food.fatPer100g?.toString() ?? '',
  );
  late final TextEditingController _fiberC = TextEditingController(
    text: widget.food.fiberPer100g?.toString() ?? '',
  );
  late final TextEditingController _sugarC = TextEditingController(
    text: widget.food.sugarPer100g?.toString() ?? '',
  );
  late final TextEditingController _noteC =
      TextEditingController(text: widget.food.benefitNote ?? '');
  final FoodPricingFormController _pricingC = FoodPricingFormController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _pricingC.prefillEstimated(foodName: widget.food.name);
    _loadPriceMeta();
  }

  Future<void> _loadPriceMeta() async {
    final portions = await widget.repo.getPortions(widget.food.id);
    await _pricingC.loadExisting(
      widget.repo,
      widget.food.id,
      fallbackPieceGrams: portions.isNotEmpty ? portions.first.grams : null,
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameC.dispose();
    _kcalC.dispose();
    _carbsC.dispose();
    _proteinC.dispose();
    _fatC.dispose();
    _fiberC.dispose();
    _sugarC.dispose();
    _noteC.dispose();
    _pricingC.dispose();
    super.dispose();
  }

  double? _parseOpt(TextEditingController c) {
    final t = c.text.trim().replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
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
              'Edit food (per 100 g)',
              style:
                  RemahTypography.title.copyWith(color: RemahColors.onSurface),
            ),
            const SizedBox(height: 12),
            _field('Name', _nameC, isText: true),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('Calories (kcal)', _kcalC)),
                const SizedBox(width: 8),
                Expanded(child: _field('Carbs (g)', _carbsC)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('Protein (g)', _proteinC)),
                const SizedBox(width: 8),
                Expanded(child: _field('Fat (g)', _fatC)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field('Fiber (g)', _fiberC)),
                const SizedBox(width: 8),
                Expanded(child: _field('Sugar (g)', _sugarC)),
              ],
            ),
            const SizedBox(height: 8),
            _field('Benefit note', _noteC, isText: true),
            const SizedBox(height: 10),
            FoodPricingSection(controller: _pricingC),
            const SizedBox(height: 16),
            RemahPrimaryButton(
              label: _saving ? 'Saving...' : 'Save changes',
              onPressed: _saving
                  ? null
                  : () async {
                      if (_nameC.text.trim().isEmpty) return;
                      setState(() => _saving = true);
                      try {
                        final updatedName = _nameC.text.trim();
                        await widget.repo.saveCustomFood(
                          existingId: widget.food.id,
                          name: updatedName,
                          kcalPer100g: _parseOpt(_kcalC),
                          carbsPer100g: _parseOpt(_carbsC),
                          proteinPer100g: _parseOpt(_proteinC),
                          fatPer100g: _parseOpt(_fatC),
                          fiberPer100g: _parseOpt(_fiberC),
                          sugarPer100g: _parseOpt(_sugarC),
                          benefitNote: _noteC.text.trim().isEmpty
                              ? null
                              : _noteC.text.trim(),
                        );
                        await _pricingC.persistForFood(
                          repo: widget.repo,
                          foodId: widget.food.id,
                          foodName: updatedName,
                        );
                        if (context.mounted) Navigator.of(context).pop(true);
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}
