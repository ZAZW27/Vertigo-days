import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

/// Curved circular wheel date header inspired by the DIARY REVISIONS layout.
///
/// - Left: "Today," + "Dec 2026" (tap anywhere on this area to open the calendar picker).
/// - Center-left arc: circular day chips curving smoothly around the date label.
///   The selected day is larger & filled gold; dragging vertically spins the wheel
///   with smooth snap physics, and tapping any visible day smoothly rotates it in.
/// - Today always retains a gold highlight ring when viewing another date.
class RemahDateWheel extends StatefulWidget {
  const RemahDateWheel({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onOpenCalendar,
    this.trailing,
    this.overGoalDates = const {},
  });

  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenCalendar;
  final Widget? trailing;
  final Set<String> overGoalDates;

  @override
  State<RemahDateWheel> createState() => _RemahDateWheelState();
}

class _RemahDateWheelState extends State<RemahDateWheel>
    with SingleTickerProviderStateMixin {
  late final DateTime _anchorToday;
  late double _wheelPos; // days offset from _anchorToday (0.0 = today)
  late final AnimationController _snapController;
  Animation<double>? _snapAnim;
  int _lastHapticDay = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _anchorToday = DateTime(now.year, now.month, now.day);
    _wheelPos = _dayOffset(widget.selectedDate).toDouble();
    _lastHapticDay = _wheelPos.round();
    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        if (_snapAnim != null) {
          setState(() => _wheelPos = _snapAnim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant RemahDateWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _dayOffset(widget.selectedDate).toDouble();
    if ((target - _wheelPos).abs() > 0.01 && !_snapController.isAnimating) {
      _animateTo(target, notify: false);
    }
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  int _dayOffset(DateTime d) {
    final clean = DateTime(d.year, d.month, d.day);
    return clean.difference(_anchorToday).inDays;
  }

  DateTime _dateForOffset(int offset) =>
      _anchorToday.add(Duration(days: offset));

  void _animateTo(double target, {bool notify = true}) {
    _snapController.stop();
    _snapAnim = Tween<double>(begin: _wheelPos, end: target).animate(
      CurvedAnimation(parent: _snapController, curve: RemahMotion.easeOut),
    );
    _snapController.forward(from: 0);
    if (notify) {
      final rounded = target.round();
      if (rounded != _lastHapticDay) {
        _lastHapticDay = rounded;
        HapticFeedback.selectionClick();
      }
      widget.onSelectDate(_dateForOffset(rounded));
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _snapController.stop();
    // Dragging down moves backward/forward smoothly along the vertical arc
    const pixelsPerDay = 54.0;
    setState(() {
      _wheelPos -= details.delta.dy / pixelsPerDay;
    });
    final currentDay = _wheelPos.round();
    if (currentDay != _lastHapticDay) {
      _lastHapticDay = currentDay;
      HapticFeedback.selectionClick();
      widget.onSelectDate(_dateForOffset(currentDay));
    }
  }

  void _onDragEnd(DragEndDetails details) {
    final velocityDays = -(details.velocity.pixelsPerSecond.dy / 54.0);
    final projected =
        (_wheelPos + (velocityDays * 0.14).clamp(-4.0, 4.0)).roundToDouble();
    _animateTo(projected);
  }

  String _primaryTitle(DateTime d) {
    final offset = _dayOffset(d);
    if (offset == 0) return 'Today,';
    if (offset == -1) return 'Yesterday,';
    if (offset == 1) return 'Tomorrow,';
    return '${DateFormat('EEE').format(d)},';
  }

  @override
  Widget build(BuildContext context) {
    final activeOffset = _wheelPos.round();
    final activeDate = _dateForOffset(activeOffset);
    final monthYear = DateFormat('MMM yyyy').format(activeDate);

    // Render 5 circular chips around the focal day (-2, -1, 0, +1, +2)
    final visibleOffsets = List<int>.generate(5, (i) => activeOffset - 2 + i);

    // Arc geometry matching DIARY REVISIONS:
    // Center of circle is to the left of the screen so chips curve smoothly
    // from top-left -> right focal spot -> bottom-left.
    const double wheelHeight = 148;
    const double centerX = 48;
    const double centerY = wheelHeight / 2;
    const double radius = 112;
    const double angleStep = 0.44; // radians between adjacent days

    return SizedBox(
      height: wheelHeight,
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Left: "Today, Dec 2026" tap target -> opens calendar dropdown
          Positioned(
            left: 16,
            top: 0,
            bottom: 0,
            child: Center(
              child: RemahTapScale(
                onTap: widget.onOpenCalendar,
                haptic: true,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RemahFadeSlideSwitcher(
                            vertical: true,
                            child: Text(
                              _primaryTitle(activeDate),
                              key: ValueKey(_primaryTitle(activeDate)),
                              style: RemahTypography.display.copyWith(
                                color: RemahColors.text,
                                fontWeight: FontWeight.w600,
                                fontSize: 24,
                                height: 28 / 24,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: RemahColors.text64,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        monthYear,
                        style: RemahTypography.bodyStrong.copyWith(
                          color: RemahColors.text64,
                          fontSize: 13,
                        ),
                      ),
                      if (activeOffset != 0) ...[
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: () => _animateTo(0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: RemahColors.accent32,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Back to today',
                              style: RemahTypography.caption.copyWith(
                                color: RemahColors.text,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Curved wheel gesture area (circular day chips)
          Positioned(
            left: 106,
            right: 52,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: _onDragUpdate,
              onVerticalDragEnd: _onDragEnd,
              child: Stack(
                clipBehavior: Clip.none,
                children: visibleOffsets.map((offset) {
                  final delta = offset - _wheelPos; // 0 = focal selected spot
                  final dist = delta.abs();
                  final angle = delta * angleStep;

                  // Circular arc coordinates (curves right at focal point)
                  final x = centerX + radius * math.cos(angle) - 86;
                  final y = centerY + radius * math.sin(angle);

                  // Selected chip is bigger (58), surrounding shrink smoothly to 40
                  final size = (58.0 - (dist.clamp(0.0, 2.0) * 9.0));
                  final opacity = (1.0 - (dist * 0.28)).clamp(0.28, 1.0);
                  final isSelected = dist < 0.35;
                  final isToday = offset == 0;
                  final isUpcoming = offset > 0;
                  final date = _dateForOffset(offset);
                  final key = DateFormat('yyyy-MM-dd').format(date);
                  final overGoal = widget.overGoalDates.contains(key);

                  return Positioned(
                    left: x - size / 2,
                    top: y - size / 2,
                    child: Opacity(
                      opacity: opacity,
                      child: GestureDetector(
                        onTap: () => _animateTo(offset.toDouble()),
                        child: _CircularDayChip(
                          size: size,
                          weekday: DateFormat('E').format(date),
                          day: date.day.toString(),
                          isSelected: isSelected,
                          isToday: isToday,
                          isUpcoming: isUpcoming,
                          overGoal: overGoal,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          // Top-right trailing action (e.g. Weekly Summary button)
          if (widget.trailing != null)
            Positioned(
              right: 8,
              top: 6,
              child: widget.trailing!,
            ),
        ],
      ),
    );
  }
}

class _CircularDayChip extends StatelessWidget {
  const _CircularDayChip({
    required this.size,
    required this.weekday,
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.isUpcoming,
    required this.overGoal,
  });

  final double size;
  final String weekday;
  final String day;
  final bool isSelected;
  final bool isToday;
  final bool isUpcoming;
  final bool overGoal;

  @override
  Widget build(BuildContext context) {
    final bg = isSelected
        ? RemahColors.accent
        : isToday
            ? RemahColors.accent32
            : RemahColors.dayFill;
    final borderColor = isSelected || isToday
        ? RemahColors.accent
        : isUpcoming
            ? RemahColors.accent32
            : RemahColors.accent;
    final borderWidth = isToday && !isSelected ? 1.8 : 1.0;

    final weekdayColor = isSelected
        ? RemahColors.text
        : isUpcoming
            ? RemahColors.text48
            : RemahColors.text64;
    final dayColor = isUpcoming && !isSelected
        ? RemahColors.text48
        : RemahColors.text;

    final scaleFactor = size / 58.0;

    return AnimatedContainer(
      duration: RemahMotion.fast,
      curve: RemahMotion.easeOut,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                weekday,
                style: RemahTypography.caption.copyWith(
                  fontSize: (11 * scaleFactor).clamp(8.5, 11.0),
                  height: 1.15,
                  color: weekdayColor,
                ),
              ),
              Text(
                day,
                style: RemahTypography.number.copyWith(
                  fontSize: (18 * scaleFactor).clamp(12.5, 18.0),
                  height: 1.15,
                  color: dayColor,
                ),
              ),
            ],
          ),
          if (overGoal)
            Positioned(
              bottom: 4 * scaleFactor,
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
    );
  }
}
