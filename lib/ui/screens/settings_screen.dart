import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/body_detail_screen.dart';
import 'package:remah/ui/screens/sub_screens.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _saveFoodsLocally = true;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const RemahPageHeader(title: 'Settings', showBack: false),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              RemahSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Daily goals', style: RemahTypography.bodyStrong),
                    const SizedBox(height: 12),
                    const Row(
                      children: [
                        Expanded(
                          child: RemahInputTile(
                            label: 'Calories',
                            value: '2,000 kcal',
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: RemahInputTile(label: 'Carbs', value: '250 g'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Expanded(
                          child: RemahInputTile(
                            label: 'Protein',
                            value: '100 g',
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: RemahInputTile(label: 'Fat', value: '65 g'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _SettingsLinkRow(
                      icon: Icons.calculate_outlined,
                      label: 'Goal calculator',
                      onTap: () {
                        Navigator.of(context).push(
                          RemahPageRoute(
                            builder: (_) => GoalCalculatorScreen(db: widget.db),
                          ),
                        );
                      },
                    ),
                    const Divider(color: RemahColors.onSurface14),
                    _SettingsLinkRow(
                      icon: Icons.accessibility_new_rounded,
                      label: 'Body & measurements',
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
                      label: 'Reminders',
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Save foods on this phone',
                                style: RemahTypography.bodyStrong,
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Faster, works offline, uses less AI quota',
                                style: RemahTypography.caption,
                              ),
                            ],
                          ),
                        ),
                        RemahToggle(
                          value: _saveFoodsLocally,
                          onChanged: (v) =>
                              setState(() => _saveFoodsLocally = v),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const RemahSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Gemini AI (optional fallback)',
                        style: RemahTypography.bodyStrong),
                    SizedBox(height: 10),
                    RemahInputTile(
                      label: 'API key (stored securely on device)',
                      value: 'Not set yet',
                    ),
                    SizedBox(height: 8),
                    RemahInputTile(
                      label: 'Model',
                      value: 'gemini-2.5-flash',
                    ),
                    SizedBox(height: 8),
                    Text(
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
                        'Preview First Launch setup',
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
