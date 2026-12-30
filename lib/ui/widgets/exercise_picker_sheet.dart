import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remah/core/services/exercise_parser.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

enum ExerciseIconKind {
  running,
  walking,
  cycling,
  swimming,
  barbell,
  dumbbell,
  squat,
  pushup,
  pullup,
  plank,
}

class _ExercisePreset {
  const _ExercisePreset({
    required this.id,
    required this.name,
    required this.category, // 'cardio' | 'strength'
    required this.icon,
    required this.met,
    this.avgPaceMinPerKm,
    this.defaultWeightKg,
    this.isWeighted = false,
  });

  final String id;
  final String name;
  final String category;
  final ExerciseIconKind icon;
  final double met;
  final double? avgPaceMinPerKm;
  final double? defaultWeightKg;
  final bool isWeighted;
}

const List<_ExercisePreset> _kExercisePresets = [
  // Cardio (distance km + pace min/km)
  _ExercisePreset(
    id: 'running',
    name: 'Running',
    category: 'cardio',
    icon: ExerciseIconKind.running,
    met: 9.8,
    avgPaceMinPerKm: 6.0,
  ),
  _ExercisePreset(
    id: 'walking',
    name: 'Walking',
    category: 'cardio',
    icon: ExerciseIconKind.walking,
    met: 3.5,
    avgPaceMinPerKm: 12.0,
  ),
  _ExercisePreset(
    id: 'cycling',
    name: 'Cycling',
    category: 'cardio',
    icon: ExerciseIconKind.cycling,
    met: 7.5,
    avgPaceMinPerKm: 3.0,
  ),
  _ExercisePreset(
    id: 'swimming',
    name: 'Swimming',
    category: 'cardio',
    icon: ExerciseIconKind.swimming,
    met: 8.0,
    avgPaceMinPerKm: 25.0,
  ),
  // Strength (reps × sets, optional load kg)
  _ExercisePreset(
    id: 'pushups',
    name: 'Push ups',
    category: 'strength',
    icon: ExerciseIconKind.pushup,
    met: 5.0,
  ),
  _ExercisePreset(
    id: 'pullups',
    name: 'Pull ups',
    category: 'strength',
    icon: ExerciseIconKind.pullup,
    met: 6.0,
  ),
  _ExercisePreset(
    id: 'curls',
    name: 'Bicep curls',
    category: 'strength',
    icon: ExerciseIconKind.dumbbell,
    met: 4.5,
    defaultWeightKg: 6.0,
    isWeighted: true,
  ),
  _ExercisePreset(
    id: 'laterals',
    name: 'Lateral raises',
    category: 'strength',
    icon: ExerciseIconKind.dumbbell,
    met: 4.5,
    defaultWeightKg: 5.0,
    isWeighted: true,
  ),
  _ExercisePreset(
    id: 'bench',
    name: 'Bench press',
    category: 'strength',
    icon: ExerciseIconKind.barbell,
    met: 5.0,
    defaultWeightKg: 40.0,
    isWeighted: true,
  ),
  _ExercisePreset(
    id: 'deadlift',
    name: 'Deadlift',
    category: 'strength',
    icon: ExerciseIconKind.barbell,
    met: 6.0,
    defaultWeightKg: 60.0,
    isWeighted: true,
  ),
  _ExercisePreset(
    id: 'squats',
    name: 'Squats',
    category: 'strength',
    icon: ExerciseIconKind.squat,
    met: 5.0,
    defaultWeightKg: 20.0,
    isWeighted: true,
  ),
  _ExercisePreset(
    id: 'plank',
    name: 'Sit ups / Core',
    category: 'strength',
    icon: ExerciseIconKind.plank,
    met: 4.2,
  ),
];

class ExercisePickerResult {
  const ExercisePickerResult({
    required this.rawText,
    required this.items,
  });

  final String rawText;
  final List<ParsedExerciseItem> items;
}

Future<ExercisePickerResult?> showExercisePickerSheet(
  BuildContext context, {
  required double bodyWeightKg,
}) {
  return showModalBottomSheet<ExercisePickerResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _ExercisePickerSheet(bodyWeightKg: bodyWeightKg),
  );
}

class _ExerciseRowState {
  _ExerciseRowState({
    required this.preset,
    double? weightKg,
  })  : topCtrl = TextEditingController(text: '0'),
        bottomCtrl = TextEditingController(text: '0'),
        weightKg = weightKg ?? preset.defaultWeightKg;

  final _ExercisePreset preset;
  final TextEditingController topCtrl;
  final TextEditingController bottomCtrl;
  double topValue = 0; // reps (strength) or km (cardio)
  double bottomValue = 0; // sets (strength) or pace min/km (cardio)
  double? weightKg;

  bool get isSelected => topValue > 0;

  double estimatedKcal(double bodyWeightKg) {
    if (!isSelected) return 0;
    final safeKg = bodyWeightKg > 20 ? bodyWeightKg : 70.0;
    if (preset.category == 'cardio') {
      final pace = bottomValue > 0
          ? bottomValue
          : (preset.avgPaceMinPerKm ?? 6.0);
      final minutes = topValue * pace;
      return (preset.met * safeKg * (minutes / 60.0)).roundToDouble();
    } else {
      final reps = topValue.round().clamp(1, 999);
      final sets = (bottomValue >= 1 ? bottomValue.round() : 1).clamp(1, 99);
      final estMinutes = ((sets * reps * 3.0) + (sets * 60.0)) / 60.0;
      return (preset.met * safeKg * (estMinutes / 60.0)).roundToDouble();
    }
  }

  ParsedExerciseItem toParsedItem(double bodyWeightKg) {
    final safeKg = bodyWeightKg > 20 ? bodyWeightKg : 70.0;
    if (preset.category == 'cardio') {
      final pace = bottomValue > 0
          ? bottomValue
          : (preset.avgPaceMinPerKm ?? 6.0);
      final minutes = topValue * pace;
      final kcal = (preset.met * safeKg * (minutes / 60.0)).roundToDouble();
      final kmLabel = topValue == topValue.roundToDouble()
          ? '${topValue.round()} km'
          : '${topValue.toStringAsFixed(1)} km';
      return ParsedExerciseItem(
        exerciseName: '${preset.name} ($kmLabel)',
        category: 'cardio',
        durationMinutes: minutes,
        metValue: preset.met,
        estimatedKcal: kcal,
      );
    } else {
      final reps = topValue.round().clamp(1, 999);
      final sets = (bottomValue >= 1 ? bottomValue.round() : 1).clamp(1, 99);
      final estMinutes = ((sets * reps * 3.0) + (sets * 60.0)) / 60.0;
      final kcal = (preset.met * safeKg * (estMinutes / 60.0)).roundToDouble();
      return ParsedExerciseItem(
        exerciseName: preset.name,
        category: 'strength',
        durationMinutes: estMinutes,
        metValue: preset.met,
        estimatedKcal: kcal,
        weightKg: preset.isWeighted ? weightKg : null,
        sets: sets,
        reps: reps,
      );
    }
  }

  void dispose() {
    topCtrl.dispose();
    bottomCtrl.dispose();
  }
}

class _ExercisePickerSheet extends StatefulWidget {
  const _ExercisePickerSheet({required this.bodyWeightKg});

  final double bodyWeightKg;

  @override
  State<_ExercisePickerSheet> createState() => _ExercisePickerSheetState();
}

class _ExercisePickerSheetState extends State<_ExercisePickerSheet> {
  late final List<_ExerciseRowState> _rows;
  String _filter = 'all'; // 'all' | 'cardio' | 'strength'

  @override
  void initState() {
    super.initState();
    _rows = _kExercisePresets.map((p) => _ExerciseRowState(preset: p)).toList();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  List<_ExerciseRowState> get _visibleRows {
    if (_filter == 'all') return _rows;
    return _rows.where((r) => r.preset.category == _filter).toList();
  }

  List<_ExerciseRowState> get _selectedRows =>
      _rows.where((r) => r.isSelected).toList();

  double get _totalKcal => _selectedRows.fold(
        0.0,
        (sum, r) => sum + r.estimatedKcal(widget.bodyWeightKg),
      );

  String _formatNum(double v, {bool allowDecimal = false}) {
    if (!allowDecimal || v == v.roundToDouble()) {
      return v.round().toString();
    }
    return v.toStringAsFixed(1);
  }

  void _setTop(_ExerciseRowState row, double next, {bool syncText = true}) {
    final clamped = next.clamp(0.0, 999.0);
    setState(() {
      row.topValue = clamped;
      if (syncText) {
        row.topCtrl.text =
            _formatNum(clamped, allowDecimal: row.preset.category == 'cardio');
        row.topCtrl.selection =
            TextSelection.collapsed(offset: row.topCtrl.text.length);
      }
      if (clamped >= 1 && row.bottomValue == 0) {
        final autoBottom = row.preset.category == 'cardio'
            ? (row.preset.avgPaceMinPerKm ?? 6.0)
            : 1.0;
        row.bottomValue = autoBottom;
        row.bottomCtrl.text = _formatNum(
          autoBottom,
          allowDecimal: row.preset.category == 'cardio',
        );
      } else if (clamped == 0 && row.bottomValue > 0) {
        row.bottomValue = 0;
        row.bottomCtrl.text = '0';
      }
    });
  }

  void _setBottom(_ExerciseRowState row, double next, {bool syncText = true}) {
    final minVal = row.topValue >= 1 && row.preset.category == 'strength'
        ? 1.0
        : 0.0;
    final clamped = next.clamp(minVal, 99.0);
    setState(() {
      row.bottomValue = clamped;
      if (syncText) {
        row.bottomCtrl.text =
            _formatNum(clamped, allowDecimal: row.preset.category == 'cardio');
        row.bottomCtrl.selection =
            TextSelection.collapsed(offset: row.bottomCtrl.text.length);
      }
    });
  }

  Future<void> _editWeight(_ExerciseRowState row) async {
    final updated = await showDialog<double>(
      context: context,
      builder: (_) => _QuickLoadDialog(
        title: '${row.preset.name} load (kg)',
        initialKg: row.weightKg ?? 0,
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        row.weightKg = updated > 0 ? updated : null;
      });
    }
  }

  bool _submitted = false;

  void _submit() {
    if (_submitted) return;
    final selected = _selectedRows;
    if (selected.isEmpty) return;
    _submitted = true;
    HapticFeedback.mediumImpact();
    final items =
        selected.map((r) => r.toParsedItem(widget.bodyWeightKg)).toList();
    final parts = selected.map((r) {
      if (r.preset.category == 'cardio') {
        final km = _formatNum(r.topValue, allowDecimal: true);
        return '${r.preset.name} ${km}km';
      }
      final reps = r.topValue.round();
      final sets = (r.bottomValue >= 1 ? r.bottomValue.round() : 1);
      final w = r.preset.isWeighted && (r.weightKg ?? 0) > 0
          ? ' ${_formatNum(r.weightKg!, allowDecimal: true)}kg'
          : '';
      return '${r.preset.name}$w $reps×$sets';
    });
    Navigator.of(context).pop(
      ExercisePickerResult(
        rawText: parts.join(', '),
        items: items,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedCount = _selectedRows.length;
    final totalKcal = _totalKcal.round();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
      ),
      decoration: const BoxDecoration(
        color: RemahColors.bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: RemahColors.text.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Workout',
                            style: RemahTypography.title.copyWith(fontSize: 20),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tap + / − or type numbers directly',
                            style: RemahTypography.caption.copyWith(
                              color: RemahColors.text64,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: RemahColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    _FilterPill(
                      label: 'All',
                      selected: _filter == 'all',
                      onTap: () => setState(() => _filter = 'all'),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Cardio',
                      selected: _filter == 'cardio',
                      onTap: () => setState(() => _filter = 'cardio'),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Strength',
                      selected: _filter == 'strength',
                      onTap: () => setState(() => _filter = 'strength'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: _visibleRows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final row = _visibleRows[index];
                    return _ExercisePresetCard(
                      row: row,
                      bodyWeightKg: widget.bodyWeightKg,
                      onStepTop: (delta) {
                        HapticFeedback.selectionClick();
                        _setTop(row, row.topValue + delta);
                      },
                      onTypeTop: (val) => _setTop(row, val, syncText: false),
                      onStepBottom: (delta) {
                        HapticFeedback.selectionClick();
                        _setBottom(row, row.bottomValue + delta);
                      },
                      onTypeBottom: (val) =>
                          _setBottom(row, val, syncText: false),
                      onTapWeight: row.preset.isWeighted
                          ? () => _editWeight(row)
                          : null,
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: RemahColors.bg,
                  border: Border(
                    top: BorderSide(
                      color: RemahColors.text.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: RemahTapScale(
                  onTap: selectedCount > 0 ? _submit : null,
                  child: AnimatedOpacity(
                    duration: RemahMotion.fast,
                    opacity: selectedCount > 0 ? 1.0 : 0.45,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: RemahColors.accent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        selectedCount == 0
                            ? 'Add exercises above'
                            : selectedCount == 1
                                ? 'Log Workout · ~$totalKcal kcal'
                                : 'Log $selectedCount exercises · ~$totalKcal kcal',
                        style: RemahTypography.bodyStrong.copyWith(
                          color: RemahColors.text,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RemahTapScale(
      onTap: onTap,
      haptic: true,
      child: AnimatedContainer(
        duration: RemahMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? RemahColors.accent : RemahColors.dayFill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: RemahTypography.label.copyWith(
            color: RemahColors.text,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ExercisePresetCard extends StatelessWidget {
  const _ExercisePresetCard({
    required this.row,
    required this.bodyWeightKg,
    required this.onStepTop,
    required this.onTypeTop,
    required this.onStepBottom,
    required this.onTypeBottom,
    this.onTapWeight,
  });

  final _ExerciseRowState row;
  final double bodyWeightKg;
  final ValueChanged<double> onStepTop;
  final ValueChanged<double> onTypeTop;
  final ValueChanged<double> onStepBottom;
  final ValueChanged<double> onTypeBottom;
  final VoidCallback? onTapWeight;

  String _descriptionText() {
    final safeKg = bodyWeightKg > 20 ? bodyWeightKg : 70.0;
    final p = row.preset;
    if (row.isSelected) {
      final kcal = row.estimatedKcal(safeKg).round();
      if (p.category == 'cardio') {
        final pace = row.bottomValue > 0
            ? row.bottomValue
            : (p.avgPaceMinPerKm ?? 6.0);
        final mins = (row.topValue * pace).round();
        return 'Likely burns ~$kcal kcal · ~$mins min';
      } else {
        final reps = row.topValue.round();
        final sets = (row.bottomValue >= 1 ? row.bottomValue.round() : 1);
        return 'Likely burns ~$kcal kcal · $reps × $sets';
      }
    }

    if (p.category == 'cardio') {
      final pace = p.avgPaceMinPerKm ?? 6.0;
      final kcalPerKm = (p.met * safeKg * (pace / 60.0)).round();
      return '~$kcalPerKm kcal/km · avg ${pace.toStringAsFixed(0)} min/km';
    } else {
      // 1 set of 10 reps (~30s work + 60s rest = 1.5 min)
      final kcalPerSet = (p.met * safeKg * (1.5 / 60.0)).round();
      return '~$kcalPerSet kcal per set of 10 reps';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCardio = row.preset.category == 'cardio';
    final selected = row.isSelected;

    return AnimatedOpacity(
      duration: RemahMotion.medium,
      curve: RemahMotion.easeOut,
      opacity: selected ? 1.0 : 0.78,
      child: AnimatedContainer(
        duration: RemahMotion.medium,
        curve: RemahMotion.easeOut,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          color: RemahColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected
                ? RemahColors.accent
                : Colors.transparent,
            width: 1.4,
          ),
        ),
        child: Row(
          children: [
            // Left: uniform icon + name + smaller calorie description
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      ExerciseGlyph(
                        kind: row.preset.icon,
                        color: selected
                            ? RemahColors.accent
                            : RemahColors.onSurface,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          row.preset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RemahTypography.bodyStrong.copyWith(
                            color: RemahColors.onSurface,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (onTapWeight != null) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: onTapWeight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: RemahColors.onSurface14,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              row.weightKg != null && row.weightKg! > 0
                                  ? '${row.weightKg == row.weightKg!.roundToDouble() ? row.weightKg!.round() : row.weightKg!.toStringAsFixed(1)} kg'
                                  : 'BW',
                              style: RemahTypography.caption.copyWith(
                                color: RemahColors.onSurface,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _descriptionText(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RemahTypography.caption.copyWith(
                      color: selected
                          ? RemahColors.accent
                          : RemahColors.onSurface72,
                      fontSize: 11.5,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Connector symbol ("×" for reps×sets, "@" for km @ min/km)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                isCardio ? '@' : '×',
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.onSurface72,
                  fontSize: 15,
                ),
              ),
            ),
            // Right: two stacked - [ number ] + steppers (keyboard editable)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CompactStepperRow(
                  controller: row.topCtrl,
                  unitHint: isCardio ? 'km' : 'reps',
                  allowDecimal: isCardio,
                  onDecrement: () => onStepTop(isCardio ? -1.0 : -1.0),
                  onIncrement: () => onStepTop(isCardio ? 1.0 : 1.0),
                  onSubmittedOrChanged: onTypeTop,
                ),
                const SizedBox(height: 6),
                _CompactStepperRow(
                  controller: row.bottomCtrl,
                  unitHint: isCardio ? 'm/km' : 'sets',
                  allowDecimal: isCardio,
                  onDecrement: () => onStepBottom(isCardio ? -0.5 : -1.0),
                  onIncrement: () => onStepBottom(isCardio ? 0.5 : 1.0),
                  onSubmittedOrChanged: onTypeBottom,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactStepperRow extends StatelessWidget {
  const _CompactStepperRow({
    required this.controller,
    required this.unitHint,
    required this.allowDecimal,
    required this.onDecrement,
    required this.onIncrement,
    required this.onSubmittedOrChanged,
  });

  final TextEditingController controller;
  final String unitHint;
  final bool allowDecimal;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final ValueChanged<double> onSubmittedOrChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _GoldStepButton(icon: Icons.remove_rounded, onTap: onDecrement),
        SizedBox(
          width: 44,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: allowDecimal,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(allowDecimal ? r'[0-9.,]' : r'[0-9]'),
                  ),
                ],
                style: RemahTypography.bodyStrong.copyWith(
                  color: RemahColors.onSurface,
                  fontSize: 16,
                  height: 1.05,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 2),
                  border: InputBorder.none,
                  filled: false,
                ),
                onTap: () {
                  if (controller.text == '0') {
                    controller.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: controller.text.length,
                    );
                  }
                },
                onChanged: (text) {
                  final parsed =
                      double.tryParse(text.trim().replaceAll(',', '.')) ?? 0.0;
                  onSubmittedOrChanged(parsed);
                },
              ),
              Text(
                unitHint,
                style: RemahTypography.caption.copyWith(
                  color: RemahColors.onSurface72.withValues(alpha: 0.72),
                  fontSize: 9,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
        _GoldStepButton(icon: Icons.add_rounded, onTap: onIncrement),
      ],
    );
  }
}

class _GoldStepButton extends StatelessWidget {
  const _GoldStepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 26,
        height: 26,
        decoration: const BoxDecoration(
          color: RemahColors.accent,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 16,
          color: RemahColors.text,
        ),
      ),
    );
  }
}

class _QuickLoadDialog extends StatefulWidget {
  const _QuickLoadDialog({required this.title, required this.initialKg});

  final String title;
  final double initialKg;

  @override
  State<_QuickLoadDialog> createState() => _QuickLoadDialogState();
}

class _QuickLoadDialogState extends State<_QuickLoadDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.initialKg > 0 ? widget.initialKg.toStringAsFixed(0) : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: RemahColors.surface,
      title: Text(
        widget.title,
        style: RemahTypography.title.copyWith(
          color: RemahColors.onSurface,
          fontSize: 17,
        ),
      ),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: RemahTypography.body.copyWith(color: RemahColors.onSurface),
        decoration: const InputDecoration(
          hintText: '0 for bodyweight',
          suffixText: 'kg',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: TextStyle(color: RemahColors.onSurface72),
          ),
        ),
        TextButton(
          onPressed: () {
            final v =
                double.tryParse(_ctrl.text.trim().replaceAll(',', '.')) ?? 0;
            Navigator.of(context).pop(v);
          },
          child: const Text(
            'Save',
            style: TextStyle(color: RemahColors.accent),
          ),
        ),
      ],
    );
  }
}

/// Uniform minimalist 1.7px stroke icons matching Vertigo's clean outline style.
class ExerciseGlyph extends StatelessWidget {
  const ExerciseGlyph({
    super.key,
    required this.kind,
    required this.color,
    this.size = 20,
  });

  final ExerciseIconKind kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ExerciseGlyphPainter(kind: kind, color: color),
      ),
    );
  }
}

class _ExerciseGlyphPainter extends CustomPainter {
  const _ExerciseGlyphPainter({required this.kind, required this.color});

  final ExerciseIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    switch (kind) {
      case ExerciseIconKind.running:
        // Running legs (stride)
        final backLeg = Path()
          ..moveTo(w * 0.48, h * 0.28)
          ..lineTo(w * 0.34, h * 0.56)
          ..lineTo(w * 0.16, h * 0.68);
        final frontLeg = Path()
          ..moveTo(w * 0.50, h * 0.28)
          ..lineTo(w * 0.68, h * 0.52)
          ..lineTo(w * 0.80, h * 0.84);
        canvas.drawPath(backLeg, p);
        canvas.drawPath(frontLeg, p);
        canvas.drawLine(Offset(w * 0.76, h * 0.84), Offset(w * 0.88, h * 0.84), p);
        break;

      case ExerciseIconKind.walking:
        // Walking legs
        final l1 = Path()
          ..moveTo(w * 0.50, h * 0.22)
          ..lineTo(w * 0.36, h * 0.58)
          ..lineTo(w * 0.28, h * 0.86);
        final l2 = Path()
          ..moveTo(w * 0.50, h * 0.22)
          ..lineTo(w * 0.62, h * 0.56)
          ..lineTo(w * 0.72, h * 0.86);
        canvas.drawPath(l1, p);
        canvas.drawPath(l2, p);
        break;

      case ExerciseIconKind.cycling:
        // Minimalist bicycle
        canvas.drawCircle(Offset(w * 0.26, h * 0.70), w * 0.18, p);
        canvas.drawCircle(Offset(w * 0.74, h * 0.70), w * 0.18, p);
        final frame = Path()
          ..moveTo(w * 0.26, h * 0.70)
          ..lineTo(w * 0.48, h * 0.42)
          ..lineTo(w * 0.74, h * 0.70)
          ..moveTo(w * 0.48, h * 0.42)
          ..lineTo(w * 0.54, h * 0.70);
        canvas.drawPath(frame, p);
        break;

      case ExerciseIconKind.swimming:
        // Water waves
        final wave1 = Path()
          ..moveTo(w * 0.12, h * 0.46)
          ..quadraticBezierTo(w * 0.31, h * 0.32, w * 0.50, h * 0.46)
          ..quadraticBezierTo(w * 0.69, h * 0.60, w * 0.88, h * 0.46);
        final wave2 = Path()
          ..moveTo(w * 0.12, h * 0.72)
          ..quadraticBezierTo(w * 0.31, h * 0.58, w * 0.50, h * 0.72)
          ..quadraticBezierTo(w * 0.69, h * 0.86, w * 0.88, h * 0.72);
        canvas.drawPath(wave1, p);
        canvas.drawPath(wave2, p);
        break;

      case ExerciseIconKind.barbell:
        // Heavy barbell with double plates
        canvas.drawLine(Offset(w * 0.08, h * 0.50), Offset(w * 0.92, h * 0.50), p);
        canvas.drawLine(Offset(w * 0.18, h * 0.28), Offset(w * 0.18, h * 0.72), p);
        canvas.drawLine(Offset(w * 0.27, h * 0.22), Offset(w * 0.27, h * 0.78), p);
        canvas.drawLine(Offset(w * 0.73, h * 0.22), Offset(w * 0.73, h * 0.78), p);
        canvas.drawLine(Offset(w * 0.82, h * 0.28), Offset(w * 0.82, h * 0.72), p);
        break;

      case ExerciseIconKind.dumbbell:
        // Compact dumbbell
        canvas.drawLine(Offset(w * 0.30, h * 0.50), Offset(w * 0.70, h * 0.50), p);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.16, h * 0.28, w * 0.14, h * 0.44),
            const Radius.circular(2.5),
          ),
          p,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.70, h * 0.28, w * 0.14, h * 0.44),
            const Radius.circular(2.5),
          ),
          p,
        );
        break;

      case ExerciseIconKind.squat:
        // Minimalist squat figure
        canvas.drawCircle(Offset(w * 0.54, h * 0.20), w * 0.09, p);
        final body = Path()
          ..moveTo(w * 0.52, h * 0.30)
          ..lineTo(w * 0.38, h * 0.54)
          ..lineTo(w * 0.64, h * 0.62)
          ..lineTo(w * 0.56, h * 0.86);
        canvas.drawPath(body, p);
        canvas.drawLine(Offset(w * 0.48, h * 0.38), Offset(w * 0.78, h * 0.38), p);
        break;

      case ExerciseIconKind.pushup:
        // Minimalist push-up silhouette
        canvas.drawCircle(Offset(w * 0.78, h * 0.36), w * 0.08, p);
        canvas.drawLine(Offset(w * 0.16, h * 0.66), Offset(w * 0.68, h * 0.44), p);
        canvas.drawLine(Offset(w * 0.68, h * 0.44), Offset(w * 0.68, h * 0.74), p);
        canvas.drawLine(Offset(w * 0.12, h * 0.76), Offset(w * 0.88, h * 0.76), p);
        break;

      case ExerciseIconKind.pullup:
        // Pull-up bar + hanging figure
        canvas.drawLine(Offset(w * 0.14, h * 0.22), Offset(w * 0.86, h * 0.22), p);
        canvas.drawCircle(Offset(w * 0.50, h * 0.38), w * 0.08, p);
        final arms = Path()
          ..moveTo(w * 0.30, h * 0.22)
          ..lineTo(w * 0.36, h * 0.50)
          ..lineTo(w * 0.64, h * 0.50)
          ..lineTo(w * 0.70, h * 0.22);
        canvas.drawPath(arms, p);
        canvas.drawLine(Offset(w * 0.50, h * 0.50), Offset(w * 0.50, h * 0.84), p);
        break;

      case ExerciseIconKind.plank:
        // Core / sit-up V-shape
        canvas.drawCircle(Offset(w * 0.26, h * 0.34), w * 0.08, p);
        final body = Path()
          ..moveTo(w * 0.30, h * 0.44)
          ..lineTo(w * 0.48, h * 0.72)
          ..lineTo(w * 0.70, h * 0.48)
          ..lineTo(w * 0.82, h * 0.74);
        canvas.drawPath(body, p);
        canvas.drawLine(Offset(w * 0.14, h * 0.78), Offset(w * 0.88, h * 0.78), p);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ExerciseGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

/// Shown when an input could reasonably be either food or exercise
/// (e.g. "isotonic for running"). Returns 'food', 'exercise', or null.
Future<String?> showFoodOrExerciseSheet(
  BuildContext context, {
  required String input,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: RemahColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: RemahColors.onSurface40,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Food or exercise?',
              style: RemahTypography.title.copyWith(
                color: RemahColors.onSurface,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '"$input" mentions both a food/drink and an activity. How should Vertigo log it?',
              style: RemahTypography.caption.copyWith(
                color: RemahColors.onSurface72,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('food'),
              style: ElevatedButton.styleFrom(
                backgroundColor: RemahColors.accent,
                foregroundColor: RemahColors.text,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('Log as Food'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop('exercise'),
              style: OutlinedButton.styleFrom(
                foregroundColor: RemahColors.onSurface,
                side: const BorderSide(color: RemahColors.onSurface40),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('Log as Exercise'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Shown for distance-based exercises (to confirm/edit default speed km/h)
/// and for unclear/generic exercise inputs (to pick which activity it was).
Future<ParsedExerciseItem?> showConfirmExerciseSheet(
  BuildContext context, {
  required ParsedExerciseItem item,
  required double bodyWeightKg,
}) {
  return showModalBottomSheet<ParsedExerciseItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: RemahColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _ConfirmExerciseSheet(
      item: item,
      bodyWeightKg: bodyWeightKg,
    ),
  );
}

class _ConfirmExerciseSheet extends StatefulWidget {
  const _ConfirmExerciseSheet({
    required this.item,
    required this.bodyWeightKg,
  });

  final ParsedExerciseItem item;
  final double bodyWeightKg;

  @override
  State<_ConfirmExerciseSheet> createState() => _ConfirmExerciseSheetState();
}

class _ConfirmExerciseSheetState extends State<_ConfirmExerciseSheet> {
  late DistanceActivityOption _selected;
  late final TextEditingController _valueCtrl;

  bool get _isDistance => widget.item.isDistanceBased;

  @override
  void initState() {
    super.initState();
    final lowerName = widget.item.exerciseName.toLowerCase();
    _selected = ExerciseParser.distanceActivities.firstWhere(
      (opt) => lowerName.contains(opt.name.toLowerCase()),
      orElse: () => ExerciseParser.distanceActivities.first,
    );
    if (_isDistance) {
      final initialSpeed = widget.item.needsClarification
          ? _selected.defaultSpeedKmh
          : (widget.item.speedKmh ?? _selected.defaultSpeedKmh);
      _valueCtrl = TextEditingController(text: _fmt(initialSpeed));
    } else {
      _valueCtrl = TextEditingController(
        text: widget.item.durationMinutes.round().toString(),
      );
    }
  }

  @override
  void dispose() {
    _valueCtrl.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  double get _enteredValue =>
      double.tryParse(_valueCtrl.text.trim().replaceAll(',', '.')) ??
      (_isDistance ? _selected.defaultSpeedKmh : 30.0);

  ParsedExerciseItem _buildPreview() {
    final safeKg = widget.bodyWeightKg > 20 ? widget.bodyWeightKg : 70.0;
    if (_isDistance) {
      return ExerciseParser.buildDistanceItem(
        activityName: _selected.name,
        distanceKm: widget.item.distanceKm!,
        speedKmh: _enteredValue > 0.5 ? _enteredValue : _selected.defaultSpeedKmh,
        bodyWeightKg: safeKg,
        metOverride: _selected.met,
      );
    } else {
      final mins = _enteredValue > 0 ? _enteredValue : 30.0;
      final kcal = (_selected.met * safeKg * (mins / 60.0)).roundToDouble();
      return ParsedExerciseItem(
        exerciseName: _selected.name,
        category: 'cardio',
        durationMinutes: mins,
        metValue: _selected.met,
        estimatedKcal: kcal,
      );
    }
  }

  String _formatDuration(double minutes) {
    final totalMin = minutes.round();
    if (totalMin < 60) return '$totalMin min';
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final preview = _buildPreview();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: RemahColors.onSurface40,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.item.needsClarification
                  ? 'Which activity was this?'
                  : 'Confirm speed & duration',
              style: RemahTypography.title.copyWith(
                color: RemahColors.onSurface,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _isDistance
                  ? 'Distance: ${_fmt(widget.item.distanceKm!)} km — adjust speed if needed'
                  : 'Pick the activity and duration to estimate calories burned',
              style: RemahTypography.caption.copyWith(
                color: RemahColors.onSurface72,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ExerciseParser.distanceActivities.map((opt) {
                final isSelected = opt.name == _selected.name;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selected = opt;
                      if (_isDistance) {
                        _valueCtrl.text = _fmt(opt.defaultSpeedKmh);
                      }
                    });
                  },
                  child: AnimatedContainer(
                    duration: RemahMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? RemahColors.accent
                          : RemahColors.onSurface14,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      opt.name,
                      style: RemahTypography.label.copyWith(
                        color: isSelected
                            ? RemahColors.text
                            : RemahColors.onSurface,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _valueCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: RemahTypography.bodyStrong.copyWith(
                color: RemahColors.onSurface,
                fontSize: 16,
              ),
              decoration: InputDecoration(
                labelText: _isDistance ? 'Average speed' : 'Duration',
                labelStyle: RemahTypography.label.copyWith(
                  color: RemahColors.onSurface72,
                ),
                suffixText: _isDistance ? 'km/h' : 'min',
                suffixStyle: RemahTypography.label.copyWith(
                  color: RemahColors.onSurface72,
                ),
                filled: true,
                fillColor: RemahColors.onSurface10,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: RemahColors.onSurface10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Est. duration: ${_formatDuration(preview.durationMinutes)}',
                    style: RemahTypography.label.copyWith(
                      color: RemahColors.onSurface,
                    ),
                  ),
                  Text(
                    '~${preview.estimatedKcal.round()} kcal',
                    style: RemahTypography.bodyStrong.copyWith(
                      color: RemahColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(preview),
              style: ElevatedButton.styleFrom(
                backgroundColor: RemahColors.accent,
                foregroundColor: RemahColors.text,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                'Log ${preview.exerciseName} · ~${preview.estimatedKcal.round()} kcal',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
