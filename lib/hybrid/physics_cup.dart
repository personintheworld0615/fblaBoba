import 'dart:math' as math;

import '../fluid/cup_space.dart';
import '../fluid/drinks.dart';
import '../fluid/pbf_fluid.dart';
import '../cup/geom.dart';
import '../cup/glass_cup.dart';

/// Runs the splash physics, then packs a frame for the sharp cup drawing.
class PhysicsCup {
  PhysicsCup() {
    fluid.viscosity = drinks.first.viscosity;
    _splashed = List<bool>.filled(fluid.pearlCount, true);
  }

  final fluid = PbfFluid();
  final ripples = <Ripple>[];
  late final List<bool> _splashed;

  double cupYaw = 0;
  double yawRate = 0;
  double pourTime = -1;
  double strawLift = 0;
  int stripeSeed = 17;
  BobaAmount amount = BobaAmount.some;

  double _lipX = 0;
  double _lipY = 0;
  double _lipZ = 0;
  double _tilt = 0;
  double _sincePoured = 0;

  bool get scooping => pourTime >= 0;

  static const double bowlInnerRadius = 0.0255;
  static const double bowlOuterRadius = 0.0273;

  static MilkTea lookFor(BobaDrink drink) {
    return switch (drink.id) {
      'thai' => MilkTea.thai,
      'taro' => MilkTea.taro,
      'strawberry' => MilkTea.strawberry,
      'matcha' => MilkTea.matcha,
      'milk-tea' => MilkTea.milkTea,
      _ => MilkTea.brownSugar,
    };
  }

  static double toDrawY(double yUp) {
    return CupGeom.floorY - (yUp - CupSpace.floorY);
  }

  void setDrink(BobaDrink drink) {
    fluid.viscosity = drink.viscosity;
  }

  void spin(double dx) {
    if (dx.abs() < 0.3) return;
    yawRate = (dx * 0.065).clamp(-5.5, 5.5);
    fluid.yawRate = yawRate;
  }

  void startPour() {
    if (scooping) return;
    stripeSeed = DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
    final jitter = math.Random(stripeSeed).nextInt(5) - 2;
    final base = switch (amount) {
      BobaAmount.few => 13,
      BobaAmount.some => 23,
      BobaAmount.lots => 34,
    };
    fluid.beginScoopPour(
      seed: stripeSeed,
      count: (base + jitter).clamp(8, fluid.pearlCount),
    );
    pourTime = 0;
    _sincePoured = 0;
    strawLift = 0;
    for (var i = 0; i < _splashed.length; i++) {
      _splashed[i] = false;
    }
    _stepScoop(0);
  }

  void step(double dt) {
    final step = dt <= 0 ? 1 / 60 : dt.clamp(1 / 120, 1 / 30);
    yawRate += (0 - yawRate) * math.min(1.0, step * 1.8);
    if (yawRate.abs() < 0.01) yawRate = 0;
    fluid.yawRate = yawRate;
    cupYaw += yawRate * step;

    _stepScoop(step);
    fluid.step(step);
    _ageRipples(step);
    _noteSplashes();

    if (!scooping) {
      _sincePoured += step;
      if (strawLift > 0 && _sincePoured > 0.35) {
        strawLift = math.max(0.0, strawLift - step * 2.2);
      }
    }
  }

  CupShot shot() {
    final pearls = <DrawnPearl>[];
    final cosY = math.cos(cupYaw);
    final sinY = math.sin(cupYaw);
    for (var i = 0; i < fluid.pearlCount; i++) {
      if (!fluid.pearlActive(i)) continue;
      final inScoop = fluid.pearlInScoop[i] == 1;
      var x = fluid.pearlX[i];
      var z = fluid.pearlZ[i];
      if (inScoop) {
        final wx = x * cosY - z * sinY;
        final wz = x * sinY + z * cosY;
        x = wx;
        z = wz;
      }
      pearls.add(
        DrawnPearl(
          x: x,
          y: toDrawY(fluid.pearlY[i]),
          z: z,
          radius: fluid.pearlR[i],
          inScoop: inScoop,
        ),
      );
    }

    return CupShot(
      pearls: pearls,
      scoopUniforms: _scoopUniforms(),
      scoopVisible: scooping,
      teaTop: toDrawY(_teaHeight()).clamp(0.020, CupGeom.floorY - 0.012),
      swirlAngle: 0,
      stripeSeed: stripeSeed,
      ripples: ripples,
    );
  }

  List<DrawnPearl> strawPearls() {
    return [
      for (var i = 0; i < fluid.pearlCount; i++)
        if (fluid.pearlActive(i) && fluid.pearlInScoop[i] == 0)
          DrawnPearl(
            x: fluid.pearlX[i],
            y: toDrawY(fluid.pearlY[i]),
            z: fluid.pearlZ[i],
            radius: fluid.pearlR[i],
          ),
    ];
  }

  double _teaHeight() {
    final ys = [for (var i = 0; i < fluid.particleCount; i++) fluid.py[i]]
      ..sort();
    return math
        .max(
          CupSpace.fillHeight,
          ys[(ys.length * 0.9).floor()] + CupSpace.particleRadius,
        )
        .clamp(CupSpace.floorY + 0.02, CupSpace.lidY - 0.006);
  }

  void _stepScoop(double dt) {
    if (!scooping) return;
    pourTime += dt;

    if (pourTime < 1.15) {
      strawLift = math.min(1.0, strawLift + dt * 5.2);
    }

    const approachDur = 0.32;
    const tiltEnd = 1.22;
    const retreatEnd = 1.64;
    const bowl = bowlOuterRadius;

    double angVel;
    if (pourTime < approachDur) {
      final t = _easeOut(pourTime / approachDur);
      _lipX = 0.115 - 0.111 * t;
      _lipY = 0.204 - 0.022 * t;
      _lipZ = 0.004;
      _tilt = -0.18 + 0.24 * t;
      angVel = 0.4;
    } else if (pourTime < tiltEnd) {
      final raw = ((pourTime - approachDur) / (tiltEnd - approachDur)).clamp(
        0.0,
        1.0,
      );
      final t = _easeInOut(raw);
      final shake = math.sin(raw * math.pi) * math.sin(raw * 22.0) * 0.0012;
      _tilt = 0.06 + 1.26 * t;
      _lipX = 0.004 - 0.008 * t;
      // Keep the bowl hovering above the rim, same clearance as the 2D scoop.
      _lipY = 0.184 - bowl * math.sin(_tilt) + shake;
      _lipZ = 0.004;
      angVel = 1.35;
    } else if (pourTime < retreatEnd) {
      final t = _easeIn((pourTime - tiltEnd) / (retreatEnd - tiltEnd));
      _lipX = -0.004 + 0.145 * t;
      _lipY = 0.158 + 0.062 * t;
      _lipZ = 0.004;
      _tilt = 1.32 - 0.85 * t;
      angVel = 0.0;
    } else {
      pourTime = -1;
      _sincePoured = 0;
      return;
    }

    fluid.updateScoopPearls(
      lipWorldX: _lipX,
      lipWorldY: _lipY,
      lipWorldZ: _lipZ,
      scoopTilt: _tilt,
      scoopAngularVel: angVel,
      cupYaw: cupYaw,
    );
  }

  List<double> _scoopUniforms() {
    if (!scooping) {
      return const [0, -0.1, 0, 0.0285, 1, 0, 0, 0.0301, 0, -1, 0, 0];
    }
    final ct = math.cos(_tilt);
    final st = math.sin(_tilt);
    const bowl = bowlOuterRadius;
    final cx = _lipX + bowl * ct;
    final cy = toDrawY(_lipY + bowl * st);
    final cz = _lipZ;
    return [
      cx,
      cy,
      cz,
      bowlInnerRadius,
      ct,
      -st,
      0,
      bowlOuterRadius,
      -st,
      -ct,
      0,
      1,
    ];
  }

  void _noteSplashes() {
    final tea = _teaHeight();
    for (var i = 0; i < fluid.pearlCount; i++) {
      if (!fluid.pearlActive(i) || fluid.pearlInScoop[i] == 1) continue;
      final inTea = fluid.pearlY[i] <= tea + fluid.pearlR[i] * 0.4;
      if (inTea && !_splashed[i] && fluid.pearlVy[i] < -0.04) {
        _splashed[i] = true;
        if (ripples.length >= 8) ripples.removeAt(0);
        ripples.add(
          Ripple(
            x: fluid.pearlX[i],
            z: fluid.pearlZ[i],
            y: toDrawY(tea),
            strength: (-fluid.pearlVy[i]).clamp(0.12, 0.48),
          ),
        );
      } else if (inTea) {
        _splashed[i] = true;
      }
    }
  }

  void _ageRipples(double dt) {
    for (final ripple in ripples) {
      ripple.age += dt;
    }
    ripples.removeWhere((ripple) => ripple.age > 0.78);
  }

  static double _easeOut(double t) {
    final x = t.clamp(0.0, 1.0);
    return 1 - math.pow(1 - x, 3).toDouble();
  }

  static double _easeIn(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * x;
  }

  static double _easeInOut(double t) {
    final x = t.clamp(0.0, 1.0);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
  }
}
