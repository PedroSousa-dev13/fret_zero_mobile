import 'package:flutter/material.dart';

import '../models/pitch_reading.dart';
import '../theme/app_theme.dart';

/// The needle tracks sub-tick deviations. The short strip under the zero
/// mark spans the actual tolerance, including settings below five cents.
class CentsScale extends StatelessWidget {
  const CentsScale({
    super.key,
    required this.state,
    required this.cents,
    required this.toleranceCents,
    this.compact = false,
  });

  final TunerState state;
  final double? cents;
  final int toleranceCents;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fontSize = MediaQuery.textScalerOf(
      context,
    ).scale(12).clamp(11.0, 17.0);
    return Semantics(
      label:
          'Escala de afinação. Tolerância de mais ou menos $toleranceCents cents',
      child: SizedBox(
        height: (compact ? 59 : 72) + fontSize,
        width: double.infinity,
        child: CustomPaint(
          painter: _CentsScalePainter(
            state: state,
            cents: cents,
            toleranceCents: toleranceCents,
            fontSize: fontSize,
          ),
        ),
      ),
    );
  }
}

class _CentsScalePainter extends CustomPainter {
  _CentsScalePainter({
    required this.state,
    required this.cents,
    required this.toleranceCents,
    required this.fontSize,
  });

  final TunerState state;
  final double? cents;
  final int toleranceCents;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height - fontSize - 20;
    final margin = fontSize * 1.55;
    final span = size.width - 2 * margin;
    if (span <= 0) return;
    double xFor(num value) => margin + (value + 50) * span / 100;

    final reading =
        cents != null &&
        (state == TunerState.inTune || state == TunerState.outOfTune);
    final inTune = state == TunerState.inTune;
    final color = AppTuningColors.forCents(
      cents,
      inTune: inTune,
      wrongString: false,
    );
    final paint = Paint()..color = AppColors.tickInactive;
    canvas.drawLine(
      Offset(margin, baseline),
      Offset(size.width - margin, baseline),
      paint..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(xFor(-toleranceCents), baseline),
      Offset(xFor(toleranceCents), baseline),
      paint
        ..color = inTune ? AppColors.inTune : AppColors.textDisabled
        ..strokeWidth = 3,
    );

    final value = (cents ?? 0).clamp(-50.0, 50.0);
    for (var tick = -50; tick <= 50; tick += 5) {
      final center = tick == 0;
      final major = tick % 25 == 0;
      final lit =
          reading &&
          (inTune
              ? tick.abs() <= toleranceCents
              : tick * value >= 0 && tick.abs() <= value.abs());
      final height = center
          ? 34.0
          : major
          ? 25.0
          : tick.isEven
          ? 17.0
          : 11.0;
      paint
        ..color = lit
            ? color
            : center
            ? AppColors.textPrimary
            : major
            ? AppColors.textSecondary
            : AppColors.textDisabled
        ..strokeWidth = center
            ? 2.5
            : major
            ? 2
            : 1.5;
      final x = xFor(tick);
      canvas.drawLine(
        Offset(x, baseline - height),
        Offset(x, baseline - 3),
        paint,
      );
      if (!major) continue;
      final label = TextPainter(
        text: TextSpan(
          text: tick > 0 ? '+$tick' : '$tick',
          style: AppTypography.mono(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: center ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(x - label.width / 2, baseline + 9));
      label.dispose();
    }

    if (reading) {
      final x = xFor(value);
      paint
        ..color = color
        ..strokeWidth = 3;
      canvas.drawLine(Offset(x, 12), Offset(x, baseline), paint);
      canvas.drawPath(
        Path()
          ..moveTo(x - 6, 4)
          ..lineTo(x + 6, 4)
          ..lineTo(x, 13)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CentsScalePainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.cents != cents ||
      oldDelegate.toleranceCents != toleranceCents ||
      oldDelegate.fontSize != fontSize;
}
