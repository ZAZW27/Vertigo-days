import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:remah/ui/screens/sub_screens.dart';
import 'package:remah/ui/widgets/remah_cards.dart';
import 'package:remah/ui/widgets/remah_day_strip.dart';

class DiaryScreen extends StatefulWidget {
  const DiaryScreen({super.key, required this.db});

  final AppDatabase db;

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  DateTime _selectedDate = DateTime.now();
  final _inputController = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _inputController.addListener(() {
      final nonEmpty = _inputController.text.trim().isNotEmpty;
      if (nonEmpty != _hasText) {
        setState(() => _hasText = nonEmpty);
      }
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  String _formatHeaderDate(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(d.year, d.month, d.day);
    if (target == today) return 'Today';
    if (target == today.subtract(const Duration(days: 1))) return 'Yesterday';
    if (target == today.add(const Duration(days: 1))) return 'Tomorrow';
    return DateFormat('EEE, d MMM').format(d);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildTopBar(),
        RemahDayStrip(
          selectedDate: _selectedDate,
          onSelectDate: (d) => setState(() => _selectedDate = d),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              _buildCaloriesCard(),
              const SizedBox(height: 8),
              _buildMacrosCard(),
              const SizedBox(height: 8),
              _buildWaterCard(),
              const SizedBox(height: 24),
              _buildEmptyDiaryState(),
            ],
          ),
        ),
        _buildRecentChips(),
        _buildChatInputBar(),
      ],
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatHeaderDate(_selectedDate),
                    style: RemahTypography.title,
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 22,
                    color: RemahColors.text,
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => SummaryScreen(db: widget.db)),
              );
            },
            tooltip: 'Weekly summary',
            icon: const Icon(
              Icons.bar_chart_rounded,
              color: RemahColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCaloriesCard() {
    return RemahSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Calories', style: RemahTypography.bodyStrong),
              Text('Goal 2,000 kcal', style: RemahTypography.label),
            ],
          ),
          const SizedBox(height: 8),
          const Row(
            children: [
              Expanded(child: _CalorieStat(value: '0', label: 'Food')),
              Expanded(child: _CalorieStat(value: '0', label: 'Exercise')),
              Expanded(child: _CalorieStat(value: '2,000', label: 'Remaining')),
            ],
          ),
          const SizedBox(height: 8),
          const RemahProgressBar(progress: 0),
        ],
      ),
    );
  }

  Widget _buildMacrosCard() {
    return const RemahSurfaceCard(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: _MacroColumn(
              label: 'Carbs',
              eaten: 0,
              goal: 250,
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: _MacroColumn(
              label: 'Protein',
              eaten: 0,
              goal: 100,
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: _MacroColumn(
              label: 'Fat',
              eaten: 0,
              goal: 65,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterCard() {
    return RemahSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => WaterScreen(db: widget.db)),
        );
      },
      child: Row(
        children: [
          const Icon(
            Icons.water_drop_outlined,
            size: 20,
            color: RemahColors.onSurface,
          ),
          const SizedBox(width: 10),
          const Text('Water', style: RemahTypography.bodyStrong),
          const SizedBox(width: 10),
          const Text('0 / 8 glasses', style: RemahTypography.label),
          const Spacer(),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: RemahColors.accent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.add_rounded,
              size: 18,
              color: RemahColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDiaryState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(
            Icons.edit_note_rounded,
            size: 40,
            color: RemahColors.text48,
          ),
          const SizedBox(height: 12),
          Text(
            'Nothing logged yet',
            style: RemahTypography.bodyStrong.copyWith(color: RemahColors.text),
          ),
          const SizedBox(height: 4),
          Text(
            'Type what you ate or did below to start logging.',
            textAlign: TextAlign.center,
            style: RemahTypography.label.copyWith(color: RemahColors.text64),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentChips() {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Center(
            child: Text(
              'Recent',
              style: RemahTypography.label.copyWith(color: RemahColors.text64),
            ),
          ),
          const SizedBox(width: 8),
          Center(
            child: Text(
              'Saved & recent foods will appear here in Phase 2',
              style: RemahTypography.caption.copyWith(color: RemahColors.text48),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatInputBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
        decoration: BoxDecoration(
          color: RemahColors.surface,
          borderRadius: BorderRadius.circular(RemahSpacing.inputRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                minLines: 1,
                maxLines: 3,
                style:
                    RemahTypography.body.copyWith(color: RemahColors.onSurface),
                cursorColor: RemahColors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'What did you eat or do?',
                  hintStyle: RemahTypography.body.copyWith(
                    color: RemahColors.onSurface72,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
            IconButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PhotoLoggingScreen()),
                );
              },
              tooltip: 'Log from photo',
              icon: const Icon(
                Icons.photo_camera_outlined,
                size: 22,
                color: RemahColors.onSurface72,
              ),
            ),
            GestureDetector(
              onTap: _hasText
                  ? () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Food & exercise logging activates in Phase 2.',
                          ),
                        ),
                      );
                    }
                  : null,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _hasText
                      ? RemahColors.accent
                      : RemahColors.onSurface10,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 22,
                  color: _hasText ? RemahColors.text : RemahColors.onSurface40,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalorieStat extends StatelessWidget {
  const _CalorieStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: RemahTypography.display),
        Text(label, style: RemahTypography.label),
      ],
    );
  }
}

class _MacroColumn extends StatelessWidget {
  const _MacroColumn({
    required this.label,
    required this.eaten,
    required this.goal,
  });

  final String label;
  final int eaten;
  final int goal;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: RemahTypography.label),
        const SizedBox(height: 4),
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: '$eaten',
                style: RemahTypography.number.copyWith(
                  color: RemahColors.onSurface,
                ),
              ),
              TextSpan(
                text: ' / $goal g',
                style: RemahTypography.label,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        RemahProgressBar(progress: goal > 0 ? eaten / goal : 0),
      ],
    );
  }
}
