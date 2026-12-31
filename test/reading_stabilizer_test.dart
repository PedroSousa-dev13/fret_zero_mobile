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

  test('weak frames need consistent samples to acquire a note', () {
    final stabilizer = ReadingStabilizer();
    // Below acquireConfidence nothing is acquired even if consistent.
    for (var i = 0; i < 5; i++) {
      expect(
        stabilizer.add(candidateIndex: 0, rawCents: 4, confidence: 0.84),
        isNull,
      );
    }
    expect(stabilizer.value, isNull);

    // At 0.86 three consistent frames within tolerance are required.
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 10, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 14, confidence: 0.86),
      isNull,
    );
    final acquired = stabilizer.add(
      candidateIndex: 0,
      rawCents: 11,
      confidence: 0.86,
    )!;
    expect(acquired.cents, 11);
    expect(acquired.frameApplied, isTrue);

    // An inconsistent frame restarts the count.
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
    final fresh = stabilizer.add(
      candidateIndex: 0,
      rawCents: 5,
      confidence: 0.86,
    )!;
    expect(fresh.cents, 5);
  });

  test('weak frames reject isolated outliers and damp confirmed moves', () {
    final stabilizer = ReadingStabilizer();
    for (final raw in const [0.0, 0.5, 0.0]) {
      stabilizer.add(candidateIndex: 0, rawCents: raw, confidence: 0.86);
    }
    expect(stabilizer.value, 0);

    // A single +40 c frame is held, not followed.
    final outlier = stabilizer.add(
      candidateIndex: 0,
      rawCents: 40,
      confidence: 0.86,
    )!;
    expect(outlier.frameApplied, isFalse);
    expect(outlier.cents, 0);
    // Returning to the note keeps the reading.
    final back = stabilizer.add(
      candidateIndex: 0,
      rawCents: 1,
      confidence: 0.86,
    )!;
    expect(back.frameApplied, isTrue);
    expect(back.cents, closeTo(0.1325, 1e-12)); // 1 * damped steady α
    stabilizer.reset();

    // Two agreeing frames open the filter, but quality keeps the move small.
    for (final raw in const [0.0, 0.5, 0.0]) {
      stabilizer.add(candidateIndex: 0, rawCents: raw, confidence: 0.86);
    }
    final first = stabilizer.add(
      candidateIndex: 0,
      rawCents: 40,
      confidence: 0.86,
    )!;
    expect(first.cents, 0);
    final second = stabilizer.add(
      candidateIndex: 0,
      rawCents: 41,
      confidence: 0.86,
    )!;
    expect(second.frameApplied, isTrue);
    expect(second.cents, inInclusiveRange(5, 8));
  });

  test('merely trusted frames confirm large gaps before opening fully', () {
    final stabilizer = ReadingStabilizer();
    expect(
      stabilizer
          .add(candidateIndex: 0, rawCents: 0, confidence: 0.92)!
          .cents,
      0,
    );
    final first = stabilizer.add(
      candidateIndex: 0,
      rawCents: 40,
      confidence: 0.92,
    )!;
    expect(first.frameApplied, isFalse);
    expect(first.cents, 0);
    final second = stabilizer.add(
      candidateIndex: 0,
      rawCents: 41,
      confidence: 0.92,
    )!;
    expect(second.frameApplied, isTrue);
    // Quality-damped: about 43% of the gap instead of the classic 85%.
    expect(second.cents, inInclusiveRange(15, 20));

    // Full-quality frames still open at once.
    final full = ReadingStabilizer();
    full.add(candidateIndex: 0, rawCents: 0, confidence: 0.95);
    expect(
      full.add(candidateIndex: 0, rawCents: 40, confidence: 0.95)!.cents,
      closeTo(34, 1e-12),
    );
  });

  test('weak octave-sized gaps never open the filter and drop the lock', () {
    final stabilizer = ReadingStabilizer();
    for (final raw in const [0.0, 0.5, 0.0]) {
      stabilizer.add(candidateIndex: 0, rawCents: raw, confidence: 0.86);
    }
    for (var i = 0; i < ReadingStabilizer.weakClearFrames; i++) {
      final reading = stabilizer.add(
        candidateIndex: 0,
        rawCents: 1200,
        confidence: 0.86,
      );
      if (i < ReadingStabilizer.weakClearFrames - 1) {
        expect(reading, isNotNull);
        expect(reading!.frameApplied, isFalse);
        expect(reading.cents, 0);
      } else {
        expect(reading, isNull);
      }
    }
    expect(stabilizer.value, isNull);

    // Re-acquiring at the new octave takes three consistent frames.
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 1200, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer.add(candidateIndex: 0, rawCents: 1200, confidence: 0.86),
      isNull,
    );
    expect(
      stabilizer
          .add(candidateIndex: 0, rawCents: 1200, confidence: 0.86)!
          .cents,
      1200,
    );
  });

  test('weak string changes hold the old target until confirmed', () {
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
      confidence: 0.95,
    )!;
    expect(trusted.targetIndex, 2);
    expect(trusted.cents, -7);
  });

  test('dropouts hold briefly only after a weak reading', () {
    final weak = ReadingStabilizer();
    for (final raw in const [10.0, 10.0, 10.0]) {
      weak.add(candidateIndex: 0, rawCents: raw, confidence: 0.86);
    }
    for (var i = 0; i < ReadingStabilizer.holdFrames - 1; i++) {
      final held = weak.miss()!;
      expect(held.frameApplied, isFalse);
      expect(held.cents, 10);
    }
    expect(weak.miss(), isNull);
    expect(weak.value, isNull);
    expect(weak.targetIndex, isNull);

    final strong = ReadingStabilizer();
    strong.add(candidateIndex: 0, rawCents: 5, confidence: 0.95);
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
