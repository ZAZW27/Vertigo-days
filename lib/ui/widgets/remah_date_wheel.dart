import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

/// Compact diagonal circular wheel date header:
/// - Upper-left: editorial drop-cap date ("T" large + larger readable tail, auto-scaled
///   so it never overflows into the circles) + "Dec 2026" underneath.
/// - Natural 1:1 scroll direction: dragging down pulls earlier dates down into focus;
///   dragging up pulls later dates up into focus.
/// - Larger center gold circle (52px) with progressive size & opacity falloff outward.
/// - Brief daily summary right beside each past & selected circle.
class RemahDateWheel extends StatefulWidget {
  const RemahDateWheel({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onOpenCalendar,
    this.trailing,
    this.overGoalDates = const {},
    this.daySummaries = const {},
  });

  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenCalendar;
  final Widget? trailing;
  final Set<String> overGoalDates;
  final Map<String, String> daySummaries;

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
    const pixelsPerDay = 46.0;
    // Natural direction: dragging down pulls upper (earlier) dates down into focus;
    // dragging up pulls lower (later) dates up into focus.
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
    final velocityDays = -details.velocity.pixelsPerSecond.dy / 46.0;
    final projected =
        (_wheelPos + (velocityDays * 0.14).clamp(-4.0, 4.0)).roundToDouble();
    _animateTo(projected);
  }

  String _primaryTitle(DateTime d) {
    final offset = _dayOffset(d);
    if (offset == 0) return S.today;
    if (offset == -1) return S.yesterday;
    if (offset == 1) return S.tomorrow;
    return '${S.weekdayShort(d.weekday)},';
  }

  String _summaryFor(String dateKey, int offset) {
    final custom = widget.daySummaries[dateKey];
    if (custom != null && custom.isNotEmpty) return custom;
    if (offset == 0) return S.nothingLoggedYet;
    return S.noLogs;
  }

  Widget _buildDropCapTitle(String text) {
    final lead = text.substring(0, 1);
    final rest = text.substring(1);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 86),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: RichText(
          maxLines: 1,
          text: TextSpan(
            children: [
              TextSpan(
                text: lead,
                style: RemahTypography.title.copyWith(
                  fontSize: 24,
                  height: 1.05,
                  color: RemahColors.text,
                ),
              ),
              TextSpan(
                text: rest,
                style: RemahTypography.bodyStrong.copyWith(
                  fontSize: 15.5,
                  height: 1.05,
                  color: RemahColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeOffset = _wheelPos.round();
    final activeDate = _dateForOffset(activeOffset);
    final monthYear = '${S.monthShort(activeDate.month)} ${activeDate.year}';

    // 5 circles along the diagonal arc (-2, -1, 0, +1, +2)
    final visibleOffsets = <int>[
      activeOffset - 2,
      activeOffset - 1,
      activeOffset,
      activeOffset + 1,
      activeOffset + 2,
    ];

    const double wheelHeight = 154;
    const double centerX = 24;
    const double centerY = 32;
    const double radius = 114;

    return ClipRect(
      child: SizedBox(
        height: wheelHeight,
        width: double.infinity,
        child: Stack(
          children: [
            // Upper-left: drop-cap date + month/year (tap opens calendar picker)
            Positioned(
              left: 16,
              top: 16,
              child: RemahTapScale(
                onTap: widget.onOpenCalendar,
                haptic: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RemahFadeSlideSwitcher(
                        vertical: true,
                        child: KeyedSubtree(
                          key: ValueKey(_primaryTitle(activeDate)),
                          child: _buildDropCapTitle(_primaryTitle(activeDate)),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            monthYear,
                            style: RemahTypography.label.copyWith(
                              fontSize: 12,
                              color: RemahColors.text64,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: RemahColors.text64,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      RemahTapScale(
                        onTap: activeOffset != 0
                            ? () => _animateTo(0)
                            : widget.onOpenCalendar,
                        haptic: true,
                        scale: 0.94,
                        child: AnimatedContainer(
                          duration: RemahMotion.medium,
                          curve: RemahMotion.easeOut,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: activeOffset != 0
                                ? RemahColors.accent
                                : RemahColors.dayFill,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: activeOffset != 0
                                  ? RemahColors.accent
                                  : RemahColors.accent32,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                activeOffset != 0
                                    ? Icons.keyboard_return_rounded
                                    : Icons.calendar_today_rounded,
                                size: 11,
                                color: activeOffset != 0
                                    ? RemahColors.text
                                    : RemahColors.text64,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                activeOffset != 0
                                    ? S.backToToday
                                    : DateFormat('d MMM').format(activeDate),
                                style: RemahTypography.caption.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: activeOffset != 0
                                      ? RemahColors.text
                                      : RemahColors.text64,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Diagonal curved wheel gesture region + per-day brief summaries
            Positioned.fill(
              right: 44,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragUpdate: _onDragUpdate,
                onVerticalDragEnd: _onDragEnd,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: visibleOffsets.map((offset) {
                    final delta = offset - _wheelPos; // 0 = focal selected
                    final dist = delta.abs();
                    final angle = 0.62 + delta * 0.48;

                    final x = centerX + radius * math.cos(angle);
                    final y = centerY + radius * math.sin(angle);

                    // Dramatic size taper: 56px center -> 38px first neighbor -> 26px outer
                    final d1 = dist.clamp(0.0, 1.0);
                    final d2 = (dist - 1.0).clamp(0.0, 1.0);
                    final size = 56.0 - (18.0 * d1) - (12.0 * d2);

                    // Keep first neighbors crisp (0.86), fade gently on outer (0.34)
                    final opacity = (1.0 - (0.14 * d1) - (0.52 * d2))
                        .clamp(0.28, 1.0);

                    final isSelected = dist < 0.35;
                    final isToday = offset == 0;
                    final isUpcoming = offset > 0;
                    final showSummary = delta <= 0.35;
                    final date = _dateForOffset(offset);
                    final key = DateFormat('yyyy-MM-dd').format(date);
                    final overGoal = widget.overGoalDates.contains(key);

                    return Positioned(
                      left: x - size / 2,
                      top: y - size / 2,
                      child: Opacity(
                        opacity: opacity,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            GestureDetector(
                              onTap: () => _animateTo(offset.toDouble()),
                              child: _CircularDayChip(
                                size: size,
                                weekday: S.weekdayShort(date.weekday),
                                day: date.day.toString(),
                                isSelected: isSelected,
                                isToday: isToday,
                                isUpcoming: isUpcoming,
                                overGoal: overGoal,
                              ),
                            ),
                            if (showSummary) ...[
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: () => _animateTo(offset.toDouble()),
                                child: SizedBox(
                                  width: 150,
                                  child: Text(
                                    _summaryFor(key, offset),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: RemahTypography.caption.copyWith(
                                      fontSize: isSelected ? 12.5 : 11,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? RemahColors.text
                                          : RemahColors.text64,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),

            // Top-right trailing action (Weekly Summary)
            if (widget.trailing != null)
              Positioned(
                right: 8,
                top: 8,
                child: widget.trailing!,
              ),
          ],
        ),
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
    final borderWidth = isToday && !isSelected ? 1.6 : 1.0;

    final weekdayColor = isSelected
        ? RemahColors.text
        : isUpcoming
            ? RemahColors.text48
            : RemahColors.text64;
    final dayColor = isUpcoming && !isSelected
        ? RemahColors.text48
        : RemahColors.text;

    final scaleFactor = size / 56.0;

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
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4 * scaleFactor),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    weekday,
                    maxLines: 1,
                    style: RemahTypography.caption.copyWith(
                      fontSize: (9.5 * scaleFactor).clamp(6.0, 9.5),
                      height: 1.1,
                      color: weekdayColor,
                    ),
                  ),
                ),
                Text(
                  day,
                  style: RemahTypography.number.copyWith(
                    fontSize: (15.5 * scaleFactor).clamp(9.5, 15.5),
                    height: 1.15,
                    color: dayColor,
                  ),
                ),
              ],
            ),
          ),
          if (overGoal)
            Positioned(
              bottom: 3 * scaleFactor,
              child: Container(
                width: 3.5,
                height: 3.5,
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
