import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// Screen 19: First launch
class FirstLaunchScreen extends StatefulWidget {
  const FirstLaunchScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<FirstLaunchScreen> createState() => _FirstLaunchScreenState();
}

class _FirstLaunchScreenState extends State<FirstLaunchScreen> {
  bool _saveLocally = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Welcome to Vertigo'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your daily goals',
                            style: RemahTypography.bodyStrong),
                        SizedBox(height: 12),
                        RemahInputTile(
                            label: 'Calorie goal', value: '2,000 kcal'),
                        SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Carbs', value: '250 g')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Protein', value: '100 g')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Fat', value: '65 g')),
                          ],
                        ),
                        SizedBox(height: 8),
                        RemahInputTile(label: 'Body weight (kg)', value: '—'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  RemahSurfaceCard(
                    onTap: () => setState(() => _saveLocally = !_saveLocally),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          value: _saveLocally,
                          activeColor: RemahColors.accent,
                          checkColor: RemahColors.text,
                          side: const BorderSide(color: RemahColors.onSurface72),
                          onChanged: (v) =>
                              setState(() => _saveLocally = v ?? true),
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Save foods on this phone',
                                style: RemahTypography.bodyStrong,
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Faster logging, works offline, uses less AI quota, and takes very little storage.',
                                style: RemahTypography.caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  RemahPrimaryButton(
                    label: 'Get started',
                    onPressed: () => Navigator.of(context).pop(),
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

/// Screen 21: Weekly summary
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Weekly Summary'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: const [
                  RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('This week', style: RemahTypography.bodyStrong),
                        SizedBox(height: 10),
                        Text('Avg 0 kcal / day',
                            style: RemahTypography.display),
                        SizedBox(height: 8),
                        Text(
                          'Weekly calories, macros, and weight change will appear here once you log entries.',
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

/// Screen 22: Water tracker
class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> {
  int _glasses = 0;
  final int _goal = 8;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Water'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  children: [
                    RemahSurfaceCard(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.water_drop_outlined,
                            size: 36,
                            color: RemahColors.accent,
                          ),
                          const SizedBox(height: 8),
                          RemahFadeSlideSwitcher(
                            vertical: true,
                            child: Text(
                              '$_glasses / $_goal glasses',
                              key: ValueKey(_glasses),
                              style: RemahTypography.display,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_glasses * 250} / ${_goal * 250} ml',
                            style: RemahTypography.label,
                          ),
                          const SizedBox(height: 14),
                          RemahProgressBar(
                            progress: _goal > 0 ? _glasses / _goal : 0,
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: RemahSecondaryButton(
                                  label: 'Undo',
                                  onPressed: _glasses > 0
                                      ? () => setState(() => _glasses--)
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RemahPrimaryButton(
                                  label: '+1 glass',
                                  onPressed: () => setState(() => _glasses++),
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
            ),
          ],
        ),
      ),
    );
  }
}

/// Screen 23: Goal calculator (male only — no sex selector)
class GoalCalculatorScreen extends StatefulWidget {
  const GoalCalculatorScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<GoalCalculatorScreen> createState() => _GoalCalculatorScreenState();
}

class _GoalCalculatorScreenState extends State<GoalCalculatorScreen> {
  int _activityIndex = 2; // Moderate
  int _goalIndex = 1; // Maintain

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Goal Calculator'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your stats', style: RemahTypography.bodyStrong),
                        SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                                child: RemahInputTile(label: 'Age', value: '—')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Height (cm)', value: '—')),
                            SizedBox(width: 8),
                            Expanded(
                                child: RemahInputTile(
                                    label: 'Weight (kg)', value: '—')),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Activity level',
                      style: RemahTypography.bodyStrong
                          .copyWith(color: RemahColors.text)),
                  const SizedBox(height: 6),
                  RemahSegmentedControl(
                    options: const ['Low', 'Light', 'Moderate', 'High'],
                    selectedIndex: _activityIndex,
                    onSelect: (i) => setState(() => _activityIndex = i),
                  ),
                  const SizedBox(height: 12),
                  Text('Goal',
                      style: RemahTypography.bodyStrong
                          .copyWith(color: RemahColors.text)),
                  const SizedBox(height: 6),
                  RemahSegmentedControl(
                    options: const ['Lose', 'Maintain', 'Gain'],
                    selectedIndex: _goalIndex,
                    onSelect: (i) => setState(() => _goalIndex = i),
                  ),
                  const SizedBox(height: 14),
                  const RemahSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Suggested daily target (estimate)',
                            style: RemahTypography.label),
                        SizedBox(height: 6),
                        Text('2,000 kcal', style: RemahTypography.display),
                        SizedBox(height: 4),
                        Text(
                          'Mifflin-St Jeor formula. All values stay editable.',
                          style: RemahTypography.caption,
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

/// Screen 24: Reminders
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  final Map<String, bool> _enabled = {
    'Breakfast · 07:30': false,
    'Lunch · 12:30': false,
    'Dinner · 19:00': false,
    'Drink water · 10:00': false,
    'Morning weigh-in · 07:00': false,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Reminders'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  RemahSurfaceCard(
                    child: Column(
                      children: _enabled.entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.key,
                                  style: RemahTypography.bodyStrong,
                                ),
                              ),
                              RemahToggle(
                                value: entry.value,
                                onChanged: (v) =>
                                    setState(() => _enabled[entry.key] = v),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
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

/// Screen 25–27: Photo logging
class PhotoLoggingScreen extends StatelessWidget {
  const PhotoLoggingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const RemahPageHeader(title: 'Log from Photo'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  children: [
                    RemahSurfaceCard(
                      child: Column(
                        children: [
                          const Icon(
                            Icons.photo_camera_outlined,
                            size: 40,
                            color: RemahColors.accent,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Requires internet & Gemini API key',
                            style: RemahTypography.bodyStrong,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Take or pick a meal photo, then review and edit detected foods and grams before saving.',
                            textAlign: TextAlign.center,
                            style: RemahTypography.label,
                          ),
                          const SizedBox(height: 18),
                          RemahPrimaryButton(
                            label: 'Take photo',
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Photo detection activates in Phase 6.'),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          RemahSecondaryButton(
                            label: 'Choose from gallery',
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Photo detection activates in Phase 6.'),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
