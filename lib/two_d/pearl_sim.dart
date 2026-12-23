import 'dart:math' as math;

/// Shared cup size in meters. Physics and painting use the same numbers.
class CupGeom {
  static const double mouthY = 0.0;
  static const double floorY = 0.145;
  static const double topInnerHalf = 0.043;
  static const double bottomInnerHalf = 0.033;
  static const double wall = 0.0045;
  static const double spawnY = -0.028;
  static const double gravity = 9.8;

  /// Slope dr/dy of the inner cone (positive because top > bottom while y goes down).
  static const double taperSlope =
      (topInnerHalf - bottomInnerHalf) / (floorY - mouthY);

  static double innerHalfAt(double y) {
    final t = ((y - mouthY) / (floorY - mouthY)).clamp(0.0, 1.0);
    return topInnerHalf + (bottomInnerHalf - topInnerHalf) * t;
  }

  static double outerHalfAt(double y) => innerHalfAt(y) + wall;

  static double teaTopForFill(double fill) {
    final clamped = fill.clamp(0.0, 1.0);
    return floorY - (floorY - 0.018) * clamped;
  }
}

enum BobaAmount { few, some, lots }

/// Kinematic 3D boba scoop (slotted ladle) that glides in from the upper-right,
/// cradles the pearls in its hemispherical bowl, tilts over the cup rim to let
/// them cascade smoothly into the tea, and glides back out.
class BobaScoop {
  static const double innerRadius = 0.0285;
  static const double outerRadius = 0.0301;
  static const double handleLength = 0.145;
  static const double handleRadius = 0.0046;

  static const double approachEnd = 0.46;
  static const double pourEnd = 1.32;
  static const double retreatEnd = 1.88;

  // Approach azimuth: from right and slightly back so the open bowl faces the
  // viewer at a flattering 3/4 angle as it tips left into the cup.
  static const double _phi = -0.18;
  static final double hx = math.cos(_phi);
  static final double hz = math.sin(_phi);
  static final double sx = -hz;
  static final double sz = hx;

  double cx = 0.14;
  double cy = -0.09;
  double cz = -0.024;
  double tilt = -0.10;
  bool visible = false;

  // Orthonormal basis of the scoop bowl:
  // U points from pouring lip toward handle along the rim plane.
  // V points out of the open bowl mouth ("bowl up").
  // W points sideways across the bowl.
  double ux = 1, uy = 0, uz = 0;
  double vx = 0, vy = -1, vz = 0;
  double get wx => sx;
  double get wy => 0.0;
  double get wz => sz;

  void update(double time, {required bool enabled}) {
    if (!enabled || time < 0 || time >= retreatEnd) {
      visible = false;
      return;
    }
    visible = true;

    if (time < approachEnd) {
      final t = _easeOutCubic((time / approachEnd).clamp(0.0, 1.0));
      cx = _lerp(0.132, 0.036, t);
      cy = _lerp(-0.088, -0.035, t);
      cz = _lerp(-0.024, -0.006, t);
      tilt = _lerp(-0.10, 0.18, t);
    } else if (time < pourEnd) {
      final raw = ((time - approachEnd) / (pourEnd - approachEnd)).clamp(0.0, 1.0);
      final t = _easeInOutCubic(raw);
      // Subtle barista wrist dip/shake near the end of the tip so the last
      // pearls slide cleanly off the slotted steel bowl.
      final shake = math.sin(raw * math.pi) * math.sin(raw * 20.0) * 0.0012;
      cx = _lerp(0.036, 0.025, t);
      cy = _lerp(-0.035, -0.034, t) + shake;
      cz = _lerp(-0.006, -0.003, t);
      tilt = _lerp(0.18, 1.22, t);
    } else {
      final t = _easeInCubic(
        ((time - pourEnd) / (retreatEnd - pourEnd)).clamp(0.0, 1.0),
      );
      cx = _lerp(0.025, 0.150, t);
      cy = _lerp(-0.034, -0.105, t);
      cz = _lerp(-0.003, -0.028, t);
      tilt = _lerp(1.22, 0.32, t);
    }

    final c = math.cos(tilt);
    final s = math.sin(tilt);
    ux = c * hx;
    uy = -s;
    uz = c * hz;
    vx = -s * hx;
    vy = -c;
    vz = -s * hz;
  }

  (double, double, double) worldFromLocal(double lu, double lv, double lw) {
    return (
      cx + ux * lu + vx * lv + wx * lw,
      cy + uy * lu + vy * lv + wy * lw,
      cz + uz * lu + vz * lv + wz * lw,
    );
  }

  /// Uniforms for glass_cup.frag:
  /// uScoopPos (cx, cy, cz, innerRadius)
  /// uScoopU   (ux, uy, uz, outerRadius)
  /// uScoopV   (vx, vy, vz, visible ? 1 : 0)
  List<double> uniforms() {
    return [
      cx, cy, cz, innerRadius,
      ux, uy, uz, outerRadius,
      vx, vy, vz, visible ? 1.0 : 0.0,
    ];
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
  static double _easeOutCubic(double t) => 1 - math.pow(1 - t, 3).toDouble();
  static double _easeInCubic(double t) => t * t * t;
  static double _easeInOutCubic(double t) =>
      t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;
}

class Pearl {
  Pearl({
    required this.id,
    required this.radius,
    required this.sticky,
    required this.spawnDelay,
    required this.spawnX,
    this.spawnZ = 0,
    this.spawnVx = 0,
    this.spawnVz = 0,
    this.tone = 0.5,
    this.gloss = 0.6,
    this.squash = 1,
    this.inScoop = false,
    this.localU = 0,
    this.localV = 0,
    this.localW = 0,
  });

  final int id;
  final double radius;
  final bool sticky;
  final double spawnDelay;
  final double spawnX;
  final double spawnZ;
  final double spawnVx;
  final double spawnVz;
  final double tone;
  final double gloss;
  final double localU;
  final double localV;
  final double localW;
  double squash;

  double x = 0;
  double y = 0;
  double z = 0;
  double vx = 0;
  double vy = 0;
  double vz = 0;
  bool spawned = false;
  bool inScoop;
  bool stuck = false;
  bool inTea = false;
  bool supported = false;
  double contactX = 0;
  double contactY = 0;
  double contactZ = 0;
}

class Ripple {
  Ripple({
    required this.x,
    required this.z,
    required this.y,
    required this.strength,
  });

  final double x;
  final double z;
  final double y;
  final double strength;
  double age = 0;
}

class PourPlan {
  PourPlan({
    required this.seed,
    required this.amount,
    required this.pearls,
    this.stripeSeed = 1,
    this.useScoop = false,
  });

  final int seed;
  final BobaAmount amount;
  final List<Pearl> pearls;
  final int stripeSeed;
  final bool useScoop;
}

PourPlan buildPour({
  required BobaAmount amount,
  required int seed,
  bool useScoop = true,
}) {
  final rng = math.Random(seed);
  final base = switch (amount) {
    BobaAmount.few => 13,
    BobaAmount.some => 23,
    BobaAmount.lots => 34,
  };
  final jitter = rng.nextInt(5) - 2;
  final count = (base + jitter).clamp(8, 36);

  // Generate radii and pack pearls into a natural non-overlapping 3D mound
  // inside the hemispherical scoop bowl (lu, lv, lw).
  final radii = List<double>.generate(
    count,
    (_) => 0.0068 + rng.nextDouble() * 0.0019,
  );
  final lu = List<double>.filled(count, 0);
  final lv = List<double>.filled(count, 0);
  final lw = List<double>.filled(count, 0);

  for (var i = 0; i < count; i++) {
    final maxR = BobaScoop.innerRadius - radii[i] - 0.0012;
    final a = rng.nextDouble() * math.pi * 2;
    final rr = math.sqrt(rng.nextDouble()) * maxR * 0.86;
    lu[i] = math.cos(a) * rr;
    lw[i] = math.sin(a) * rr;
    // Lower half of hemisphere (lv < 0) up to slightly heaped above the rim.
    lv[i] = -maxR * (0.20 + 0.65 * rng.nextDouble()) + (i / count) * 0.012;
  }

  // Relax positions inside the scoop bowl so the mound looks naturally packed.
  for (var iter = 0; iter < 28; iter++) {
    for (var i = 0; i < count; i++) {
      // Gentle gravity toward the bottom of the bowl (lv negative).
      lv[i] -= 0.0005;
      for (var j = i + 1; j < count; j++) {
        final du = lu[j] - lu[i];
        final dv = lv[j] - lv[i];
        final dw = lw[j] - lw[i];
        final minD = radii[i] + radii[j] + 0.0003;
        final d2 = du * du + dv * dv + dw * dw;
        if (d2 < minD * minD && d2 > 1e-12) {
          final d = math.sqrt(d2);
          final push = (minD - d) * 0.5;
          final nu = du / d, nv = dv / d, nw = dw / d;
          lu[i] -= nu * push;
          lv[i] -= nv * push;
          lw[i] -= nw * push;
          lu[j] += nu * push;
          lv[j] += nv * push;
          lw[j] += nw * push;
        }
      }
      final maxBowl = BobaScoop.innerRadius - radii[i] - 0.0008;
      // Keep inside the spherical bowl shell when below rim, or within mound radius above rim.
      if (lv[i] < 0) {
        final r3 = math.sqrt(lu[i] * lu[i] + lv[i] * lv[i] + lw[i] * lw[i]);
        if (r3 > maxBowl && r3 > 0) {
          final s = maxBowl / r3;
          lu[i] *= s;
          lv[i] *= s;
          lw[i] *= s;
        }
      } else {
        final r2 = math.sqrt(lu[i] * lu[i] + lw[i] * lw[i]);
        final cap = maxBowl * 0.85;
        if (r2 > cap && r2 > 0) {
          lu[i] *= cap / r2;
          lw[i] *= cap / r2;
        }
        if (lv[i] > 0.011) lv[i] = 0.011;
      }
    }
  }

  // Order pearls from the pouring lip (-lu, upper +lv) toward the back (+lu)
  // so front/top pearls cascade out first as the scoop tips.
  final order = List<int>.generate(count, (i) => i);
  final orderJitter = List<double>.generate(
    count,
    (_) => (rng.nextDouble() - 0.5) * 0.008,
  );
  order.sort((a, b) {
    final scoreA = lu[a] - lv[a] * 0.45 + orderJitter[a];
    final scoreB = lu[b] - lv[b] * 0.45 + orderJitter[b];
    return scoreA.compareTo(scoreB);
  });

  final pearls = <Pearl>[];
  var releaseTime = BobaScoop.approachEnd + 0.03;
  final span = (BobaScoop.pourEnd - 0.09) - releaseTime;
  final baseStep = count > 1 ? span / (count - 1) : 0.0;

  for (var rank = 0; rank < count; rank++) {
    final i = order[rank];
    final radius = radii[i];
    final delay = useScoop
        ? (releaseTime +
                  rank * baseStep * 0.86 +
                  rng.nextDouble() * baseStep * 0.45)
              .clamp(BobaScoop.approachEnd + 0.02, BobaScoop.pourEnd - 0.04)
        : rank * (0.04 + rng.nextDouble() * 0.06);

    pearls.add(
      Pearl(
        id: rank,
        radius: radius,
        sticky: false,
        spawnDelay: delay,
        spawnX: lu[i],
        spawnZ: lw[i],
        spawnVx: (rng.nextDouble() * 2 - 1) * 0.028,
        spawnVz: (rng.nextDouble() * 2 - 1) * 0.028,
        tone: rng.nextDouble(),
        gloss: 0.45 + rng.nextDouble() * 0.50,
        inScoop: useScoop,
        localU: lu[i],
        localV: lv[i],
        localW: lw[i],
      ),
    );
  }

  return PourPlan(
    seed: seed,
    amount: amount,
    pearls: pearls,
    stripeSeed: rng.nextInt(1 << 20),
    useScoop: useScoop,
  );
}

class PearlSim {
  PearlSim(this.plan, {this.teaFill = 0.73}) : pearls = plan.pearls {
    if (plan.useScoop) {
      scoop.update(0, enabled: true);
      for (final pearl in pearls) {
        if (pearl.inScoop) {
          pearl.spawned = true;
          final (wx, wy, wz) = scoop.worldFromLocal(
            pearl.localU,
            pearl.localV,
            pearl.localW,
          );
          pearl.x = wx;
          pearl.y = wy;
          pearl.z = wz;
        }
      }
    }
  }

  final PourPlan plan;
  final List<Pearl> pearls;
  final BobaScoop scoop = BobaScoop();
  double teaFill;
  double time = 0;
  double slosh = 0;
  double sloshV = 0;

  /// Angular swirl velocity (rad/s) around the vertical cup axis.
  double swirlOmega = 0;
  double swirlAngle = 0;

  final List<Ripple> ripples = [];

  double get teaTop => CupGeom.teaTopForFill(teaFill) + slosh * 0.0035;

  /// All pearls have been released into the cup (left the scoop).
  bool get allSpawned => pearls.every((p) => p.spawned && !p.inScoop);

  /// Count of pearls that have left the scoop (or spawned in non-scoop mode).
  int get pouredCount =>
      pearls.where((p) => p.spawned && !p.inScoop).length;

  /// Called when the user swipes horizontally across the cup to swirl the drink.
  void addSwirl(double impulse) {
    swirlOmega = (swirlOmega + impulse).clamp(-10.0, 10.0);
    sloshV = (sloshV + impulse * 0.14).clamp(-1.4, 1.4);
    if (ripples.length < 8) {
      ripples.add(
        Ripple(
          x: (impulse.sign) * 0.014,
          z: 0.006,
          y: teaTop,
          strength: (impulse.abs() * 0.045).clamp(0.06, 0.28),
        ),
      );
    }
  }

  void step(double dt) {
    if (dt <= 0) {
      if (!plan.useScoop) _spawnDue();
      return;
    }
    final clamped = dt.clamp(0.0, 1 / 30);
    const substeps = 4;
    final h = clamped / substeps;
    for (var i = 0; i < substeps; i++) {
      _substep(h);
    }
  }

  void _substep(double dt) {
    time += dt;
    scoop.update(time, enabled: plan.useScoop);
    _spawnDue();
    _stepScoopPearls(dt);
    _stepTea(dt);

    // Save pre-integration positions for free pearls and integrate forces.
    for (final pearl in pearls) {
      if (!pearl.spawned || pearl.inScoop) continue;
      pearl.supported = false;

      final wasInTea = pearl.inTea;
      final sub = ((pearl.y + pearl.radius - teaTop) / (2.0 * pearl.radius))
          .clamp(0.0, 1.0);
      pearl.inTea = sub > 0.40;

      if (sub > 0.0) {
        // Smooth Archimedes buoyancy + viscous tea drag + gentle swirl current.
        final effGravity = CupGeom.gravity * (1.0 - 0.77 * sub);
        pearl.vy += effGravity * dt;
        pearl.vx += (-pearl.z * swirlOmega * 2.2 + sloshV * 0.36) * sub * dt;
        pearl.vz += (pearl.x * swirlOmega * 2.2) * sub * dt;
        _applyTeaDrag(pearl, dt, sub);
      } else {
        pearl.vy += CupGeom.gravity * dt;
      }

      pearl.x += pearl.vx * dt;
      pearl.y += pearl.vy * dt;
      pearl.z += pearl.vz * dt;
      pearl.squash += (1.0 - pearl.squash) * 9.5 * dt;

      if (!wasInTea && pearl.inTea && pearl.vy > 0.05) {
        ripples.add(
          Ripple(
            x: pearl.x,
            z: pearl.z,
            y: teaTop,
            strength: pearl.vy.clamp(0.08, 0.42),
          ),
        );
        sloshV += (pearl.vx * 0.25 + pearl.x * 1.4) * 0.35;
        swirlOmega += (pearl.x * pearl.vz - pearl.z * pearl.vx) * 28.0;
        pearl.squash = 0.88;
        pearl.vy *= 0.44;
        pearl.vx *= 0.62;
        pearl.vz *= 0.62;
      }
    }

    // 8 PBD projection iterations (positions ONLY — prevents exponential
    // friction freeze so pearls roll smoothly into pockets without overlapping).
    for (var iter = 0; iter < 8; iter++) {
      _projectPearls();
      for (final pearl in pearls) {
        if (!pearl.spawned || pearl.inScoop) continue;
        _projectCup(pearl);
      }
    }

    // Apply velocity restitution & Coulomb friction ONCE per substep.
    _resolvePearlVelocities();
    for (final pearl in pearls) {
      if (!pearl.spawned || pearl.inScoop) continue;
      _resolveCupVelocity(pearl, dt);
      _settle(pearl, dt);
    }
  }

  void _stepScoopPearls(double dt) {
    if (!plan.useScoop) return;
    for (final pearl in pearls) {
      if (!pearl.inScoop) continue;

      if (time >= pearl.spawnDelay) {
        // Release smoothly right off the tilted pouring lip into the cup mouth!
        final lipU = -(BobaScoop.innerRadius - pearl.radius * 0.25);
        final lipV = 0.0025;
        final lipW = pearl.localW * 0.52;
        final (wx, wy, wz) = scoop.worldFromLocal(lipU, lipV, lipW);
        pearl.x = wx;
        pearl.y = wy;
        pearl.z = wz;
        pearl.inScoop = false;

        // Slide velocity off the curved ladle lip aimed cleanly inside the cup.
        final slideSpeed = 0.105 + pearl.tone * 0.035;
        pearl.vx =
            -scoop.ux * slideSpeed -
            pearl.x * 1.15 +
            pearl.spawnVx * 0.65;
        pearl.vy =
            (-scoop.uy * slideSpeed).clamp(0.06, 0.22) + 0.045;
        pearl.vz =
            -scoop.uz * slideSpeed -
            pearl.z * 1.15 +
            pearl.spawnVz * 0.65;
        continue;
      }

      // Over the final 0.18s before release, slide forward inside the bowl
      // toward the pouring lip so the cascade looks continuous.
      final lead = ((time - (pearl.spawnDelay - 0.18)) / 0.18).clamp(0.0, 1.0);
      final slide = lead * lead * (3.0 - 2.0 * lead);
      final lipU = -(BobaScoop.innerRadius - pearl.radius * 0.25);
      final curU = pearl.localU + (lipU - pearl.localU) * slide;
      final curV = pearl.localV + (0.0025 - pearl.localV) * slide;
      final curW = pearl.localW + (pearl.localW * 0.52 - pearl.localW) * slide;

      final (nx, ny, nz) = scoop.worldFromLocal(curU, curV, curW);
      if (dt > 1e-6) {
        pearl.vx = (nx - pearl.x) / dt;
        pearl.vy = (ny - pearl.y) / dt;
        pearl.vz = (nz - pearl.z) / dt;
      }
      pearl.x = nx;
      pearl.y = ny;
      pearl.z = nz;
    }
  }

  void _applyTeaDrag(Pearl pearl, double dt, double submerged) {
    final speed = math.sqrt(
      pearl.vx * pearl.vx + pearl.vy * pearl.vy + pearl.vz * pearl.vz,
    );
    final damp = math.exp(-(6.8 + 16.5 * speed) * submerged * dt);
    pearl.vx *= damp;
    pearl.vy *= damp;
    pearl.vz *= damp;
  }

  void _stepTea(double dt) {
    sloshV += (-18.0 * slosh - 4.2 * sloshV) * dt;
    slosh = (slosh + sloshV * dt).clamp(-1.0, 1.0);

    swirlOmega *= math.exp(-1.85 * dt);
    if (swirlOmega.abs() < 0.005) swirlOmega = 0;
    swirlAngle += swirlOmega * dt;

    for (final ripple in ripples) {
      ripple.age += dt;
    }
    ripples.removeWhere((ripple) => ripple.age > 0.78);
  }

  void _spawnDue() {
    if (plan.useScoop) return;
    for (final pearl in pearls) {
      if (pearl.spawned || time < pearl.spawnDelay) continue;
      pearl.spawned = true;
      pearl.x = pearl.spawnX;
      pearl.y = CupGeom.spawnY;
      pearl.z = pearl.spawnZ;
      pearl.vx = pearl.spawnVx;
      pearl.vy = 0.04;
      pearl.vz = pearl.spawnVz;
    }
  }

  void _projectCup(Pearl pearl) {
    final floor = CupGeom.floorY - pearl.radius;
    if (pearl.y >= floor) {
      pearl.y = floor;
      pearl.supported = true;
    }

    if (pearl.y + pearl.radius < CupGeom.mouthY) return;

    final maxR = CupGeom.innerHalfAt(pearl.y) - pearl.radius;
    final radial = math.sqrt(pearl.x * pearl.x + pearl.z * pearl.z);
    if (radial > maxR && radial > 1e-9) {
      final over = radial - maxR;
      final rx = pearl.x / radial;
      final rz = pearl.z / radial;
      // Push inward along the tapered cone normal (slightly upward as well as
      // radially inward) so pearls never wedge into the lower corner.
      pearl.x = rx * maxR;
      pearl.z = rz * maxR;
      final lift = over * CupGeom.taperSlope * 0.5;
      if (pearl.y - lift <= floor) {
        pearl.y -= lift;
      }
    }
  }

  void _projectPearls() {
    final n = pearls.length;
    for (var i = 0; i < n; i++) {
      final a = pearls[i];
      if (!a.spawned || a.inScoop) continue;
      for (var j = i + 1; j < n; j++) {
        final b = pearls[j];
        if (!b.spawned || b.inScoop) continue;
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        final dz = b.z - a.z;
        final minDist = a.radius + b.radius;
        final distSq = dx * dx + dy * dy + dz * dz;
        if (distSq >= minDist * minDist) continue;

        double nx, ny, nz, overlap;
        if (distSq < 1e-12) {
          nx = 1.0;
          ny = 0.0;
          nz = 0.0;
          overlap = minDist;
        } else {
          final dist = math.sqrt(distSq);
          nx = dx / dist;
          ny = dy / dist;
          nz = dz / dist;
          overlap = minDist - dist;
        }

        // Height-aware weighting: lower pearls (larger y) yield less so upper
        // pearls stack cleanly instead of mashing bottom pearls into the floor.
        final aFloor = a.y >= CupGeom.floorY - a.radius - 0.0008;
        final bFloor = b.y >= CupGeom.floorY - b.radius - 0.0008;
        double aShare = 0.5;
        if (aFloor && !bFloor) {
          aShare = 0.12;
        } else if (bFloor && !aFloor) {
          aShare = 0.88;
        } else if ((a.y - b.y).abs() > 0.002) {
          aShare = a.y > b.y ? 0.30 : 0.70;
        }
        final bShare = 1.0 - aShare;

        a.x -= nx * overlap * aShare;
        a.y -= ny * overlap * aShare;
        a.z -= nz * overlap * aShare;
        b.x += nx * overlap * bShare;
        b.y += ny * overlap * bShare;
        b.z += nz * overlap * bShare;

        // Mark upper pearl as supported if resting on a lower pearl.
        if (ny > 0.38 && b.supported) a.supported = true;
        if (ny < -0.38 && a.supported) b.supported = true;
      }
    }
  }

  void _resolvePearlVelocities() {
    final n = pearls.length;
    for (var i = 0; i < n; i++) {
      final a = pearls[i];
      if (!a.spawned || a.inScoop) continue;
      for (var j = i + 1; j < n; j++) {
        final b = pearls[j];
        if (!b.spawned || b.inScoop) continue;
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        final dz = b.z - a.z;
        final touch = a.radius + b.radius + 0.00035;
        final distSq = dx * dx + dy * dy + dz * dz;
        if (distSq > touch * touch || distSq < 1e-12) continue;

        final dist = math.sqrt(distSq);
        final nx = dx / dist;
        final ny = dy / dist;
        final nz = dz / dist;

        if (ny > 0.38 && (b.supported || b.y >= CupGeom.floorY - b.radius - 0.001)) {
          a.supported = true;
        } else if (ny < -0.38 && (a.supported || a.y >= CupGeom.floorY - a.radius - 0.001)) {
          b.supported = true;
        }

        final rvx = b.vx - a.vx;
        final rvy = b.vy - a.vy;
        final rvz = b.vz - a.vz;
        final vn = rvx * nx + rvy * ny + rvz * nz;
        if (vn >= 0) continue;

        // Chewy tapioca: very soft bounce + slippery syrup-coated tangential slide!
        final bounce = (-vn > 0.14) ? 0.10 : 0.0;
        final jn = -(1.0 + bounce) * vn * 0.5;
        a.vx -= jn * nx;
        a.vy -= jn * ny;
        a.vz -= jn * nz;
        b.vx += jn * nx;
        b.vy += jn * ny;
        b.vz += jn * nz;

        // Gentle syrup tangential friction so pearls roll smoothly off tops into gaps.
        final tvx = rvx - vn * nx;
        final tvy = rvy - vn * ny;
        final tvz = rvz - vn * nz;
        const mu = 0.08;
        a.vx += tvx * mu;
        a.vy += tvy * mu;
        a.vz += tvz * mu;
        b.vx -= tvx * mu;
        b.vy -= tvy * mu;
        b.vz -= tvz * mu;
      }
    }
  }

  void _resolveCupVelocity(Pearl pearl, double dt) {
    final floor = CupGeom.floorY - pearl.radius;
    if (pearl.y >= floor - 1e-5) {
      pearl.supported = true;
      if (pearl.vy > 0) {
        if (pearl.vy > 0.16) {
          pearl.squash = 0.85;
          pearl.vy = -pearl.vy * 0.09;
        } else {
          pearl.vy = 0;
        }
      }
      // Smooth rate-independent floor rolling friction (once per substep!).
      final rollDamp = math.exp(-4.2 * dt);
      pearl.vx *= rollDamp;
      pearl.vz *= rollDamp;
    }

    if (pearl.y + pearl.radius < CupGeom.mouthY) return;
    final maxR = CupGeom.innerHalfAt(pearl.y) - pearl.radius;
    final radial = math.sqrt(pearl.x * pearl.x + pearl.z * pearl.z);
    if (radial >= maxR - 1e-4 && radial > 1e-9) {
      final k = CupGeom.taperSlope;
      final invLen = 1.0 / math.sqrt(1.0 + k * k);
      // Outward wall normal in 3D: (rx, +k, rz) / sqrt(1 + k^2)
      final nx = (pearl.x / radial) * invLen;
      final ny = k * invLen;
      final nz = (pearl.z / radial) * invLen;
      final vn = pearl.vx * nx + pearl.vy * ny + pearl.vz * nz;
      if (vn > 0) {
        const bounce = 0.08;
        pearl.vx -= (1.0 + bounce) * vn * nx;
        pearl.vy -= (1.0 + bounce) * vn * ny;
        pearl.vz -= (1.0 + bounce) * vn * nz;
      }
      final wallDamp = math.exp(-2.4 * dt);
      pearl.vx *= wallDamp;
      pearl.vz *= wallDamp;
    }
  }

  void _settle(Pearl pearl, double dt) {
    // Only damp micro-jitter when the pearl is actually resting on a support,
    // so sinking pearls never freeze mid-liquid!
    if (!pearl.supported) return;
    final speed = math.sqrt(
      pearl.vx * pearl.vx + pearl.vy * pearl.vy + pearl.vz * pearl.vz,
    );
    if (speed < 0.022 && swirlOmega.abs() < 0.15) {
      final sleep = math.exp(-18.0 * dt);
      pearl.vx *= sleep;
      pearl.vy *= sleep;
      pearl.vz *= sleep;
    }
  }
}
