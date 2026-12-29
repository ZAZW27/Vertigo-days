import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lightweight, zero-dependency animation primitives for Remah.
abstract final class RemahMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 340);

  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeInOut = Curves.easeInOutCubic;
}

/// Smooth fade + subtle slide route for all sub-screens.
class RemahPageRoute<T> extends PageRouteBuilder<T> {
  RemahPageRoute({required WidgetBuilder builder})
      : super(
          transitionDuration: RemahMotion.medium,
          reverseTransitionDuration: const Duration(milliseconds: 200),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: RemahMotion.easeOut,
              reverseCurve: Curves.easeInCubic,
            );
            final slide = Tween<Offset>(
              begin: const Offset(0.05, 0),
              end: Offset.zero,
            ).animate(curved);
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(position: slide, child: child),
            );
          },
        );
}

/// Lightweight tactile press-scale feedback (0.97 on press).
class RemahTapScale extends StatefulWidget {
  const RemahTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.97,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool haptic;

  @override
  State<RemahTapScale> createState() => _RemahTapScaleState();
}

class _RemahTapScaleState extends State<RemahTapScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: () {
        if (widget.haptic) HapticFeedback.selectionClick();
        widget.onTap?.call();
      },
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: RemahMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Smooth directional fade + slide switcher for date changes, numbers, and tabs.
class RemahFadeSlideSwitcher extends StatelessWidget {
  const RemahFadeSlideSwitcher({
    super.key,
    required this.child,
    this.direction = 1,
    this.vertical = false,
  });

  final Widget child;
  final int direction; // +1 forward, -1 backward
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: RemahMotion.medium,
      switchInCurve: RemahMotion.easeOut,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final offset = vertical
            ? Offset(0, 0.14 * direction)
            : Offset(0.06 * direction, 0);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(begin: offset, end: Offset.zero)
                .animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
