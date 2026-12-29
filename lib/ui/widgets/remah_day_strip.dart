import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';

class RemahDayStrip extends StatelessWidget {
  const RemahDayStrip({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    this.overGoalDates = const {},
  });

  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final Set<String> overGoalDates;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected =
        DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final start = selected.subtract(const Duration(days: 3));

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (index) {
          final date = start.add(Duration(days: index));
          final isSelected = date == selected;
          final isUpcoming = date.isAfter(today);
          final key = DateFormat('yyyy-MM-dd').format(date);
          final isOverGoal = overGoalDates.contains(key);

          return _DayChip(
            weekday: DateFormat('E').format(date),
            day: date.day.toString(),
            isSelected: isSelected,
            isUpcoming: isUpcoming,
            overGoal: isOverGoal,
            onTap: () => onSelectDate(date),
          );
        }),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.weekday,
    required this.day,
    required this.isSelected,
    required this.isUpcoming,
    required this.overGoal,
    required this.onTap,
  });

  final String weekday;
  final String day;
  final bool isSelected;
  final bool isUpcoming;
  final bool overGoal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isSelected ? RemahColors.accent : RemahColors.dayFill;
    final border = isUpcoming && !isSelected
        ? RemahColors.accent32
        : RemahColors.accent;
    final weekdayColor = isSelected
        ? RemahColors.text
        : isUpcoming
            ? RemahColors.text48
            : RemahColors.text64;
    final dayColor = isUpcoming && !isSelected
        ? RemahColors.text48
        : RemahColors.text;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: 1),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  weekday,
                  style: RemahTypography.caption.copyWith(color: weekdayColor),
                ),
                const SizedBox(height: 4),
                Text(
                  day,
                  style: RemahTypography.number.copyWith(color: dayColor),
                ),
              ],
            ),
            if (overGoal)
              Positioned(
                bottom: 0,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(
                    color: RemahColors.text,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
