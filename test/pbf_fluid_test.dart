import 'dart:math' as math;

import 'package:fbla/cup/geom.dart';
import 'package:fbla/fluid/cup_space.dart';
import 'package:fbla/fluid/pbf_fluid.dart';
import 'package:fbla/hybrid/physics_cup.dart';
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

  test('jellies have slower buoyant sink, elastic wobble, and tumble vs boba', () {
    double averageDepthAfterSink(int kind) {
      final fluid = PbfFluid(particleCount: 180, pearlCount: 16, seed: 9)
        ..beginScoopPour(seed: 42, count: 14, kind: kind);
      // Release all pieces at the top of the liquid at identical height & size
      for (var i = 0; i < 14; i++) {
        fluid.pearlInScoop[i] = 0;
        fluid.pearlR[i] = 0.0074;
        fluid.pearlStick[i] = 0;
        fluid.pearlX[i] = math.cos(i * 0.9) * 0.014;
        fluid.pearlZ[i] = math.sin(i * 0.9) * 0.014;
        fluid.pearlY[i] = CupSpace.fillHeight + 0.012;
        fluid.pearlVx[i] = 0;
        fluid.pearlVy[i] = -0.35;
        fluid.pearlVz[i] = 0;
      }
      var maxSquashDev = 0.0;
      for (var s = 0; s < 55; s++) {
        fluid.step(1 / 60);
        for (var i = 0; i < 14; i++) {
          maxSquashDev = math.max(
            maxSquashDev,
            (fluid.pearlSquash[i] - 1.0).abs(),
          );
        }
      }
      if (kind == 3 || kind == 4) {
        expect(maxSquashDev, greaterThan(0.015));
      }
      var sumY = 0.0;
      for (var i = 0; i < 14; i++) {
        sumY += fluid.pearlY[i];
      }
      return sumY / 14.0;
    }

    final bobaY = averageDepthAfterSink(0);
    final mangoY = averageDepthAfterSink(1);
    final lycheeY = averageDepthAfterSink(3);
    final coconutY = averageDepthAfterSink(4);

    // Mango popping boba shares boba's spherical sink physics
    expect((mangoY - bobaY).abs(), lessThan(0.012));
    // Lychee and coconut jellies stay noticeably higher (more buoyant / fluttery)
    expect(lycheeY, greaterThan(bobaY + 0.008));
    expect(coconutY, greaterThan(bobaY + 0.005));
  });

  test('water level rises physically when toppings and ice displace tea', () {
    final cup = PhysicsCup()..startSimulation();
    cup.fillLevel = 1.0;
    cup.drinkPoured = true;
    for (var i = 0; i < 20; i++) {
      cup.step(1 / 60);
    }
    final baseSurface = cup.fluid.liquidSurfaceY;

    cup.goToToppings();
    cup.scoopToFill(0.85);
    for (var i = 0; i < 160; i++) {
      cup.step(1 / 60);
    }
    final afterToppingsSurface = cup.fluid.liquidSurfaceY;
    expect(afterToppingsSurface, greaterThan(baseSurface + 0.010));

    cup.goToIce();
    cup.setIceLevel(IceLevel.extra);
    for (var i = 0; i < 45; i++) {
      cup.step(1 / 60);
    }
    final afterIceSurface = cup.fluid.liquidSurfaceY;
    expect(afterIceSurface, greaterThan(afterToppingsSurface + 0.008));
    expect(afterIceSurface, lessThan(CupSpace.lidY));
  });
}
