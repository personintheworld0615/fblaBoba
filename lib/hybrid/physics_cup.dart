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
    _updateLiquidLevel(0, snap: true);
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
  ToppingType topping = ToppingType.boba;
  CraftStage stage = CraftStage.intro;
  IceLevel iceLevel = IceLevel.regular;
  double fillLevel = 1.0;
  double toppingFill = 0.55;
  double drinkPourTime = -1;
  bool drinkPoured = false;
  bool toppingScooped = false;
  double iceDropProgress = 1.0;

  double _lipX = 0;
  double _lipY = 0;
  double _lipZ = 0;
  double _tilt = 0;
  double _sincePoured = 0;
  double _pourerSpoutX = 0.14;
  double _pourerSpoutY = -0.06;
  double _pourerTilt = -0.15;
  double _streamFlow = 0.0;
  double _streamHeadU = 0.0;
  double _streamTailU = 0.0;
  double _streamImpactX = 0.0;
  double _streamSplash = 0.0;
  double _streamRippleAccum = 0.0;
  double _hoverClock = 0.0;
  double _swirlAngle = 0.0;
  double _smoothDisplacedY = 0.0;
  double _sloshY = 0.0;
  double _sloshVy = 0.0;
  bool _pourFromPreview = false;
  bool _scoopFromPreview = false;

  bool get scooping => pourTime >= 0;
  bool get pouringDrink => drinkPourTime >= 0;
  bool get busy => scooping || pouringDrink;
  bool get pitcherPreview =>
      !pouringDrink && stage == CraftStage.drink && !drinkPoured;
  bool get scoopPreview =>
      !scooping && stage == CraftStage.topping && !toppingScooped;
  bool get isPreviewing => pitcherPreview || scoopPreview;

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
    stripeSeed = (stripeSeed + 7) & 0x7fffffff;
  }

  void startSimulation() {
    stage = CraftStage.drink;
    drinkPourTime = -1;
    pourTime = -1;
    drinkPoured = false;
    toppingScooped = false;
    fillLevel = 0.0; // Glass stays empty; preview lives inside the hovering pitcher!
    iceLevel = IceLevel.none;
    iceDropProgress = 1.0;
    strawLift = 1.0;
    _streamFlow = 0.0;
    _streamHeadU = 0.0;
    _streamTailU = 0.0;
    _streamSplash = 0.0;
    clearToppings();
    fluid.swirlRate = 0.0;
    _swirlAngle = 0.0;
    _updateLiquidLevel(0, snap: true);
    _syncToolPreviews();
  }

  void clearToppings() {
    fluid.pourCount = 0;
    for (var i = 0; i < fluid.pearlCount; i++) {
      fluid.pearlLive[i] = 0;
      fluid.pearlInScoop[i] = 0;
    }
  }

  void startDrinkPour() {
    if (busy) return;
    _pourFromPreview = pitcherPreview;
    stripeSeed = DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
    drinkPourTime = 0.0;
    drinkPoured = false;
    fillLevel = 0.0;
    _streamFlow = 0.0;
    _streamHeadU = 0.0;
    _streamTailU = 0.0;
    _streamSplash = 0.0;
    strawLift = 1.0;
    _streamRippleAccum = 0.0;
    _stepDrinkPour(0.0);
  }

  void goToToppings() {
    if (busy) return;
    if (fillLevel < 0.85) fillLevel = 1.0;
    drinkPoured = true;
    toppingScooped = false;
    stage = CraftStage.topping;
    strawLift = 1.0;
    previewToppings(toppingFill);
  }

  /// Packs a live preview mound of the active topping inside the hovering
  /// perforated boba ladle (leaving the poured tea clean until you scoop).
  void previewToppings(double fill) {
    if (busy) return;
    toppingFill = fill.clamp(0.0, 1.0);
    if (toppingFill <= 0.03) {
      clearToppings();
      return;
    }
    final count = (toppingFill * fluid.pearlCount)
        .round()
        .clamp(4, fluid.pearlCount);
    fluid.beginScoopPour(
      seed: stripeSeed ^ (topping.id * 7919) ^ count,
      count: count,
      kind: topping.id,
    );
    _syncToolPreviews();
  }

  void _syncToolPreviews() {
    if (pitcherPreview) {
      _pourerSpoutX = 0.048;
      _pourerSpoutY = -0.042 + math.sin(_hoverClock * 2.2) * 0.0020;
      _pourerTilt = 0.34;
      _streamFlow = 0.0;
      _streamHeadU = 0.0;
      _streamTailU = 0.0;
      _streamSplash = 0.0;
    }
    if (scoopPreview) {
      const p = 0.08;
      _tilt = 0.14;
      final cx = 0.045;
      final cy = 0.194 + math.sin(_hoverClock * 2.4) * 0.0020;
      _lipX = cx - bowlOuterRadius * math.cos(p);
      _lipY = cy - bowlOuterRadius * math.sin(p);
      _lipZ = 0.004;
      fluid.updateScoopPearls(
        lipWorldX: cx,
        lipWorldY: cy,
        lipWorldZ: _lipZ,
        scoopTilt: _tilt,
        scoopAngularVel: 0.0,
        cupYaw: cupYaw,
      );
    }
  }

  void goToIce() {
    if (busy) return;
    if (!toppingScooped) {
      // User skipped scooping toppings: clear any un-dropped preview scoop
      clearToppings();
    }
    stage = CraftStage.ice;
    strawLift = 1.0;
  }

  void setIceLevel(IceLevel level) {
    final added = level.cubes > iceLevel.cubes;
    iceLevel = level;
    if (level.cubes > 0) {
      iceDropProgress = added ? 0.0 : 0.45;
      if (added && fillLevel > 0.05) {
        _sloshVy -= 0.028 * math.min(level.cubes, 4);
        fluid.swirlRate = (fluid.swirlRate + 0.32).clamp(-3.2, 3.2);
      }
      final teaDrawY = _currentTeaDrawY();
      final rng = math.Random(stripeSeed + level.cubes * 31);
      for (var k = 0; k < math.min(level.cubes, 3); k++) {
        if (ripples.length >= 8) ripples.removeAt(0);
        ripples.add(
          Ripple(
            x: (rng.nextDouble() - 0.5) * 0.036,
            z: (rng.nextDouble() - 0.5) * 0.036,
            y: teaDrawY,
            strength: 0.34,
          ),
        );
      }
    } else {
      iceDropProgress = 1.0;
    }
  }

  void finishCraft() {
    if (busy) return;
    stage = CraftStage.done;
    _sincePoured = 0.4;
  }

  void scoopToFill(double fill) {
    if (busy) return;
    toppingFill = fill.clamp(0.0, 1.0);
    toppingScooped = true;
    if (toppingFill <= 0.03) {
      clearToppings();
      return;
    }
    final targetCount = (toppingFill * fluid.pearlCount)
        .round()
        .clamp(4, fluid.pearlCount);
    _startScoopCount(targetCount);
  }

  void setTopping(ToppingType value) {
    topping = value;
    fluid.activeKind = value.id;
    if (stage == CraftStage.topping && !busy) {
      toppingScooped = false;
      previewToppings(toppingFill);
      return;
    }
    if (!scooping) {
      for (var i = 0; i < fluid.pearlCount; i++) {
        fluid.pearlKind[i] = value.id;
        fluid.pearlStick[i] = value == ToppingType.boba ? 0.35 : 0.0;
        if (value.isJelly) {
          fluid.pearlSquashVel[i] = (i.isEven ? 1.0 : -1.0) * 0.45;
          fluid.pearlTilt[i] = ((i % 5) - 2) * 0.09;
        } else {
          fluid.pearlSquash[i] = 1.0;
          fluid.pearlSquashVel[i] = 0.0;
        }
      }
    }
  }

  void spin(double dx) {
    if (dx.abs() < 0.3) return;
    yawRate = (dx * 0.065).clamp(-5.5, 5.5);
    fluid.yawRate = yawRate;
    fluid.swirlRate = (fluid.swirlRate + dx * 0.022).clamp(-3.4, 3.4);
  }

  void startPour() {
    if (busy) return;
    stripeSeed = DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
    final jitter = math.Random(stripeSeed).nextInt(5) - 2;
    final base = switch (amount) {
      BobaAmount.few => 13,
      BobaAmount.some => 23,
      BobaAmount.lots => 34,
    };
    _startScoopCount((base + jitter).clamp(8, fluid.pearlCount));
  }

  void _startScoopCount(int count) {
    _scoopFromPreview =
        stage == CraftStage.topping &&
        fluid.pourCount > 0 &&
        fluid.pearlInScoop[0] == 1;
    stripeSeed = DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
    fluid.beginScoopPour(
      seed: stripeSeed,
      count: count.clamp(4, fluid.pearlCount),
      kind: topping.id,
    );
    pourTime = 0;
    _sincePoured = 0;
    strawLift = stage == CraftStage.intro || stage == CraftStage.done ? 0 : 1.0;
    for (var i = 0; i < _splashed.length; i++) {
      _splashed[i] = false;
    }
    _stepScoop(0);
  }

  void step(double dt) {
    final step = dt <= 0 ? 1 / 60 : dt.clamp(1 / 120, 1 / 30);
    _hoverClock += step;
    yawRate += (0 - yawRate) * math.min(1.0, step * 1.8);
    if (yawRate.abs() < 0.01) yawRate = 0;
    fluid.yawRate = yawRate;
    cupYaw += yawRate * step;

    _syncToolPreviews();
    _stepDrinkPour(step);
    if (_streamSplash > 0.1) {
      fluid.swirlRate = (fluid.swirlRate + _streamSplash * 0.68 * step).clamp(
        -3.2,
        3.2,
      );
      _sloshVy += math.sin(_hoverClock * 19.0) * _streamSplash * 0.045 * step;
    }

    if (iceDropProgress < 1.0) {
      iceDropProgress = math.min(1.0, iceDropProgress + step * 2.4);
    }

    _updateLiquidLevel(step);
    _stepScoop(step);
    fluid.step(step);

    if (fluid.pendingSloshImpulse > 0) {
      _sloshVy = (_sloshVy - fluid.pendingSloshImpulse * 0.24).clamp(
        -0.14,
        0.14,
      );
      fluid.pendingSloshImpulse = 0.0;
    }
    _updateLiquidLevel(step);

    fluid.swirlRate *= math.exp(-(0.45 + fluid.viscosity * 0.85) * step);
    if (fluid.swirlRate.abs() < 0.003) fluid.swirlRate = 0.0;
    _swirlAngle += fluid.swirlRate * step;

    _ageRipples(step);
    _noteSplashes();

    final keepStrawUp =
        stage == CraftStage.drink ||
        stage == CraftStage.topping ||
        stage == CraftStage.ice;
    if (keepStrawUp || busy) {
      strawLift = math.min(1.0, strawLift + step * 5.2);
    } else {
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
          kind: fluid.pearlKind[i],
          yaw: fluid.pearlYaw[i],
          tilt: fluid.pearlTilt[i],
          squash: fluid.pearlSquash[i],
          inScoop: inScoop,
        ),
      );
    }

    return CupShot(
      pearls: pearls,
      scoopUniforms: _scoopUniforms(),
      scoopVisible: scooping || scoopPreview,
      teaTop: _currentTeaDrawY(),
      swirlAngle: _swirlAngle,
      stripeSeed: stripeSeed,
      ripples: ripples,
      pourerUniforms: _pourerUniforms(),
      pourerVisible: pouringDrink || pitcherPreview,
    );
  }

  /// Updates the physical tea surface height using Archimedes volume
  /// displacement from submerged toppings and floating ice cubes, plus a
  /// damped meniscus slosh oscillator.
  void _updateLiquidLevel(double dt, {bool snap = false}) {
    if (fillLevel <= 0.001) {
      _smoothDisplacedY = 0.0;
      _sloshY = 0.0;
      _sloshVy = 0.0;
      fluid.liquidSurfaceY = CupSpace.floorY;
      return;
    }

    // Base poured drink fills to ~70% cup height (0.101m), leaving natural
    // headroom so toppings and ice visibly raise the water line as they enter!
    const baseFullY = 0.101;
    final clampedFill = fillLevel.clamp(0.0, 1.0);
    final baseY =
        CupSpace.floorY + (baseFullY - CupSpace.floorY) * clampedFill;

    final probeY = fluid.liquidSurfaceY > baseY ? fluid.liquidSurfaceY : baseY;
    final subVol = fluid.submergedToppingVolume(probeY);
    final surfR = CupSpace.innerRadiusAt(
      (baseY + 0.010).clamp(CupSpace.floorY, CupSpace.rimY),
    );
    final surfArea = math.pi * surfR * surfR;

    final toppingRise = ((subVol * 1.48) / surfArea) * clampedFill;
    final iceSub = _easeOut(iceDropProgress.clamp(0.0, 1.0));
    final iceRise = iceLevel.cubes * 0.0022 * iceSub * clampedFill;
    final targetDisplaced = toppingRise + iceRise;

    if (snap || dt <= 0) {
      _smoothDisplacedY = targetDisplaced;
      if (snap) {
        _sloshY = 0.0;
        _sloshVy = 0.0;
      }
    } else {
      final blend = 1.0 - math.exp(-16.0 * dt);
      _smoothDisplacedY += (targetDisplaced - _smoothDisplacedY) * blend;

      const kSpring = 110.0;
      const cDamp = 9.2;
      final acc = -kSpring * _sloshY - cDamp * _sloshVy;
      _sloshVy += acc * dt;
      _sloshY = (_sloshY + _sloshVy * dt).clamp(-0.0035, 0.0035);
    }

    fluid.liquidSurfaceY = (baseY + _smoothDisplacedY + _sloshY).clamp(
      CupSpace.floorY + 0.006,
      CupSpace.lidY - 0.007,
    );
  }

  double _currentTeaDrawY() {
    if (fillLevel <= 0.001) return CupGeom.floorY + 0.004;
    return toDrawY(
      fluid.liquidSurfaceY,
    ).clamp(0.012, CupGeom.floorY - 0.008);
  }

  void _stepDrinkPour(double dt) {
    if (!pouringDrink) return;
    drinkPourTime += dt;

    // Physically grounded 5-phase barista pour:
    // 1. Approach & pre-tilt up to lip threshold (0..0.42s) — no spill yet
    // 2. Stream tip accelerates downward under gravity until hitting floor (0.42..0.60s)
    // 3. Steady pour filling glass smoothly with continuous impact ripples (0.60..1.84s)
    // 4. Pitcher tilts back; stream tail falls under gravity into the tea (1.84..2.02s)
    // 5. Smooth retreat (2.02..2.42s)
    const approachEnd = 0.42;
    const headHitEnd = 0.60;
    const pourCutoff = 1.84;
    const tailHitEnd = 2.02;
    const retreatEnd = 2.42;

    if (drinkPourTime < approachEnd) {
      final t = _easeOut(drinkPourTime / approachEnd);
      final startX = _pourFromPreview ? 0.048 : 0.145;
      final startY = _pourFromPreview ? -0.042 : -0.072;
      final startTilt = _pourFromPreview ? 0.34 : -0.14;
      _pourerSpoutX = startX + (0.023 - startX) * t;
      _pourerSpoutY = startY + (-0.050 - startY) * t;
      _pourerTilt = startTilt + (0.52 - startTilt) * t;
      _streamFlow = 0.0;
      _streamHeadU = 0.0;
      _streamTailU = 0.0;
      _streamSplash = 0.0;
      fillLevel = 0.0;
    } else if (drinkPourTime < headHitEnd) {
      final raw = ((drinkPourTime - approachEnd) / (headHitEnd - approachEnd))
          .clamp(0.0, 1.0);
      _pourerSpoutX = 0.023 - 0.004 * raw;
      _pourerSpoutY = -0.050 + 0.004 * raw;
      _pourerTilt = 0.52 + 0.24 * _easeOut(raw);
      _streamFlow = _easeOut(raw);
      // Gravity-accelerated falling head: u = t^2
      _streamHeadU = (raw * raw).clamp(0.0, 1.0);
      _streamTailU = 0.0;
      _streamSplash = 0.0;
      fillLevel = 0.0;
    } else if (drinkPourTime < pourCutoff) {
      final raw = ((drinkPourTime - headHitEnd) / (pourCutoff - headHitEnd))
          .clamp(0.0, 1.0);
      final smoothFill = _easeInOut(raw);
      _pourerSpoutX = 0.019 - 0.009 * smoothFill;
      _pourerSpoutY = -0.046 + 0.005 * math.sin(raw * math.pi);
      // Deepen tilt slightly as pitcher empties, then ease back near cutoff
      final tiltBell = math.sin(raw * math.pi * 0.88);
      _pourerTilt = 0.76 + 0.26 * tiltBell;
      final taperOut = ((1.0 - raw) / 0.10).clamp(0.0, 1.0);
      _streamFlow = math.min(1.0, taperOut * 0.85 + 0.15);
      _streamHeadU = 1.0;
      _streamTailU = 0.0;
      _streamSplash = _streamFlow;
      fillLevel = smoothFill;
    } else if (drinkPourTime < tailHitEnd) {
      final raw = ((drinkPourTime - pourCutoff) / (tailHitEnd - pourCutoff))
          .clamp(0.0, 1.0);
      _pourerSpoutX = 0.010 + 0.012 * raw;
      _pourerSpoutY = -0.046 - 0.004 * raw;
      _pourerTilt = 0.76 * (1.0 - _easeInOut(raw)) + 0.22 * _easeInOut(raw);
      _streamFlow = (1.0 - raw * 0.55).clamp(0.0, 1.0);
      _streamHeadU = 1.0;
      // Gravity-accelerated falling tail disconnects from spout and drops into tea
      _streamTailU = (raw * raw).clamp(0.0, 1.0);
      _streamSplash = (1.0 - raw) * 0.7;
      fillLevel = 1.0;
    } else if (drinkPourTime < retreatEnd) {
      final t = _easeIn(
        (drinkPourTime - tailHitEnd) / (retreatEnd - tailHitEnd),
      );
      _pourerSpoutX = 0.022 + 0.145 * t;
      _pourerSpoutY = -0.050 - 0.036 * t;
      _pourerTilt = 0.22 * (1.0 - t) - 0.14 * t;
      _streamFlow = 0.0;
      _streamHeadU = 0.0;
      _streamTailU = 0.0;
      _streamSplash = 0.0;
      fillLevel = 1.0;
    } else {
      drinkPourTime = -1;
      drinkPoured = true;
      fillLevel = 1.0;
      _streamFlow = 0.0;
      _streamHeadU = 0.0;
      _streamTailU = 0.0;
      _streamSplash = 0.0;
      return;
    }

    _streamImpactX = _pourerSpoutX - 0.014;
    if (_streamSplash > 0.15) {
      _streamRippleAccum += dt;
      if (_streamRippleAccum >= 0.085) {
        _streamRippleAccum = 0.0;
        if (ripples.length >= 8) ripples.removeAt(0);
        ripples.add(
          Ripple(
            x: _streamImpactX * math.cos(-cupYaw),
            z: _streamImpactX * math.sin(-cupYaw),
            y: _currentTeaDrawY(),
            strength: 0.26 * _streamSplash,
          ),
        );
      }
    }
  }

  List<double> _pourerUniforms() {
    return [
      _pourerSpoutX,
      _pourerSpoutY,
      _streamFlow,
      fillLevel.clamp(0.0, 1.0),
      _pourerTilt,
      (pouringDrink || pitcherPreview) ? 1.0 : 0.0,
      iceLevel.cubes.toDouble(),
      iceDropProgress.clamp(0.0, 1.0),
      _streamHeadU,
      _streamTailU,
      _streamImpactX,
      _streamSplash,
    ];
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

  void _stepScoop(double dt) {
    if (!scooping) return;
    pourTime += dt;

    if (pourTime < 1.15) {
      strawLift = math.min(1.0, strawLift + dt * 5.2);
    }

    const approachDur = 0.30;
    const tiltEnd = 1.20;
    const retreatEnd = 1.62;
    const bowl = bowlOuterRadius;
    const handlePitch = 0.08;
    final cp = math.cos(handlePitch);
    final sp = math.sin(handlePitch);

    double cx, cy, cz, angVel;
    if (pourTime < approachDur) {
      final t = _easeOut(pourTime / approachDur);
      final startX = _scoopFromPreview ? 0.045 : 0.125;
      final startY = _scoopFromPreview ? 0.194 : 0.198;
      final startZ = _scoopFromPreview ? 0.004 : 0.008;
      final startRoll = _scoopFromPreview ? 0.14 : 0.05;
      cx = startX + (0.004 - startX) * t;
      cy = startY + (0.176 - startY) * t;
      cz = startZ + (-0.006 - startZ) * t;
      _tilt = startRoll + (0.14 - startRoll) * t;
      angVel = 0.3;
    } else if (pourTime < tiltEnd) {
      final raw = ((pourTime - approachDur) / (tiltEnd - approachDur)).clamp(
        0.0,
        1.0,
      );
      final t = _easeInOut(raw);
      final shake = math.sin(raw * math.pi) * math.sin(raw * 22.0) * 0.0010;
      // Roll sideways around the handle axis without lifting the scoop up.
      cx = 0.004;
      cy = 0.176 - 0.004 * t + shake;
      cz = -0.006;
      _tilt = 0.14 + 1.32 * t;
      angVel = 1.45;
    } else if (pourTime < retreatEnd) {
      final t = _easeIn((pourTime - tiltEnd) / (retreatEnd - tiltEnd));
      cx = 0.004 + 0.145 * t;
      cy = 0.172 + 0.050 * t;
      cz = -0.006 + 0.012 * t;
      _tilt = 1.46 - 0.95 * t;
      angVel = 0.0;
    } else {
      pourTime = -1;
      _sincePoured = 0;
      return;
    }

    _lipX = cx - bowl * cp;
    _lipY = cy - bowl * sp;
    _lipZ = cz;

    fluid.updateScoopPearls(
      lipWorldX: cx,
      lipWorldY: cy,
      lipWorldZ: cz,
      scoopTilt: _tilt,
      scoopAngularVel: angVel,
      cupYaw: cupYaw,
    );
  }

  List<double> _scoopUniforms() {
    if (!scooping && !scoopPreview) {
      return const [0, -0.1, 0, 0.0285, 1, 0, 0, 0.0301, 0, -1, 0, 0];
    }
    const handlePitch = 0.08;
    final cp = math.cos(handlePitch);
    final sp = math.sin(handlePitch);
    final cr = math.cos(_tilt);
    final sr = math.sin(_tilt);
    const bowl = bowlOuterRadius;
    final cx = _lipX + bowl * cp;
    final cy = toDrawY(_lipY + bowl * sp);
    final cz = _lipZ;
    return [
      cx,
      cy,
      cz,
      bowlInnerRadius,
      cp,
      -sp,
      0,
      bowlOuterRadius,
      -sp * cr,
      -cp * cr,
      sr,
      1,
    ];
  }

  void _noteSplashes() {
    final tea = fluid.liquidSurfaceY;
    if (tea <= CupSpace.floorY + 0.004) return;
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
