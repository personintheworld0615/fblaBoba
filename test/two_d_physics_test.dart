import 'dart:math' as math;

import 'package:fbla/two_d/pearl_sim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gravity accelerates a falling pearl at about 9.8 m/s^2', () {
    final pearl = Pearl(
      id: 0,
      radius: 0.0065,
      sticky: false,
      spawnDelay: 0,
      spawnX: 0,
    );
    final sim = PearlSim(
      PourPlan(seed: 1, amount: BobaAmount.few, pearls: [pearl]),
    );

    sim.step(0.0);
    // Force a spawn, then measure one tenth of a second of free fall
    // before the pearl can reach the floor.
    pearl.spawned = true;
    pearl.x = 0;
    pearl.y = -0.02;
    pearl.vx = 0;
    pearl.vy = 0;

    const dt = 1 / 60;
    for (var i = 0; i < 6; i++) {
      sim.step(dt);
    }

    expect(pearl.vy, closeTo(CupGeom.gravity * dt * 6, 0.08));
    expect(pearl.y, greaterThan(-0.02));
    expect(pearl.inTea, isFalse);
  });

  test('pearls stay inside the cup after falling', () {
    final sim = PearlSim(buildPour(amount: BobaAmount.some, seed: 42));
    for (var i = 0; i < 240; i++) {
      sim.step(1 / 60);
    }

    for (final pearl in sim.pearls) {
      expect(pearl.spawned, isTrue);
      expect(pearl.y, lessThanOrEqualTo(CupGeom.floorY - pearl.radius + 1e-6));
      final half = CupGeom.innerHalfAt(pearl.y) - pearl.radius;
      final radial = math.sqrt(pearl.x * pearl.x + pearl.z * pearl.z);
      expect(radial, lessThanOrEqualTo(half + 1e-4));
    }
  });

  test('pearls settle on the floor instead of freezing in place', () {
    final pearls = [
      Pearl(
        id: 0,
        radius: 0.0065,
        sticky: false,
        spawnDelay: 0,
        spawnX: 0,
      ),
    ];
    final sim = PearlSim(
      PourPlan(seed: 7, amount: BobaAmount.few, pearls: pearls),
    );

    for (var i = 0; i < 240; i++) {
      sim.step(1 / 60);
    }

    final pearl = pearls.first;
    final speed = math.sqrt(
      pearl.vx * pearl.vx + pearl.vy * pearl.vy + pearl.vz * pearl.vz,
    );
    expect(pearl.spawned, isTrue);
    expect(pearl.stuck, isFalse);
    expect(pearl.y, closeTo(CupGeom.floorY - pearl.radius, 0.002));
    expect(speed, lessThan(0.04));
  });

  test('tea drag slows a pearl after it hits the drink', () {
    final pearl = Pearl(
      id: 0,
      radius: 0.0065,
      sticky: false,
      spawnDelay: 0,
      spawnX: 0,
    );
    final sim = PearlSim(
      PourPlan(seed: 3, amount: BobaAmount.few, pearls: [pearl]),
      teaFill: 0.72,
    );

    pearl.spawned = true;
    pearl.x = 0;
    pearl.y = CupGeom.spawnY;
    pearl.z = 0;
    pearl.vx = 0;
    pearl.vy = 0;
    pearl.vz = 0;

    for (var i = 0; i < 4; i++) {
      sim.step(1 / 60);
    }
    final airSpeed = pearl.vy;
    expect(pearl.inTea, isFalse);

    pearl.y = sim.teaTop + pearl.radius;
    pearl.vy = airSpeed;
    pearl.inTea = true;
    for (var i = 0; i < 8; i++) {
      sim.step(1 / 60);
    }

    expect(pearl.inTea, isTrue);
    expect(pearl.vy, lessThan(airSpeed * 0.55));
    expect(pearl.vy, lessThan(0.45));
  });

  test('the same seed rebuilds the same pour', () {
    final a = buildPour(amount: BobaAmount.lots, seed: 99);
    final b = buildPour(amount: BobaAmount.lots, seed: 99);

    expect(a.pearls.length, b.pearls.length);
    for (var i = 0; i < a.pearls.length; i++) {
      expect(a.pearls[i].spawnX, b.pearls[i].spawnX);
      expect(a.pearls[i].spawnDelay, b.pearls[i].spawnDelay);
      expect(a.pearls[i].sticky, b.pearls[i].sticky);
      expect(a.pearls[i].radius, b.pearls[i].radius);
    }
  });

  test('different seeds can change count or drop order', () {
    final a = buildPour(amount: BobaAmount.some, seed: 1);
    final b = buildPour(amount: BobaAmount.some, seed: 2);

    final sameCount = a.pearls.length == b.pearls.length;
    final sameOrder = sameCount &&
        List.generate(a.pearls.length, (i) => a.pearls[i].spawnX == b.pearls[i].spawnX)
            .every((match) => match);
    expect(sameCount && sameOrder, isFalse);
  });
}
