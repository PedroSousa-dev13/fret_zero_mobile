import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/music_theory.dart';
import '../models/tuning.dart';
import '../theme/app_theme.dart';

/// Keep every string reachable, even on a narrow phone. The model stores
/// strings low to high, while string numbers run from the treble end.
class StringStrip extends StatelessWidget {
  const StringStrip({
    super.key,
    required this.tuning,
    required this.notation,
    required this.pinnedIndex,
    required this.highlightedIndex,
    required this.inTuneIndex,
    required this.tunedIndices,
    required this.onSelected,
    this.compact = false,
  });

  final Tuning tuning;
  final Notation notation;
  final int? pinnedIndex;
  final int? highlightedIndex;
  final int? inTuneIndex;

  /// Strings already tuned in manual (pinned) mode; each gets a green square.
  final Set<int> tunedIndices;
  final ValueChanged<int?> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final count = tuning.stringCount + 1;
    const gap = 5.0;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final minWidth =
        (notation == Notation.solfege ? 52.0 : 42.0) * scale.clamp(1.0, 1.65);
    return LayoutBuilder(
      builder: (context, constraints) {
        final capacity = math.max(
          1,
          ((constraints.maxWidth + gap) / (minWidth + gap)).floor(),
        );
        // On phone-sized screens, keep enough vertical room for the pitch
        // and scale. Long solfege labels fit within the individual keys.
        final maxRows = constraints.maxWidth >= 280 ? 2 : count;
        final rows = math.min(maxRows, (count / capacity).ceil());
        final columns = (count / rows).ceil();
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = -1; i < tuning.stringCount; i++)
              SizedBox(
                width: width,
                height: compact ? 52 : 58 + 14 * (scale.clamp(1, 2) - 1),
                child: _StringKey(
                  index: i,
                  number: i == -1 ? null : tuning.stringCount - i,
                  label: i == -1
                      ? 'Auto'
                      : MusicTheory.nameForMidi(
                          tuning.stringMidis[i],
                          notation,
                        ),
                  selected: i == -1 ? pinnedIndex == null : pinnedIndex == i,
                  highlighted: highlightedIndex == i,
                  inTune: inTuneIndex == i,
                  tuned: tunedIndices.contains(i),
                  onTap: () => onSelected(i == -1 ? null : i),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StringKey extends StatelessWidget {
  const _StringKey({
    required this.index,
    required this.number,
    required this.label,
    required this.selected,
    required this.highlighted,
    required this.inTune,
    required this.tuned,
    required this.onTap,
  });

  final int index;
  final int? number;
  final String label;
  final bool selected;
  final bool highlighted;
  final bool inTune;
  final bool tuned;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final border = inTune
        ? AppColors.inTune
        : selected
        ? AppColors.active
        : highlighted
        ? AppColors.textSecondary
        : AppColors.surfaceBorder;
    final ink = selected
        ? AppColors.onActive
        : inTune
        ? AppColors.inTune
        : AppColors.textPrimary;
    final secondary = selected ? AppColors.onActive : AppColors.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: number == null
          ? 'Automático'
          : 'Corda $number, $label${tuned ? ', afinada' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        animationDuration: Duration.zero,
        color: selected ? AppColors.active : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: border, width: inTune ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (number == null)
                    Icon(Icons.center_focus_strong, size: 15, color: secondary)
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$number',
                          style: AppTypography.mono(
                            fontSize: 11,
                            height: 1.25,
                            color: secondary,
                          ),
                        ),
                        if (tuned) ...[
                          const SizedBox(width: 4),
                          Container(
                            key: ValueKey('tuned-indicator-$index'),
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: AppColors.inTune,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ],
                      ],
                    ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: number == null ? 13 : 15,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      color: ink,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
