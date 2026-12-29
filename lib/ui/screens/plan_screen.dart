import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const RemahPageHeader(title: 'Plan', showBack: false),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: RemahColors.surface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.calendar_today_rounded,
                      size: 28,
                      color: RemahColors.accent,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Coming soon', style: RemahTypography.title),
                  const SizedBox(height: 8),
                  Text(
                    'Meal planning for upcoming days will live here in a future update.',
                    textAlign: TextAlign.center,
                    style: RemahTypography.body.copyWith(
                      color: RemahColors.text64,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
