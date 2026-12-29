import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/strength_progress_screen.dart';
import 'package:remah/ui/widgets/remah_cards.dart';

/// ACE-aligned 5-stage male body fat reference ranges.
class BodyFatStage {
  const BodyFatStage({
    required this.stage,
    required this.label,
    required this.rangeText,
    required this.assetPath,
  });

  final int stage;
  final String label;
  final String rangeText;
  final String assetPath;
}

const List<BodyFatStage> kMaleBodyFatStages = [
  BodyFatStage(
    stage: 1,
    label: 'Stage 1',
    rangeText: '<14%',
    assetPath: 'assets/body_figures/male_stage_1.svg',
  ),
  BodyFatStage(
    stage: 2,
    label: 'Stage 2',
    rangeText: '14–17%',
    assetPath: 'assets/body_figures/male_stage_2.svg',
  ),
  BodyFatStage(
    stage: 3,
    label: 'Stage 3',
    rangeText: '18–24%',
    assetPath: 'assets/body_figures/male_stage_3.svg',
  ),
  BodyFatStage(
    stage: 4,
    label: 'Stage 4',
    rangeText: '25–29%',
    assetPath: 'assets/body_figures/male_stage_4.svg',
  ),
  BodyFatStage(
    stage: 5,
    label: 'Stage 5',
    rangeText: '≥30%',
    assetPath: 'assets/body_figures/male_stage_5.svg',
  ),
];

class BodyDetailScreen extends StatefulWidget {
  const BodyDetailScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<BodyDetailScreen> createState() => _BodyDetailScreenState();
}

class _BodyDetailScreenState extends State<BodyDetailScreen> {
  late final PageController _pageController;
  int _focusedStageIndex = 2; // Stage 3 centered by default

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      initialPage: _focusedStageIndex,
      viewportFraction: 0.38,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _openMeasurementsSheet() {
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
              'Measurements',
              style: RemahTypography.title.copyWith(
                color: RemahColors.onSurface,
              ),
            ),
            const SizedBox(height: 14),
            const RemahInputTile(label: 'Waist (cm)', value: '—'),
            const SizedBox(height: 10),
            const RemahInputTile(label: 'Neck (cm)', value: '—'),
            const SizedBox(height: 12),
            // Hints placed above Save per handoff instructions
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('How to measure', style: RemahTypography.bodyStrong),
                  SizedBox(height: 4),
                  Text(
                    '• Waist: horizontal at navel level, relaxed.\n'
                    '• Neck: just below the larynx, tape level.',
                    style: RemahTypography.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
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
    final focused = kMaleBodyFatStages[_focusedStageIndex];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            RemahPageHeader(
              title: 'Body',
              trailing: TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    RemahPageRoute(
                      builder: (_) => StrengthProgressScreen(db: widget.db),
                    ),
                  );
                },
                child: Text(
                  'Strength',
                  style: RemahTypography.bodyStrong.copyWith(
                    color: RemahColors.text,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  _buildBmiCard(),
                  const SizedBox(height: 8),
                  _buildBodyFatCard(focused),
                  const SizedBox(height: 8),
                  _buildTrendsCard(),
                  const SizedBox(height: 14),
                  RemahPrimaryButton(
                    label: 'Add measurements',
                    onPressed: _openMeasurementsSheet,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBmiCard() {
    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('BMI', style: RemahTypography.bodyStrong),
              Text('— kg · — cm', style: RemahTypography.label),
            ],
          ),
          const SizedBox(height: 8),
          const Row(
            children: [
              Text('—', style: RemahTypography.display),
              SizedBox(width: 8),
              RemahNutrientChip(label: 'Add height & weight', highlighted: true),
            ],
          ),
          const SizedBox(height: 12),
          // Kemenkes 5-band BMI scale
          Row(
            children: const [
              _BmiBand(flex: 16, label: 'Sangat\nkurus', range: '<17'),
              SizedBox(width: 3),
              _BmiBand(flex: 16, label: 'Kurus', range: '17–18.4'),
              SizedBox(width: 3),
              _BmiBand(
                flex: 33,
                label: 'Normal',
                range: '18.5–25',
                active: true,
              ),
              SizedBox(width: 3),
              _BmiBand(flex: 16, label: 'Gemuk', range: '25.1–27'),
              SizedBox(width: 3),
              _BmiBand(flex: 15, label: 'Obesitas', range: '>27'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBodyFatCard(BodyFatStage focused) {
    return RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Estimated body fat', style: RemahTypography.bodyStrong),
              Text('No measurements yet', style: RemahTypography.label),
            ],
          ),
          const SizedBox(height: 8),
          const Text('—%', style: RemahTypography.display),
          const SizedBox(height: 10),
          // 5% to 40% range bar
          Container(
            height: 8,
            width: double.infinity,
            decoration: BoxDecoration(
              color: RemahColors.onSurface14,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 4),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('5%', style: RemahTypography.caption),
              Text('40%', style: RemahTypography.caption),
            ],
          ),
          const SizedBox(height: 12),
          // 5 male SVG figures from Figma (node 40:3738 top row)
          SizedBox(
            height: 250,
            child: PageView.builder(
              controller: _pageController,
              itemCount: kMaleBodyFatStages.length,
              onPageChanged: (index) =>
                  setState(() => _focusedStageIndex = index),
              itemBuilder: (context, index) {
                final stage = kMaleBodyFatStages[index];
                final isFocused = index == _focusedStageIndex;
                return AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: isFocused ? 1.0 : 0.42,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 180),
                    scale: isFocused ? 1.0 : 0.88,
                    alignment: Alignment.bottomCenter,
                    child: SvgPicture.asset(
                      stage.assetPath,
                      fit: BoxFit.contain,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: RemahFadeSlideSwitcher(
              vertical: true,
              child: Text(
                '${focused.label} · ${focused.rangeText}',
                key: ValueKey(focused.stage),
                style: RemahTypography.bodyStrong,
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Center(
            child: Text(
              'Swipe to compare. Add waist & neck measurements for a tighter range.',
              textAlign: TextAlign.center,
              style: RemahTypography.caption,
            ),
          ),
          const SizedBox(height: 6),
          const Center(
            child: Text(
              'Estimate, not medical advice',
              style: RemahTypography.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendsCard() {
    return const RemahSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Trends', style: RemahTypography.bodyStrong),
              Text('Last 6 months', style: RemahTypography.label),
            ],
          ),
          SizedBox(height: 14),
          Text(
            'Log weights and measurements to see BMI and body fat range trends over time.',
            style: RemahTypography.label,
          ),
        ],
      ),
    );
  }
}

class _BmiBand extends StatelessWidget {
  const _BmiBand({
    required this.flex,
    required this.label,
    required this.range,
    this.active = false,
  });

  final int flex;
  final String label;
  final String range;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Column(
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: active ? RemahColors.accent : RemahColors.onSurface14,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            style: RemahTypography.caption.copyWith(
              fontSize: 10,
              color: active ? RemahColors.onSurface : RemahColors.onSurface72,
            ),
          ),
          Text(
            range,
            textAlign: TextAlign.center,
            style: RemahTypography.caption.copyWith(fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}
