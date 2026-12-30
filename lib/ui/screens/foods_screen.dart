import 'dart:async';

import 'package:flutter/material.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/data/repositories/vertigo_repository.dart';
import 'package:remah/ui/screens/food_detail_screen.dart';
import 'package:remah/ui/widgets/food_sheets.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class FoodsScreen extends StatefulWidget {
  const FoodsScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<FoodsScreen> createState() => _FoodsScreenState();
}

class _FoodsScreenState extends State<FoodsScreen> {
  late final VertigoRepository _repo = VertigoRepository(widget.db);
  int _tabIndex = 0; // 0 = Saved, 1 = Favorites
  final _searchController = TextEditingController();
  List<Food> _savedFoods = [];
  List<Favorite> _favorites = [];
  Map<int, FoodPriceRange> _prices = {};
  Map<int, PantryStockItem> _pantryByFood = {};
  Timer? _searchDebounce;
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 140), _load);
  }

  Future<void> _load() async {
    final q = _searchController.text.trim();
    final gen = ++_loadGen;
    final results = await Future.wait<dynamic>([
      _repo.searchFoods(q, limit: 60),
      _repo.getFavorites(),
      _repo.getAllFoodPrices(),
      _repo.getPantryStock(),
    ]);
    if (!mounted || gen != _loadGen) return;
    final foods = results[0] as List<Food>;
    final favs = results[1] as List<Favorite>;
    final prices = results[2] as Map<int, FoodPriceRange>;
    final pantry = results[3] as List<PantryStockItem>;
    setState(() {
      _savedFoods = foods;
      _prices = prices;
      _pantryByFood = {
        for (final p in pantry)
          if (p.foodId != null) p.foodId!: p,
      };
      _favorites = q.isEmpty
          ? favs
          : favs
              .where((f) => f.title.toLowerCase().contains(q.toLowerCase()))
              .toList();
    });
  }

  Future<void> _addCustomFood() async {
    await showUnknownFoodSheet(
      context,
      repo: _repo,
      query: _searchController.text.trim(),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        RemahPageHeader(
          title: S.tabFoods,
          showBack: false,
          trailing: RemahTapScale(
            onTap: _addCustomFood,
            haptic: true,
            scale: 0.92,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: RemahColors.accent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 20,
                color: RemahColors.text,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: RemahSegmentedControl(
            options: const ['Saved', 'Favorites'],
            selectedIndex: _tabIndex,
            onSelect: (i) => setState(() => _tabIndex = i),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: RemahSearchField(
            hint: _tabIndex == 0 ? 'Search saved foods' : 'Search favorites',
            controller: _searchController,
            onChanged: _onSearchChanged,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: RemahFadeSlideSwitcher(
            direction: _tabIndex == 1 ? 1 : -1,
            child: _tabIndex == 0
                ? _buildSavedList(key: const ValueKey('saved'))
                : _buildFavoritesList(key: const ValueKey('favorites')),
          ),
        ),
      ],
    );
  }

  Widget _buildSavedList({Key? key}) {
    if (_savedFoods.isEmpty) {
      return Center(
        key: key,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.restaurant_menu_rounded,
                size: 40,
                color: RemahColors.text48,
              ),
              const SizedBox(height: 12),
              Text(
                'No matching foods',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tap + above to add a custom food to your phone.',
                textAlign: TextAlign.center,
                style: RemahTypography.label.copyWith(
                  color: RemahColors.text64,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _savedFoods.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        final food = _savedFoods[index];
        final kcal = food.kcalPer100g != null
            ? '${food.kcalPer100g!.round()} kcal / 100 g'
            : '- kcal / 100 g';
        final pStock = _pantryByFood[food.id];
        final price = _prices[food.id];
        String priceHint = '';
        if (pStock != null) {
          priceHint = ' · ${pStock.piecesLeft.round()} pcs left';
        } else if (price != null) {
          String k(int v) => v >= 1000
              ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k'
              : '$v';
          priceHint = price.priceMinRp == price.priceMaxRp
              ? ' · Rp ${k(price.priceMinRp)}'
              : ' · Rp ${k(price.priceMinRp)}–${k(price.priceMaxRp)}';
        }
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(
            food.name,
            style: RemahTypography.bodyStrong.copyWith(color: RemahColors.text),
          ),
          subtitle: Text(
            '$kcal$priceHint',
            style: RemahTypography.label.copyWith(color: RemahColors.text64),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: RemahColors.text64,
          ),
          onTap: () async {
            await Navigator.of(context).push(
              RemahPageRoute(
                builder: (_) =>
                    FoodDetailScreen(db: widget.db, foodId: food.id),
              ),
            );
            _load();
          },
        );
      },
    );
  }

  Widget _buildFavoritesList({Key? key}) {
    if (_favorites.isEmpty) {
      return Center(
        key: key,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_outline_rounded,
                size: 40,
                color: RemahColors.text48,
              ),
              const SizedBox(height: 12),
              Text(
                'No favorites yet',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Star a food in Diary or Food Detail to add it in one tap.',
                textAlign: TextAlign.center,
                style: RemahTypography.label.copyWith(
                  color: RemahColors.text64,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _favorites.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        final fav = _favorites[index];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: const Icon(Icons.star_rounded, color: RemahColors.accent),
          title: Text(
            fav.title,
            style: RemahTypography.bodyStrong.copyWith(color: RemahColors.text),
          ),
          subtitle: Text(
            fav.defaultGrams != null
                ? '${fav.defaultGrams!.round()} g'
                : 'Favorite',
            style: RemahTypography.label.copyWith(color: RemahColors.text64),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: RemahColors.text64,
          ),
          onTap: fav.foodId == null
              ? null
              : () async {
                  await Navigator.of(context).push(
                    RemahPageRoute(
                      builder: (_) => FoodDetailScreen(
                        db: widget.db,
                        foodId: fav.foodId!,
                      ),
                    ),
                  );
                  _load();
                },
        );
      },
    );
  }
}
