import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class FoodsScreen extends StatefulWidget {
  const FoodsScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<FoodsScreen> createState() => _FoodsScreenState();
}

class _FoodsScreenState extends State<FoodsScreen> {
  int _tabIndex = 0; // 0 = Saved, 1 = Favorites
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const RemahPageHeader(title: 'Foods', showBack: false),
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
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: RemahFadeSlideSwitcher(
            direction: _tabIndex == 1 ? 1 : -1,
            child: Center(
              key: ValueKey(_tabIndex),
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _tabIndex == 0
                        ? Icons.restaurant_menu_rounded
                        : Icons.star_outline_rounded,
                    size: 40,
                    color: RemahColors.text48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _tabIndex == 0 ? 'No saved foods yet' : 'No favorites yet',
                    style: RemahTypography.bodyStrong.copyWith(
                      color: RemahColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _tabIndex == 0
                        ? 'Foods you log will be saved here for instant offline reuse.'
                        : 'Star a food or meal from your Diary to add it in one tap.',
                    textAlign: TextAlign.center,
                    style: RemahTypography.label.copyWith(
                      color: RemahColors.text64,
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
        ),
      ],
    );
  }
}
