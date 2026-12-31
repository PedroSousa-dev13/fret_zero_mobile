import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Compact segmented horizontal input-level meter: up to 20 rectangular
/// segments, 8px tall, lit in solid neutral white over the inactive tick
/// colour. The segment count shrinks automatically on very narrow widths
/// so the meter never overflows.
class MicLevelBar extends StatelessWidget {
  const MicLevelBar({super.key, required this.level, this.segments = 20});

  /// Input level, 0..1.
  final double level;
  final int segments;

  @override
  Widget build(BuildContext context) {
    final clamped = level.clamp(0.0, 1.0).toDouble();
    return ExcludeSemantics(
      child: SizedBox(
        height: 8,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Each segment needs at least 1px plus a 2px gap, except the last.
            final maxByWidth = constraints.hasBoundedWidth
                ? ((constraints.maxWidth + 2) / 3).floor()
                : segments;
            final count = math.max(1, math.min(segments, maxByWidth));
            final lit = (clamped * count).round().clamp(0, count);
            return Row(
              children: [
                for (var i = 0; i < count; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    child: Container(
                      height: 8,
                      color: i < lit
                          ? AppColors.textPrimary
                          : AppColors.tickInactive,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
