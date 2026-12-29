import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class StrengthProgressScreen extends StatelessWidget {
  const StrengthProgressScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Strength Progress'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: const [
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Weight & volume over time',
                          style: RemahTypography.bodyStrong,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Log strength workouts in Diary (e.g. "curls 6 kg 12x3") to track your weight and total volume (kg × reps × sets) per exercise.',
                          style: RemahTypography.label,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
