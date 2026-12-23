import 'package:fbla/fluid/cup_space.dart';
import 'package:fbla/fluid/pbf_fluid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tea particles stay inside the spinning cup', () {
    final fluid = PbfFluid(particleCount: 180, pearlCount: 8, seed: 3);
    for (var i = 0; i < 90; i++) {
      fluid.step(1 / 60);
    }
    expect(fluid.particlesInsideCup(), isTrue);
    expect(fluid.averageHeight(), greaterThan(CupSpace.floorY));
    expect(fluid.averageHeight(), lessThan(CupSpace.lidY));
  });

  test('settled tea keeps a full cup', () {
    final fluid = PbfFluid();
    for (var i = 0; i < 60; i++) {
      fluid.step(1 / 60);
    }
    double surfaceY() {
      final ys = [for (var i = 0; i < fluid.particleCount; i++) fluid.py[i]]
        ..sort();
      return ys[(ys.length * 0.9).floor()];
    }

    expect(surfaceY(), greaterThan(0.09));
    expect(surfaceY(), lessThan(CupSpace.lidY));
    expect(fluid.particlesInsideCup(), isTrue);

    for (var i = 0; i < 120; i++) {
      fluid.step(1 / 30);
    }
    expect(surfaceY(), greaterThan(0.09));
    expect(fluid.particlesInsideCup(), isTrue);
  });

  test('pearls settle onto the cup floor', () {
    final fluid = PbfFluid(particleCount: 120, pearlCount: 6, seed: 4);
    for (var i = 0; i < 120; i++) {
      fluid.step(1 / 60);
    }
    for (var i = 0; i < fluid.pearlCount; i++) {
      expect(fluid.pearlY[i], greaterThanOrEqualTo(CupSpace.floorY));
      expect(fluid.pearlY[i], lessThan(CupSpace.fillHeight));
    }
  });

  test('seeded pearl pour staggers and settles inside the cup', () {
    final fluid = PbfFluid(particleCount: 180, pearlCount: 8, seed: 4)
      ..pourPearls(seed: 29);
    expect(fluid.pearlActive(0), isFalse);

    for (var i = 0; i < 180; i++) {
      fluid.step(1 / 60);
    }

    for (var i = 0; i < fluid.pearlCount; i++) {
      expect(fluid.pearlActive(i), isTrue);
      expect(fluid.pearlY[i], greaterThanOrEqualTo(CupSpace.floorY));
      expect(fluid.pearlY[i], lessThan(CupSpace.lidY));
    }
  });
}
