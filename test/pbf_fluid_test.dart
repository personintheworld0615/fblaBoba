import 'dart:math' as math;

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

  test('scoop pour keeps the chosen amount and mixed pearl sizes', () {
    final fluid = PbfFluid(particleCount: 180, pearlCount: 36, seed: 4)
      ..beginScoopPour(seed: 11, count: 13);
    var live = 0;
    final sizes = <double>{};
    for (var i = 0; i < fluid.pearlCount; i++) {
      if (!fluid.pearlActive(i)) continue;
      live++;
      sizes.add((fluid.pearlR[i] * 10000).roundToDouble());
    }
    expect(live, 13);
    expect(sizes.length, greaterThan(1));
  });

  test('scoop pour sprinkles pearls across the cup', () {
    final fluid = PbfFluid(particleCount: 180, pearlCount: 36, seed: 5)
      ..beginScoopPour(seed: 21, count: 23);

    for (var step = 0; step < 90; step++) {
      final tilt = 0.06 + (step / 89) * 1.26;
      fluid.updateScoopPearls(
        lipWorldX: 0.004,
        lipWorldY: 0.182,
        lipWorldZ: 0.004,
        scoopTilt: tilt,
        scoopAngularVel: 1.3,
        cupYaw: 0,
      );
      fluid.step(1 / 60);
    }

    var minX = 1.0, maxX = -1.0, minZ = 1.0, maxZ = -1.0;
    var released = 0;
    for (var i = 0; i < fluid.pearlCount; i++) {
      if (!fluid.pearlActive(i) || fluid.pearlInScoop[i] == 1) continue;
      released++;
      minX = math.min(minX, fluid.pearlX[i]);
      maxX = math.max(maxX, fluid.pearlX[i]);
      minZ = math.min(minZ, fluid.pearlZ[i]);
      maxZ = math.max(maxZ, fluid.pearlZ[i]);
    }
    expect(released, greaterThan(16));
    expect(maxX - minX, greaterThan(0.028));
    expect(maxZ - minZ, greaterThan(0.028));
  });
}
