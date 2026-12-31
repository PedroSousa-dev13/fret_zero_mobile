import 'package:afinador/models/reading_stabilizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('trusted full-quality frames keep the classic smoother response', () {
    final stabilizer = ReadingStabilizer();
    final first = stabilizer.add(
      candidateIndex: 2,
      rawCents: -25,
      confidence: 0.95,
    )!;
    expect(first.cents, -25);
    expect(first.frameApplied, isTrue);

    // Same -25 -> 0 step as CentsSmoother: -25 + 25 * 0.85 = -3.75.
    final step = stabilizer.add(
      candidateIndex: 2,
      rawCents: 0,
      confidence: 0.95,
    )!;
    expect(step.cents, closeTo(-3.75, 1e-12));

    // Small gaps (≤ 1.5 c) use the steady α = 0.2.
    final small = stabilizer.add(
      candidateIndex: 2,
      rawCents: -3,
      confidence: 0.95,
    )!;
    expect(small.cents, closeTo(-3.75 + 0.75 * 0.2, 1e-12));
  });

  test('trusted frames acquire and switch at once, then move damped', () {
    final stabilizer = ReadingStabilizer();
    final first = stabilizer.add(
      candidateIndex: 2,
      rawCents: -25,
      confidence: 0.92,
    )!;
    expect(first.targetIndex, 2);
    expect(first.cents, -25);
    expect(first.frameApplied, isTrue);

    // Same -25 -> 0 gap at 0.92: damped alpha 0.2 * 0.91 = 0.182, capped at
    // farGapCents (6 c) per frame instead of the classic 85 % opening.
    final step = stabilizer.add(
      candidateIndex: 2,
      rawCents: 0,
      confidence: 0.92,
    )!;
    expect(step.frameApplied, isTrue);
    expect(step.cents, closeTo(-25 + 6 * 0.2 * 0.91, 1e-12));

    // A full-quality frame on the same gap still opens like CentsSmoother.
    final full = ReadingStabilizer();
    full.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);
    expect(
      full.add(candidateIndex: 0, rawCents: 40, confidence: 0.95)!.cents,
      closeTo(34, 1e-12),
    );

    // A merely trusted frame switches target immediately.
    final switched = stabilizer.add(
      candidateIndex: 1,
      rawCents: 12,
      confidence: 0.9,
    )!;
    expect(switched.targetIndex, 1);
    expect(switched.cents, 12);
    expect(switched.frameApplied, isTrue);
  });

  test('damped frames cap far gaps at alpha × farGapCents and converge', () {
    final stabilizer = ReadingStabilizer();
    stabilizer.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);

    // Small gap (≤ 6 c) at 0.86: alpha = 0.2 * (0.4 + 0.6 * 0.55) = 0.146.
    const alpha86 = 0.2 * 0.73;
    final near = stabilizer.add(
      candidateIndex: 0,
      rawCents: 3,
      confidence: 0.86,
    )!;
    expect(near.frameApplied, isTrue);
    expect(near.cents, closeTo(3 * alpha86, 1e-12));

    // A +40 c burst at 0.86 only nudges the reading by alpha * 6 c, not 85 %
    // of the gap.
    final burst = stabilizer.add(
      candidateIndex: 0,
      rawCents: 40,
      confidence: 0.86,
    )!;
    expect(burst.frameApplied, isTrue);
    expect(burst.cents, closeTo(9 * alpha86, 1e-12));

    // A sustained real offset still converges without overshoot.
    var previous = burst.cents;
    for (var i = 0; i < 200; i++) {
      final next = stabilizer
          .add(candidateIndex: 0, rawCents: 40, confidence: 0.86)!
          .cents;
      expect(next, greaterThan(previous));
      expect(next - previous, lessThanOrEqualTo(6 * alpha86 + 1e-9));
      expect(next, lessThanOrEqualTo(40));
      previous = next;
    }
    expect(previous, closeTo(40, 0.01));

    // Below qualityFloor the damped alpha keeps its floor (0.2 * 0.4 = 0.08)
    // and the far-gap step stays bounded and signed.
    final floor = ReadingStabilizer();
    floor.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);
    final drop = floor.add(candidateIndex: 0, rawCents: -50, confidence: 0.65)!;
    expect(drop.cents, closeTo(-6 * 0.08, 1e-12));
    expect(drop.frameApplied, isTrue);
  });

  test('damped octave-sized gaps are held until three frames agree', () {
    final stabilizer = ReadingStabilizer();
    stabilizer.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);
    const step = 6 * 0.2 * 0.73;

    // A lone octave slip from a damped frame is held, not followed.
    final slip = stabilizer.add(
      candidateIndex: 0,
      rawCents: 1200,
      confidence: 0.86,
    )!;
    expect(slip.frameApplied, isFalse);
    expect(slip.cents, 0);

    // Returning to the note keeps the reading moving normally.
    final back = stabilizer.add(
      candidateIndex: 0,
      rawCents: 6,
      confidence: 0.86,
    )!;
    expect(back.frameApplied, isTrue);
    expect(back.cents, closeTo(step, 1e-12));

    // Two agreeing frames are still held; the third snaps to the latest raw.
    final first = stabilizer.add(
      candidateIndex: 0,
      rawCents: 1200,
      confidence: 0.86,
    )!;
    expect(first.frameApplied, isFalse);
    expect(first.cents, closeTo(step, 1e-12));
    final second = stabilizer.add(
      candidateIndex: 0,
      rawCents: 1206,
      confidence: 0.86,
    )!;
    expect(second.frameApplied, isFalse);
    final third = stabilizer.add(
      candidateIndex: 0,
      rawCents: 1194,
      confidence: 0.86,
    )!;
    expect(third.frameApplied, isTrue);
    expect(third.cents, 1194);

    // Frames that disagree beyond tolerance restart the count.
    expect(
      stabilizer
          .add(candidateIndex: 0, rawCents: 2400, confidence: 0.86)!
          .frameApplied,
      isFalse,
    );
    expect(
      stabilizer
          .add(candidateIndex: 0, rawCents: 2450, confidence: 0.86)!
          .frameApplied,
      isFalse,
    );
    final restarted = stabilizer.add(
      candidateIndex: 0,
      rawCents: 2390,
      confidence: 0.86,
    )!;
    expect(restarted.frameApplied, isFalse);
    expect(
      stabilizer
          .add(candidateIndex: 0, rawCents: 2395, confidence: 0.86)!
          .frameApplied,
      isFalse,
    );
    final snapped = stabilizer.add(
      candidateIndex: 0,
      rawCents: 2398,
      confidence: 0.86,
    )!;
    expect(snapped.frameApplied, isTrue);
    expect(snapped.cents, 2398);
  });

  test('weak frames need three consistent samples at acquire confidence', () {
    final stabilizer = ReadingStabilizer();
    // Below acquireConfidence nothing is acquired even if consistent.
    for (var i = 0; i < 5; i++) {
      expect(
        stabilizer.add(candidateIndex: 0, rawCents: 4, confidence: 0.79),
        isNull,
      );
    }
    expect(stabilizer.value, isNull);

    // From 0.80, three frames within tolerance of the first acquire it.
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 10, confidence: 0.8),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 14, confidence: 0.8),
      isNull,
    );
    final acquired = stabilizer.add(
      candidateIndex: 0,
      rawCents: 11,
      confidence: 0.8,
    )!;
    expect(acquired.targetIndex, 0);
    expect(acquired.cents, 11);
    expect(acquired.frameApplied, isTrue);

    // An inconsistent frame restarts the count; a low-confidence frame
    // clears it.
    stabilizer.reset();
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 0, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 25, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 2, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 4, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 1, confidence: 0.6),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 5, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 6, confidence: 0.86),
      isNull,
    );
    final fresh = stabilizer.add(
      candidateIndex: 0,
      rawCents: 7,
      confidence: 0.86,
    )!;
    expect(fresh.cents, 7);

    // Trusted frames acquire immediately.
    final trusted = ReadingStabilizer();
    expect(
      trusted.add(candidateIndex: 3, rawCents: -7, confidence: 0.9)!.cents,
      -7,
    );
  });

  test('weak string changes hold the old target until three frames agree', () {
    final stabilizer = ReadingStabilizer();
    stabilizer.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);

    final held1 = stabilizer.add(
      candidateIndex: 1,
      rawCents: 20,
      confidence: 0.86,
    )!;
    expect(held1.targetIndex, 0);
    expect(held1.cents, 0);
    expect(held1.frameApplied, isFalse);

    final held2 = stabilizer.add(
      candidateIndex: 1,
      rawCents: 24,
      confidence: 0.86,
    )!;
    expect(held2.targetIndex, 0);
    expect(held2.frameApplied, isFalse);

    // A frame back on the old string restarts the count.
    final home = stabilizer.add(
      candidateIndex: 0,
      rawCents: 4,
      confidence: 0.86,
    )!;
    expect(home.targetIndex, 0);
    expect(home.frameApplied, isTrue);
    final again1 = stabilizer.add(
      candidateIndex: 1,
      rawCents: 20,
      confidence: 0.86,
    )!;
    expect(again1.targetIndex, 0);
    expect(again1.frameApplied, isFalse);
    final again2 = stabilizer.add(
      candidateIndex: 1,
      rawCents: 21,
      confidence: 0.86,
    )!;
    expect(again2.targetIndex, 0);
    expect(again2.frameApplied, isFalse);

    final switched = stabilizer.add(
      candidateIndex: 1,
      rawCents: 18,
      confidence: 0.86,
    )!;
    expect(switched.targetIndex, 1);
    expect(switched.cents, 18);
    expect(switched.frameApplied, isTrue);

    // A trusted frame switches immediately.
    final trusted = stabilizer.add(
      candidateIndex: 2,
      rawCents: -7,
      confidence: 0.9,
    )!;
    expect(trusted.targetIndex, 2);
    expect(trusted.cents, -7);
    expect(trusted.frameApplied, isTrue);
  });

  test('valid damped frames never drop the lock', () {
    final stabilizer = ReadingStabilizer();
    for (var i = 0; i < ReadingStabilizer.weakAcquireFrames; i++) {
      stabilizer.add(candidateIndex: 0, rawCents: 0, confidence: 0.82);
    }
    expect(stabilizer.value, 0);

    // Noisy, out-of-order and octave-sized frames on the active string keep
    // returning a reading instead of clearing the lock.
    for (final raw in const [40.0, -35.0, 18.0, 1200.0, -1200.0, 7.0, 95.0]) {
      final reading = stabilizer.add(
        candidateIndex: 0,
        rawCents: raw,
        confidence: 0.65,
      );
      expect(reading, isNotNull, reason: 'raw $raw');
      expect(reading!.targetIndex, 0);
      // Each frame moves the needle by at most alpha * farGapCents, so the
      // reading stays near the note instead of following the outliers.
      expect(reading.cents.abs(), lessThan(2), reason: 'raw $raw');
    }
    expect(stabilizer.value, isNotNull);
  });

  test('dropouts hold briefly only after a damped reading', () {
    final weak = ReadingStabilizer();
    for (final raw in const [10.0, 10.0, 10.0]) {
      weak.add(candidateIndex: 0, rawCents: raw, confidence: 0.86);
    }
    for (var i = 0; i < ReadingStabilizer.holdFrames; i++) {
      final held = weak.miss()!;
      expect(held.frameApplied, isFalse);
      expect(held.cents, 10);
    }
    expect(weak.miss(), isNull);
    expect(weak.value, isNull);
    expect(weak.targetIndex, isNull);

    // A valid frame between dropouts restarts the miss count.
    final mixed = ReadingStabilizer();
    mixed.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);
    mixed.add(candidateIndex: 0, rawCents: 0, confidence: 0.86);
    for (var i = 0; i < ReadingStabilizer.holdFrames; i++) {
      expect(mixed.miss(), isNotNull);
    }
    expect(
      mixed.add(candidateIndex: 0, rawCents: 0, confidence: 0.86),
      isNotNull,
    );
    for (var i = 0; i < ReadingStabilizer.holdFrames; i++) {
      expect(mixed.miss(), isNotNull);
    }
    expect(mixed.miss(), isNull);

    final strong = ReadingStabilizer();
    strong.add(candidateIndex: 0, rawCents: 5, confidence: 0.9);
    expect(strong.miss(), isNull);
    expect(strong.value, isNull);
  });

  test('seed restarts from the given frame without confirmation', () {
    final stabilizer = ReadingStabilizer();
    final seeded = stabilizer.seed(
      targetIndex: 2,
      cents: -14,
      confidence: 0.82,
    );
    expect(seeded.targetIndex, 2);
    expect(seeded.cents, -14);
    expect(seeded.frameApplied, isTrue);
    expect(stabilizer.value, -14);
  });
}
