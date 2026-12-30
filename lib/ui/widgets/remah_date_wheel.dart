import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

/// Scroll-driven date header that morphs smoothly between:
/// - WHEEL MODE (collapseProgress == 0.0): diagonal circular date wheel with
///   per-day brief summaries ("No logs", kcal), drop-cap title, Today/date pill,
///   and two stacked top-right action buttons.
/// - ROW MODE (collapseProgress == 1.0): compact top bar (title + Today/date
///   pill + two horizontal action buttons) above a centered, horizontally
///   scrollable full-week row of circular date chips with no descriptions.
class RemahDateWheel extends StatefulWidget {
  const RemahDateWheel({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onOpenCalendar,
    this.collapseProgress = 0.0,
    this.primaryAction,
    this.secondaryAction,
    this.tertiaryAction,
    this.overGoalDates = const {},
    this.daySummaries = const {},
  });

  static const double expandedHeight = 170.0;
  static const double collapsedHeight = 96.0;

  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenCalendar;
  final double collapseProgress;
  final Widget? primaryAction;
  final Widget? secondaryAction;
  final Widget? tertiaryAction;
  final Set<String> overGoalDates;
  final Map<String, String> daySummaries;

  @override
  State<RemahDateWheel> createState() => _RemahDateWheelState();
}

class _RemahDateWheelState extends State<RemahDateWheel>
    with SingleTickerProviderStateMixin {
  late final DateTime _anchorToday;
  late double _wheelPos; // days offset from _anchorToday (0.0 = today)
  static final DateFormat _isoDateFmt = DateFormat('yyyy-MM-dd');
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
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_snapAnim != null) {
          setState(() => _wheelPos = _snapAnim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant RemahDateWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = DateTime.now();
    final todayNow = DateTime(now.year, now.month, now.day);
    if (todayNow != _anchorToday) {
      _anchorToday = todayNow;
    }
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
    final cleanUtc = DateTime.utc(d.year, d.month, d.day);
    final anchorUtc =
        DateTime.utc(_anchorToday.year, _anchorToday.month, _anchorToday.day);
    return cleanUtc.difference(anchorUtc).inDays;
  }

  DateTime _dateForOffset(int offset) =>
      DateTime(_anchorToday.year, _anchorToday.month, _anchorToday.day + offset);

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

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _snapController.stop();
    const pixelsPerDay = 46.0;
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

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocityDays = -details.velocity.pixelsPerSecond.dy / 46.0;
    final projected =
        (_wheelPos + (velocityDays * 0.14).clamp(-4.0, 4.0)).roundToDouble();
    _animateTo(projected);
  }

  void _onHorizontalDragUpdate(
    DragUpdateDetails details,
    double rowSpacing,
  ) {
    _snapController.stop();
    setState(() {
      // Natural horizontal scroll: dragging left advances to later dates (+),
      // dragging right pulls earlier dates (-) into the center.
      _wheelPos -= details.delta.dx / rowSpacing;
    });
    final currentDay = _wheelPos.round();
    if (currentDay != _lastHapticDay) {
      _lastHapticDay = currentDay;
      HapticFeedback.selectionClick();
      widget.onSelectDate(_dateForOffset(currentDay));
    }
  }

  void _onHorizontalDragEnd(
    DragEndDetails details,
    double rowSpacing,
  ) {
    final velocityDays = -details.velocity.pixelsPerSecond.dx / rowSpacing;
    final projected =
        (_wheelPos + (velocityDays * 0.16).clamp(-7.0, 7.0)).roundToDouble();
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
    if (offset > 0) return 'Tap to plan';
    if (offset == 0) return S.nothingLoggedYet;
    return S.noLogs;
  }

  Widget _buildDropCapTitle(String text, {required double t}) {
    final lead = text.substring(0, 1);
    final rest = text.substring(1);
    final leadSize = lerpDouble(24.0, 19.5, t)!;
    final restSize = lerpDouble(15.5, 14.0, t)!;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: lerpDouble(88.0, 96.0, t)!),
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
                  fontSize: leadSize,
                  height: 1.05,
                  color: RemahColors.text,
                ),
              ),
              TextSpan(
                text: rest,
                style: RemahTypography.bodyStrong.copyWith(
                  fontSize: restSize,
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

  Widget _buildTodayOrDatePill({
    required int activeOffset,
    required DateTime activeDate,
  }) {
    return RemahTapScale(
      onTap: activeOffset != 0 ? () => _animateTo(0) : widget.onOpenCalendar,
      haptic: true,
      scale: 0.94,
      child: AnimatedContainer(
        duration: RemahMotion.medium,
        curve: RemahMotion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: activeOffset != 0 ? RemahColors.accent : RemahColors.dayFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color:
                activeOffset != 0 ? RemahColors.accent : RemahColors.accent32,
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
                  ? RemahColors.onAccent
                  : RemahColors.onDayFill64,
            ),
            const SizedBox(width: 4),
            Text(
              activeOffset != 0
                  ? S.backToToday
                  : DateFormat('d MMM').format(activeDate),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RemahTypography.caption.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: activeOffset != 0
                    ? RemahColors.onAccent
                    : RemahColors.onDayFill,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetT = widget.collapseProgress.clamp(0.0, 1.0);
    final currentHeight = lerpDouble(
      RemahDateWheel.expandedHeight,
      RemahDateWheel.collapsedHeight,
      targetT,
    )!;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: targetT),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, smoothT, _) =>
          _buildContent(context, t: smoothT, currentHeight: currentHeight),
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required double t,
    required double currentHeight,
  }) {
    final curvedT = t;
    final activeOffset = _wheelPos.round();
    final activeDate = _dateForOffset(activeOffset);
    final monthYear = '${S.monthShort(activeDate.month)} ${activeDate.year}';

    // Render 9 dates (-4..+4) so Row mode shows a full week (~7 visible) plus
    // smooth entering/exiting edges when scrolled horizontally.
    // In Wheel mode (t == 0), offsets beyond ±2 stay at opacity 0.
    final visibleOffsets = <int>[
      for (int d = -4; d <= 4; d++) activeOffset + d,
    ];

    const double centerX = 30;
    const double centerY = 54;
    const double radius = 102;

    // Fade out wheel descriptions early (gone by t == 0.4)
    final summaryFade = (1.0 - t * 2.5).clamp(0.0, 1.0);
    // Fade in extra dates beyond the 5 wheel dates during the transition
    final extraDatesFade = ((t - 0.15) / 0.65).clamp(0.0, 1.0);

    // Clamp text scaling inside the fixed-height header so large system font
    // sizes stay readable without overflowing circles or header bands.
    final clampedMedia = MediaQuery.of(context).copyWith(
      textScaler: MediaQuery.of(context)
          .textScaler
          .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15),
    );

    return MediaQuery(
      data: clampedMedia,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.of(context).size.width;

          // Responsive horizontal row spacing so ~7 days fit on any phone width
          final rowSpacing = ((width - 20) / 7).clamp(42.0, 56.0);
          final rowCenterY = RemahDateWheel.collapsedHeight - 28.0; // y = 72
          final rowSelectedSize = (rowSpacing - 8).clamp(38.0, 44.0);
          final rowNeighborSize = (rowSpacing - 13).clamp(33.0, 38.0);
          final rowOuterSize = (rowSpacing - 16).clamp(30.0, 35.0);

          final isRowGestureMode = t >= 0.45;
          // Space reserved on the right for the action buttons in Row mode
          final rightReserved = lerpDouble(
            52.0,
            widget.tertiaryAction != null ? 124.0 : 96.0,
            curvedT,
          )!;

          return ClipRect(
            child: Container(
              height: currentHeight,
              width: double.infinity,
              color: RemahColors.bg,
              child: Stack(
                children: [
                  // Date chips layer (glides smoothly from diagonal wheel -> horizontal row)
                  Positioned.fill(
                    right: isRowGestureMode ? 0 : 44,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragUpdate:
                          isRowGestureMode ? null : _onVerticalDragUpdate,
                      onVerticalDragEnd:
                          isRowGestureMode ? null : _onVerticalDragEnd,
                      onHorizontalDragUpdate: isRowGestureMode
                          ? (d) => _onHorizontalDragUpdate(d, rowSpacing)
                          : null,
                      onHorizontalDragEnd: isRowGestureMode
                          ? (d) => _onHorizontalDragEnd(d, rowSpacing)
                          : null,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: visibleOffsets.map((offset) {
                          final delta = offset - _wheelPos;
                          final dist = delta.abs();

                          // --- WHEEL MODE GEOMETRY (all 5 dates -2..+2 visible, zero overlap) ---
                          final angle = 0.54 + delta * 0.43;
                          final xWheel = centerX + radius * math.cos(angle);
                          final yWheel = centerY + radius * math.sin(angle);
                          final d1 = dist.clamp(0.0, 1.0);
                          final d2 = (dist - 1.0).clamp(0.0, 1.0);
                          final sizeWheel = 50.0 - (16.0 * d1) - (9.0 * d2);
                          final isExtraWheelDate = dist > 2.15;
                          final opacityWheel = isExtraWheelDate
                              ? 0.0
                              : (1.0 - (0.12 * d1) - (0.42 * d2))
                                  .clamp(0.38, 1.0);

                          // --- ROW MODE GEOMETRY (centered full-week strip) ---
                          final xRow = (width / 2) + delta * rowSpacing;
                          final yRow = rowCenterY;
                          final r1 = dist.clamp(0.0, 1.0);
                          final r2 = (dist - 1.0).clamp(0.0, 2.0) / 2.0;
                          final sizeRow = rowSelectedSize -
                              ((rowSelectedSize - rowNeighborSize) * r1) -
                              ((rowNeighborSize - rowOuterSize) * r2);
                          final edgeFade =
                              (1.0 - ((dist - 3.0).clamp(0.0, 1.0))).clamp(0.0, 1.0);
                          final opacityRow =
                              ((1.0 - 0.12 * r1 - 0.28 * r2) * edgeFade)
                                  .clamp(0.0, 1.0);

                          // --- INTERPOLATED GEOMETRY ---
                          // Extra dates (> ±2) slide smoothly near their row slot as they fade in
                          final startX = isExtraWheelDate
                              ? (width / 2) + delta * (rowSpacing * 0.85)
                              : xWheel;
                          final startY =
                              isExtraWheelDate ? rowCenterY + 10 : yWheel;
                          final x = lerpDouble(startX, xRow, curvedT)!;
                          final y = lerpDouble(startY, yRow, curvedT)!;
                          final size = lerpDouble(
                            isExtraWheelDate ? sizeRow * 0.85 : sizeWheel,
                            sizeRow,
                            curvedT,
                          )!;
                          final opacity = isExtraWheelDate
                              ? opacityRow * extraDatesFade
                              : lerpDouble(opacityWheel, opacityRow, curvedT)!;

                          if (opacity <= 0.01) {
                            return const SizedBox.shrink();
                          }

                          final isSelected = dist < 0.35;
                          final isToday = offset == 0;
                          final isUpcoming = offset > 0;
                          final date = _dateForOffset(offset);
                          final key = _isoDateFmt.format(date);
                          final hasPlanOrLog =
                              widget.daySummaries.containsKey(key);
                          // Hide summary label on the bottom-left outer +2 chip so its text
                          // never collides with the +1 chip immediately to its right; fade it
                          // smoothly as it scrolls up toward +1.
                          final bottomEdgeSummaryFade =
                              (1.0 - ((delta - 0.95) / 0.30).clamp(0.0, 1.0))
                                  .clamp(0.0, 1.0);
                          final effectiveSummaryOpacity =
                              summaryFade * bottomEdgeSummaryFade;
                          final showSummary = !isExtraWheelDate &&
                              delta <= 1.25 &&
                              (delta <= 0.35 || hasPlanOrLog) &&
                              effectiveSummaryOpacity > 0.02;
                          final overGoal = widget.overGoalDates.contains(key);
                          final maxSummaryW =
                              (width - (x + size / 2 + 8) - 52).clamp(40.0, 150.0);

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
                                    const SizedBox(width: 8),
                                    Opacity(
                                      opacity: effectiveSummaryOpacity,
                                      child: GestureDetector(
                                        onTap: () =>
                                            _animateTo(offset.toDouble()),
                                        child: SizedBox(
                                          width: maxSummaryW,
                                          child: Text(
                                            _summaryFor(key, offset),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                RemahTypography.caption.copyWith(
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

                  // Top-left header elements: 100% continuous glide (zero mid-scroll swap!)
                  // 1. Drop-cap date title ("Today," / "Hari ini,")
                  Positioned(
                    left: 16.0,
                    top: lerpDouble(18.0, 12.0, curvedT)!,
                    child: RemahTapScale(
                      onTap: widget.onOpenCalendar,
                      haptic: true,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: lerpDouble(
                            88.0,
                            ((width - rightReserved - 16) * 0.36)
                                .clamp(56.0, 78.0),
                            curvedT,
                          )!,
                        ),
                        child: RemahFadeSlideSwitcher(
                          vertical: true,
                          child: KeyedSubtree(
                            key: ValueKey(_primaryTitle(activeDate)),
                            child: _buildDropCapTitle(
                              _primaryTitle(activeDate),
                              t: curvedT,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 2. Month & year ("Dec 2026") gliding from under title -> beside title
                  Builder(
                    builder: (context) {
                      final availW = width - rightReserved - 16.0;
                      final titleSlot = (availW * 0.36).clamp(56.0, 78.0);
                      final rowMonthLeft = 16.0 + titleSlot + 4.0;
                      final hideMonthInTightRow = availW < 210.0;
                      final monthOpacity = hideMonthInTightRow
                          ? (1.0 - curvedT * 1.4).clamp(0.0, 1.0)
                          : 1.0;
                      return Positioned(
                        left: lerpDouble(16.0, rowMonthLeft, curvedT)!,
                        top: lerpDouble(46.0, 16.5, curvedT)!,
                        child: Opacity(
                          opacity: monthOpacity,
                          child: IgnorePointer(
                            ignoring: monthOpacity < 0.1,
                            child: RemahTapScale(
                              onTap: widget.onOpenCalendar,
                              haptic: true,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    monthYear,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: RemahTypography.label.copyWith(
                                      fontSize:
                                          lerpDouble(12.0, 11.5, curvedT)!,
                                      color: RemahColors.text64,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Opacity(
                                    opacity: (1.0 - curvedT).clamp(0.0, 1.0),
                                    child: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: RemahColors.text64,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // 3. Today / Date pill gliding continuously into the top bar
                  Builder(
                    builder: (context) {
                      final availW = width - rightReserved - 16.0;
                      final titleSlot = (availW * 0.36).clamp(56.0, 78.0);
                      final hideMonthInTightRow = availW < 210.0;
                      final rowPillLeft = hideMonthInTightRow
                          ? (16.0 + titleSlot + 8.0)
                          : (16.0 + titleSlot + 68.0)
                              .clamp(120.0, width - rightReserved - 70.0);
                      return Positioned(
                        left: lerpDouble(16.0, rowPillLeft, curvedT)!,
                        top: lerpDouble(70.0, 11.0, curvedT)!,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: lerpDouble(
                              74.0,
                              (width -
                                      rightReserved -
                                      lerpDouble(16.0, rowPillLeft, curvedT)! -
                                      4)
                                  .clamp(56.0, 110.0),
                              curvedT,
                            )!,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _buildTodayOrDatePill(
                              activeOffset: activeOffset,
                              activeDate: activeDate,
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // Top-right action buttons: glide smoothly from vertical stack -> horizontal row
                  if (widget.tertiaryAction != null)
                    Positioned(
                      right: lerpDouble(8.0, 82.0, curvedT)!,
                      top: lerpDouble(88.0, 6.0, curvedT)!,
                      child: widget.tertiaryAction!,
                    ),
                  if (widget.primaryAction != null)
                    Positioned(
                      right: lerpDouble(8.0, 45.0, curvedT)!,
                      top: lerpDouble(8.0, 6.0, curvedT)!,
                      child: widget.primaryAction!,
                    ),
                  if (widget.secondaryAction != null)
                    Positioned(
                      right: 8.0,
                      top: lerpDouble(48.0, 6.0, curvedT)!,
                      child: widget.secondaryAction!,
                    ),
                ],
              ),
            ),
          );
        },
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
        ? RemahColors.onAccent
        : isUpcoming
            ? RemahColors.onDayFill48
            : RemahColors.onDayFill64;
    final dayColor = isUpcoming && !isSelected
        ? RemahColors.onDayFill48
        : RemahColors.onDayFill;

    final scaleFactor = (size / 56.0).clamp(0.45, 1.0);

    return Container(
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
            padding: EdgeInsets.all(3 * scaleFactor),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    weekday,
                    maxLines: 1,
                    style: RemahTypography.caption.copyWith(
                      fontSize: (9.5 * scaleFactor).clamp(6.5, 9.5),
                      height: 1.05,
                      color: weekdayColor,
                    ),
                  ),
                  Text(
                    day,
                    maxLines: 1,
                    style: RemahTypography.number.copyWith(
                      fontSize: (15.5 * scaleFactor).clamp(10.0, 15.5),
                      height: 1.1,
                      color: dayColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (overGoal)
            Positioned(
              bottom: 3 * scaleFactor,
              child: Container(
                width: 3.5,
                height: 3.5,
                decoration: const BoxDecoration(
                  color: RemahColors.onDayFill,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Crisp circular flag icon (Indonesia / UK English) for the top-right language toggle.
class CircularFlagToggle extends StatelessWidget {
  const CircularFlagToggle({
    super.key,
    required this.isIndonesian,
    required this.onTap,
    this.size = 22,
  });

  final bool isIndonesian;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RemahTapScale(
      onTap: onTap,
      haptic: true,
      child: Tooltip(
        message: isIndonesian ? 'Switch to English' : 'Ganti ke Bahasa Indonesia',
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: RemahColors.text.withValues(alpha: 0.45),
                width: 1.2,
              ),
            ),
            child: ClipOval(
              child: CustomPaint(
                painter: _CircularFlagPainter(isIndonesian: isIndonesian),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircularFlagPainter extends CustomPainter {
  const _CircularFlagPainter({required this.isIndonesian});

  final bool isIndonesian;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (isIndonesian) {
      // Indonesia: Merah Putih (muted earthy red + crisp off-white)
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h / 2),
        Paint()..color = const Color(0xFFC83E3B),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, h / 2, w, h / 2),
        Paint()..color = const Color(0xFFF6F4ED),
      );
    } else {
      // English (UK Union Jack, clean & legible at 22px)
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = const Color(0xFF284678),
      );
      final whiteDiag = Paint()
        ..color = const Color(0xFFF6F4ED)
        ..strokeWidth = w * 0.16;
      canvas.drawLine(Offset.zero, Offset(w, h), whiteDiag);
      canvas.drawLine(Offset(w, 0), Offset(0, h), whiteDiag);

      final redDiag = Paint()
        ..color = const Color(0xFFC83E3B)
        ..strokeWidth = w * 0.07;
      canvas.drawLine(Offset.zero, Offset(w, h), redDiag);
      canvas.drawLine(Offset(w, 0), Offset(0, h), redDiag);

      // White cross
      canvas.drawRect(
        Rect.fromLTWH(w * 0.36, 0, w * 0.28, h),
        Paint()..color = const Color(0xFFF6F4ED),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, h * 0.36, w, h * 0.28),
        Paint()..color = const Color(0xFFF6F4ED),
      );
      // Red cross
      canvas.drawRect(
        Rect.fromLTWH(w * 0.42, 0, w * 0.16, h),
        Paint()..color = const Color(0xFFC83E3B),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, h * 0.42, w, h * 0.16),
        Paint()..color = const Color(0xFFC83E3B),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CircularFlagPainter oldDelegate) =>
      oldDelegate.isIndonesian != isIndonesian;
}
