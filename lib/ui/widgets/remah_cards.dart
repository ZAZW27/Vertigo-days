import 'package:flutter/material.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

class RemahSurfaceCard extends StatelessWidget {
  const RemahSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(RemahSpacing.cardRadius),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return RemahTapScale(
      onTap: onTap,
      scale: 0.985,
      child: content,
    );
  }
}

class RemahPageHeader extends StatelessWidget {
  const RemahPageHeader({
    super.key,
    required this.title,
    this.showBack = true,
    this.trailing,
  });

  final String title;
  final bool showBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          if (showBack) ...[
            RemahTapScale(
              onTap: () => Navigator.of(context).maybePop(),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.chevron_left_rounded,
                  size: 26,
                  color: RemahColors.text,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(title, style: RemahTypography.title),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class RemahProgressBar extends StatelessWidget {
  const RemahProgressBar({
    super.key,
    required this.progress,
    this.height = 4,
  });

  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: RemahColors.onSurface14,
        borderRadius: BorderRadius.circular(height / 2),
      ),
      alignment: Alignment.centerLeft,
      child: AnimatedFractionallySizedBox(
        duration: RemahMotion.slow,
        curve: RemahMotion.easeOut,
        widthFactor: clamped,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: RemahColors.accent,
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
      ),
    );
  }
}

class RemahNutrientChip extends StatelessWidget {
  const RemahNutrientChip({
    super.key,
    required this.label,
    this.highlighted = false,
    this.onGoldSurface = false,
  });

  final String label;
  final bool highlighted;
  final bool onGoldSurface;

  @override
  Widget build(BuildContext context) {
    final bg = onGoldSurface
        ? (highlighted
            ? RemahColors.text
            : RemahColors.text.withValues(alpha: 0.13))
        : (highlighted ? RemahColors.accent : RemahColors.onSurface10);
    final fg = onGoldSurface
        ? (highlighted ? RemahColors.onSurface : RemahColors.text)
        : (highlighted ? RemahColors.text : RemahColors.onSurface);

    return AnimatedContainer(
      duration: RemahMotion.fast,
      curve: RemahMotion.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(RemahSpacing.chipRadius),
      ),
      child: Text(
        label,
        style: RemahTypography.caption.copyWith(
          color: fg,
          fontWeight:
              onGoldSurface && highlighted ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

class RemahPrimaryButton extends StatelessWidget {
  const RemahPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return RemahTapScale(
      onTap: onPressed,
      haptic: true,
      child: SizedBox(
        width: double.infinity,
        child: IgnorePointer(
          child: ElevatedButton(
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: RemahColors.accent,
              foregroundColor: RemahColors.text,
              disabledBackgroundColor: RemahColors.onSurface14,
              disabledForegroundColor: RemahColors.onSurface40,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RemahSpacing.buttonRadius),
              ),
              textStyle: RemahTypography.bodyStrong,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

class RemahSecondaryButton extends StatelessWidget {
  const RemahSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return RemahTapScale(
      onTap: onPressed,
      haptic: true,
      child: SizedBox(
        width: double.infinity,
        child: IgnorePointer(
          child: OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: RemahColors.onSurface,
              side: const BorderSide(color: RemahColors.onSurface40),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RemahSpacing.buttonRadius),
              ),
              textStyle: RemahTypography.bodyStrong,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

class RemahToggle extends StatelessWidget {
  const RemahToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return RemahTapScale(
      onTap: () => onChanged(!value),
      haptic: true,
      scale: 0.94,
      child: AnimatedContainer(
        duration: RemahMotion.fast,
        curve: RemahMotion.easeOut,
        width: 46,
        height: 26,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? RemahColors.accent : RemahColors.onSurface14,
          borderRadius: BorderRadius.circular(13),
        ),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: AnimatedContainer(
          duration: RemahMotion.fast,
          curve: RemahMotion.easeOut,
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: value ? RemahColors.text : RemahColors.onSurface72,
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}

class RemahSearchField extends StatelessWidget {
  const RemahSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.search_rounded,
            size: 20,
            color: RemahColors.onSurface72,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
              cursorColor: RemahColors.accent,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: RemahTypography.body.copyWith(
                  color: RemahColors.onSurface72,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RemahInputTile extends StatelessWidget {
  const RemahInputTile({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: RemahColors.onSurface10,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: RemahTypography.caption),
          const SizedBox(height: 2),
          Text(value, style: RemahTypography.bodyStrong),
        ],
      ),
    );
    if (onTap == null) return box;
    return RemahTapScale(onTap: onTap, child: box);
  }
}

class RemahSegmentedControl extends StatelessWidget {
  const RemahSegmentedControl({
    super.key,
    required this.options,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final count = options.length;
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * selectedIndex / (count - 1));
    return Container(
      height: 40,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: RemahColors.dayFill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          // Smooth sliding gold pill
          AnimatedAlign(
            duration: RemahMotion.medium,
            curve: RemahMotion.easeOut,
            alignment: Alignment(alignX, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / count,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: RemahColors.accent,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Row(
            children: List.generate(count, (index) {
              final selected = index == selectedIndex;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(index),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: RemahMotion.fast,
                      style: RemahTypography.label.copyWith(
                        color: selected ? RemahColors.text : RemahColors.text64,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      child: Text(options[index]),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
