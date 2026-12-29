import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/body_detail_screen.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class WeightScreen extends StatefulWidget {
  const WeightScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<WeightScreen> createState() => _WeightScreenState();
}

class _WeightScreenState extends State<WeightScreen> {
  int _rangeIndex = 1; // Month selected by default (matches Figma)

  void _openAddWeightSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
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
              'Add weight',
              style: RemahTypography.title.copyWith(
                color: RemahColors.onSurface,
              ),
            ),
            const SizedBox(height: 16),
            const RemahInputTile(label: 'Weight (kg)', value: '—'),
            const SizedBox(height: 10),
            const RemahInputTile(label: 'Date & time', value: 'Today'),
            const SizedBox(height: 18),
            RemahPrimaryButton(
              label: 'Save',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        RemahPageHeader(
          title: 'Weight Tracker',
          showBack: false,
          trailing: RemahTapScale(
            onTap: _openAddWeightSheet,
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
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const Row(
                children: [
                  Expanded(
                    child: RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Current Weight', style: RemahTypography.label),
                          SizedBox(height: 4),
                          Text('— kg', style: RemahTypography.display),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: RemahSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Target Weight', style: RemahTypography.label),
                          SizedBox(height: 4),
                          Text('— kg', style: RemahTypography.display),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Screen 30: Body card on Weight screen
              RemahSurfaceCard(
                onTap: () {
                  Navigator.of(context).push(
                    RemahPageRoute(
                      builder: (_) => BodyDetailScreen(db: widget.db),
                    ),
                  );
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Body', style: RemahTypography.bodyStrong),
                          const SizedBox(height: 4),
                          Text(
                            'BMI —  ·  Est. body fat —',
                            style: RemahTypography.label,
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: RemahColors.onSurface72,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              RemahSegmentedControl(
                options: const ['Week', 'Month', 'Year', 'All time'],
                selectedIndex: _rangeIndex,
                onSelect: (i) => setState(() => _rangeIndex = i),
              ),
              const SizedBox(height: 12),
              RemahSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          const [
                            'Last 7 days',
                            'Last 30 days',
                            'Last 12 months',
                            'All time',
                          ][_rangeIndex],
                          style: RemahTypography.bodyStrong,
                        ),
                        const Text('— kg', style: RemahTypography.label),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 140,
                      child: Center(
                        child: Text(
                          'Log your first weigh-in to see your trend',
                          style: RemahTypography.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Weight Entries',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.text,
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'No weight entries yet',
                  style: RemahTypography.label.copyWith(
                    color: RemahColors.text64,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
