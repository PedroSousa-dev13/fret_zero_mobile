import 'package:afinador/models/cents_smoother.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('first reading passes through and reset restarts it', () {
    final smoother = CentsSmoother();
    expect(smoother.value, isNull);
    expect(smoother.add(-12), -12);
    smoother.reset();
    expect(smoother.value, isNull);
    expect(smoother.add(7), 7);
  });

  test('small gaps use the steady alpha', () {
    final smoother = CentsSmoother();
    smoother.add(0);
    expect(smoother.add(1), closeTo(0.2, 1e-12)); // gap 1.0 c
    expect(smoother.add(1.5), closeTo(0.46, 1e-12)); // gap 1.3 c
  });

  test('gaps beyond 8 cents open the filter fully', () {
    final smoother = CentsSmoother();
    smoother.add(0);
    expect(smoother.add(8), closeTo(8 * CentsSmoother.jumpAlpha, 1e-12));
  });

  test('step from -25 to 0 lands inside tolerance on the first frame', () {
    final smoother = CentsSmoother();
    smoother.add(-25);
    expect(smoother.add(0), closeTo(-3.75, 1e-12));
    for (var i = 0; i < 5; i++) {
      smoother.add(0);
    }
    expect(smoother.value!.abs(), lessThan(1));
  });
}
