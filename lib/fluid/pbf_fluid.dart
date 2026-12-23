import 'dart:math' as math;
import 'dart:typed_data';

import 'cup_space.dart';

/// Position-based fluid for the tea, plus rigid pearls with realistic scoop-bowl
/// critical-angle slip, free-fall gravity, splash coupling, and liquid buoyancy/drag.
class PbfFluid {
  PbfFluid({this.particleCount = 960, this.pearlCount = 36, int seed = 7})
    : _rng = math.Random(seed) {
    _allocate();
    reset();
  }

  final int particleCount;
  final int pearlCount;
  final math.Random _rng;

  late Float32List px, py, pz;
  late Float32List vx, vy, vz;
  late Float32List predX, predY, predZ;
  late Float32List lambda;
  late Float32List dx, dy, dz;
  late Float32List _oldVx, _oldVy, _oldVz;

  late Float32List pearlX, pearlY, pearlZ;
  late Float32List pearlVx, pearlVy, pearlVz;
  late Float32List pearlDelay;
  late Uint8List pearlInScoop;
  late Uint8List _pearlSplashed;
  late Float32List pearlLocalX, pearlLocalY, pearlLocalZ;
  late Float32List pearlSlipAngle;
  double _pearlPourElapsed = double.infinity;

  double viscosity = 0.18;
  double yawRate = 0.24;
  double _accum = 0;

  static const double _h = 0.0135;
  static const double _h2 = _h * _h;
  static const int _iterations = 4;
  static const double _poly6Scale =
      1.56668147106 / (_h2 * _h2 * _h2 * _h2 * _h);
  static const double _spikyScale = -14.323944878 / (_h2 * _h2 * _h2);

  static const int _gridX = 10, _gridY = 14, _gridZ = 10;
  static const int _cells = _gridX * _gridY * _gridZ;
  final Int32List _cellStart = Int32List(_cells + 1);
  late Int32List _cellOf, _sorted;

  late Int32List _nearStart;
  Int32List _near = Int32List(0);
  double _restDensity = 0;

  void _allocate() {
    px = Float32List(particleCount);
    py = Float32List(particleCount);
    pz = Float32List(particleCount);
    vx = Float32List(particleCount);
    vy = Float32List(particleCount);
    vz = Float32List(particleCount);
    predX = Float32List(particleCount);
    predY = Float32List(particleCount);
    predZ = Float32List(particleCount);
    lambda = Float32List(particleCount);
    dx = Float32List(particleCount);
    dy = Float32List(particleCount);
    dz = Float32List(particleCount);
    _oldVx = Float32List(particleCount);
    _oldVy = Float32List(particleCount);
    _oldVz = Float32List(particleCount);
    _cellOf = Int32List(particleCount);
    _sorted = Int32List(particleCount);
    _nearStart = Int32List(particleCount + 1);

    pearlX = Float32List(pearlCount);
    pearlY = Float32List(pearlCount);
    pearlZ = Float32List(pearlCount);
    pearlVx = Float32List(pearlCount);
    pearlVy = Float32List(pearlCount);
    pearlVz = Float32List(pearlCount);
    pearlDelay = Float32List(pearlCount);
    pearlInScoop = Uint8List(pearlCount);
    _pearlSplashed = Uint8List(pearlCount);
    pearlLocalX = Float32List(pearlCount);
    pearlLocalY = Float32List(pearlCount);
    pearlLocalZ = Float32List(pearlCount);
    pearlSlipAngle = Float32List(pearlCount);
  }

  void reset() {
    var i = 0;
    const spacing = 0.0086;
    for (
      var y = CupSpace.floorY + 0.008;
      y < CupSpace.fillHeight && i < particleCount;
      y += spacing
    ) {
      final radius =
          CupSpace.innerRadiusAt(y) - CupSpace.particleRadius - 0.001;
      for (var x = -radius; x <= radius && i < particleCount; x += spacing) {
        for (var z = -radius; z <= radius && i < particleCount; z += spacing) {
          if (x * x + z * z > radius * radius) continue;
          px[i] = x + (_rng.nextDouble() - 0.5) * 0.0012;
          py[i] = y + (_rng.nextDouble() - 0.5) * 0.0012;
          pz[i] = z + (_rng.nextDouble() - 0.5) * 0.0012;
          vx[i] = 0;
          vy[i] = 0;
          vz[i] = 0;
          i++;
        }
      }
    }
    while (i < particleCount) {
      final y = CupSpace.floorY + 0.02 + _rng.nextDouble() * 0.06;
      final radius = CupSpace.innerRadiusAt(y) * 0.6;
      final a = _rng.nextDouble() * math.pi * 2;
      final r = math.sqrt(_rng.nextDouble()) * radius;
      px[i] = math.cos(a) * r;
      py[i] = y;
      pz[i] = math.sin(a) * r;
      vx[i] = vy[i] = vz[i] = 0;
      i++;
    }

    // Place settled pearls naturally including outer ring touching the glass wall
    // so pearls visibly press against the clear cup right on startup!
    for (var p = 0; p < pearlCount; p++) {
      final layer = p ~/ 12;
      final slot = p % 12;
      final y = CupSpace.floorY + CupSpace.pearlRadius + layer * 0.0096;
      final wallR = CupSpace.innerRadiusAt(y) - CupSpace.pearlRadius - 0.0003;
      double r;
      double a;
      if (slot < 9) {
        a = slot * (math.pi * 2 / 9) + layer * 0.42;
        r = wallR - (_rng.nextDouble() * 0.0018);
      } else {
        a = (slot - 9) * (math.pi * 2 / 3) + layer * 0.9;
        r = wallR * 0.42;
      }
      pearlX[p] = math.cos(a) * r;
      pearlZ[p] = math.sin(a) * r;
      pearlY[p] = y;
      pearlVx[p] = pearlVy[p] = pearlVz[p] = 0;
      pearlDelay[p] = 0;
      pearlInScoop[p] = 0;
      _pearlSplashed[p] = 1;
    }
    _pearlPourElapsed = double.infinity;

    _findNeighbors(px, py, pz);
    var sum = 0.0;
    for (var n = 0; n < particleCount; n++) {
      sum += _density(n);
    }
    _restDensity = math.max(1.0, (sum / particleCount) * 0.44);
  }

  /// Packs all [pearlCount] pearls into a physical non-overlapping 3D mound
  /// inside the scoop bowl (`bowlCenterX = 0.0273`, `innerRadius = 0.0255`)
  /// and assigns each pearl a critical tilt angle (`34°..70°`) based on its
  /// position along the scoop so NO pearl falls before the ladle actually turns!
  void beginScoopPour({required int seed}) {
    final rng = math.Random(seed);
    const bowlCenter = 0.0273;
    const bowlInner = 0.0255;
    const pr = CupSpace.pearlRadius;
    final maxR = bowlInner - pr - 0.0006;

    final lx = Float32List(pearlCount);
    final ly = Float32List(pearlCount);
    final lz = Float32List(pearlCount);

    for (var i = 0; i < pearlCount; i++) {
      final a = rng.nextDouble() * math.pi * 2.0;
      final rr = math.sqrt(rng.nextDouble()) * maxR * 0.88;
      lx[i] = math.cos(a) * rr;
      lz[i] = math.sin(a) * rr;
      ly[i] = -maxR * (0.20 + 0.65 * rng.nextDouble()) + (i / pearlCount) * 0.011;
    }

    // Relax 25 iterations inside the spherical scoop bowl so zero pearls overlap
    for (var iter = 0; iter < 25; iter++) {
      for (var i = 0; i < pearlCount; i++) {
        ly[i] -= 0.0004;
        for (var j = i + 1; j < pearlCount; j++) {
          final du = lx[j] - lx[i];
          final dv = ly[j] - ly[i];
          final dw = lz[j] - lz[i];
          const minD = pr * 2.02;
          final d2 = du * du + dv * dv + dw * dw;
          if (d2 < minD * minD && d2 > 1e-12) {
            final d = math.sqrt(d2);
            final push = (minD - d) * 0.5;
            final nu = du / d, nv = dv / d, nw = dw / d;
            lx[i] -= nu * push;
            ly[i] -= nv * push;
            lz[i] -= nw * push;
            lx[j] += nu * push;
            ly[j] += nv * push;
            lz[j] += nw * push;
          }
        }
        if (ly[i] < 0) {
          final r3 = math.sqrt(lx[i] * lx[i] + ly[i] * ly[i] + lz[i] * lz[i]);
          if (r3 > maxR && r3 > 0) {
            final s = maxR / r3;
            lx[i] *= s;
            ly[i] *= s;
            lz[i] *= s;
          }
        } else {
          final r2 = math.sqrt(lx[i] * lx[i] + lz[i] * lz[i]);
          final cap = maxR * 0.85;
          if (r2 > cap && r2 > 0) {
            lx[i] *= cap / r2;
            lz[i] *= cap / r2;
          }
          if (ly[i] > 0.009) ly[i] = 0.009;
        }
      }
    }

    // Sort pearls from front pouring lip (lx negative, ly high) to back (+lx)
    final order = List<int>.generate(pearlCount, (i) => i);
    final jitter = List<double>.generate(
      pearlCount,
      (_) => (rng.nextDouble() - 0.5) * 0.005,
    );
    order.sort((a, b) {
      final sa = lx[a] - ly[a] * 0.45 + jitter[a];
      final sb = lx[b] - ly[b] * 0.45 + jitter[b];
      return sa.compareTo(sb);
    });

    for (var rank = 0; rank < pearlCount; rank++) {
      final idx = order[rank];
      // Relative to pouring lip at (0, 0, 0), bowl center is at +bowlCenter!
      pearlLocalX[idx] = bowlCenter + lx[idx];
      pearlLocalY[idx] = ly[idx];
      pearlLocalZ[idx] = lz[idx];
      // Critical slip angle: first pearl slips at 35° (0.61 rad), last at 71° (1.24 rad)!
      final frac = pearlCount > 1 ? rank / (pearlCount - 1) : 0.0;
      pearlSlipAngle[idx] = 0.61 + frac * 0.63 + (rng.nextDouble() - 0.5) * 0.03;
      pearlInScoop[idx] = 1;
      _pearlSplashed[idx] = 0;
      pearlDelay[idx] = 0;
      pearlVx[idx] = pearlVy[idx] = pearlVz[idx] = 0;
    }
    _pearlPourElapsed = double.infinity;
  }

  /// Updates pearls riding inside the 3D scoop and releases each pearl at the
  /// pouring lip the exact moment [scoopTilt] reaches its critical slip angle!
  void updateScoopPearls({
    required double lipWorldX,
    required double lipWorldY,
    required double lipWorldZ,
    required double scoopTilt,
    required double scoopAngularVel,
    required double cupYaw,
  }) {
    final ct = math.cos(scoopTilt);
    final st = math.sin(scoopTilt);
    final cy = math.cos(-cupYaw);
    final sy = math.sin(-cupYaw);

    for (var i = 0; i < pearlCount; i++) {
      if (pearlInScoop[i] == 0) continue;

      final crit = pearlSlipAngle[i];
      if (scoopTilt >= crit) {
        // Release right off the pouring lip into free-fall inside the cup!
        pearlInScoop[i] = 0;
        final lipLocalZ = pearlLocalZ[i] * 0.55;
        final wx = lipWorldX + 0.003 * ct;
        final wy = lipWorldY + 0.003 * st;
        final wz = lipWorldZ + lipLocalZ;

        // Transform world position into spinning cup-local coordinates
        pearlX[i] = wx * cy - wz * sy;
        pearlY[i] = wy;
        pearlZ[i] = wx * sy + wz * cy;

        // Physical slide velocity down the tilted ladle floor (-cos tilt, -sin tilt)
        final slideSpeed = 0.24 + (i % 5) * 0.022 + scoopAngularVel * 0.025;
        final wvx = -ct * slideSpeed - wx * 1.6 + ((i % 7) - 3) * 0.009;
        final wvy = -st * slideSpeed - 0.06;
        final wvz = -wz * 1.6 + ((i % 5) - 2) * 0.011;

        pearlVx[i] = wvx * cy - wvz * sy;
        pearlVy[i] = wvy;
        pearlVz[i] = wvx * sy + wvz * cy;
        continue;
      }

      // Within 16° (0.28 rad) of critical slip angle, smoothly roll down the
      // inner curve of the tilted bowl toward the pouring lip (0.003, 0.002).
      final lead = ((scoopTilt - (crit - 0.28)) / 0.28).clamp(0.0, 1.0);
      final slide = lead * lead * (3.0 - 2.0 * lead);
      final lx = pearlLocalX[i] + (0.004 - pearlLocalX[i]) * slide;
      final ly = pearlLocalY[i] + (0.002 - pearlLocalY[i]) * slide;
      final lz = pearlLocalZ[i] * (1.0 - 0.42 * slide);

      // Rotate by +scoopTilt around +Z and translate by lipWorld
      final wx = lipWorldX + lx * ct - ly * st;
      final wy = lipWorldY + lx * st + ly * ct;
      final wz = lipWorldZ + lz;

      pearlX[i] = wx * cy - wz * sy;
      pearlY[i] = wy;
      pearlZ[i] = wx * sy + wz * cy;
    }
  }

  void step(double dt) {
    _accum += dt.clamp(0.0, 1 / 30);
    const frame = 1 / 60;
    const substeps = 3;
    const h = frame / substeps;
    var guard = 0;
    while (_accum >= frame && guard < 2) {
      for (var s = 0; s < substeps; s++) {
        _substep(h);
      }
      _holdFill();
      _accum -= frame;
      guard++;
    }
  }

  void _holdFill() {
    final ys = [for (var i = 0; i < particleCount; i++) py[i]]..sort();
    final surface = ys[(ys.length * 0.9).floor()];
    final target = CupSpace.fillHeight * 0.97;
    if (surface >= target) return;
    final lift = ((target - surface) * 0.12).clamp(0.0, 0.0024);
    for (var i = 0; i < particleCount; i++) {
      py[i] = (py[i] + lift).clamp(
        CupSpace.floorY + CupSpace.particleRadius,
        CupSpace.lidY - CupSpace.particleRadius,
      );
    }
  }

  void _substep(double dt) {
    for (var i = 0; i < particleCount; i++) {
      _applyForces(i, dt, px[i], py[i], pz[i], vx, vy, vz);
      predX[i] = px[i] + vx[i] * dt;
      predY[i] = py[i] + vy[i] * dt;
      predZ[i] = pz[i] + vz[i] * dt;
      _collideParticle(i, predX, predY, predZ, vx, vy, vz);
    }

    _findNeighbors(predX, predY, predZ);
    for (var iter = 0; iter < _iterations; iter++) {
      _solveLambdas();
      _solveDeltas();
      const maxDelta = _h * 0.18;
      for (var i = 0; i < particleCount; i++) {
        final len = math.sqrt(dx[i] * dx[i] + dy[i] * dy[i] + dz[i] * dz[i]);
        if (len > maxDelta) {
          final scale = maxDelta / len;
          dx[i] *= scale;
          dy[i] *= scale;
          dz[i] *= scale;
        }
        predX[i] += dx[i];
        predY[i] += dy[i];
        predZ[i] += dz[i];
        _collideParticle(i, predX, predY, predZ, vx, vy, vz);
      }
    }

    final invDt = dt > 1e-6 ? 1 / dt : 0.0;
    const maxSpeed = 1.8;
    for (var i = 0; i < particleCount; i++) {
      vx[i] = (predX[i] - px[i]) * invDt;
      vy[i] = (predY[i] - py[i]) * invDt;
      vz[i] = (predZ[i] - pz[i]) * invDt;
      final speed = math.sqrt(vx[i] * vx[i] + vy[i] * vy[i] + vz[i] * vz[i]);
      if (speed > maxSpeed) {
        final scale = maxSpeed / speed;
        vx[i] *= scale;
        vy[i] *= scale;
        vz[i] *= scale;
      }
      px[i] = predX[i];
      py[i] = predY[i];
      pz[i] = predZ[i];
    }

    _applyViscosity();
    _stepPearls(dt);
  }

  void _applyForces(
    int i,
    double dt,
    double x,
    double y,
    double z,
    Float32List velX,
    Float32List velY,
    Float32List velZ,
  ) {
    final omega = yawRate;
    velX[i] += (omega * omega * x + 2 * omega * velZ[i]) * dt;
    velZ[i] += (omega * omega * z - 2 * omega * velX[i]) * dt;
    velY[i] -= CupSpace.gravity * dt;
  }

  void _stepPearls(double dt) {
    if (_pearlPourElapsed.isFinite) _pearlPourElapsed += dt;
    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;

      final inLiquid = pearlY[i] <= CupSpace.fillHeight + CupSpace.pearlRadius * 0.5;
      if (!inLiquid) {
        // Pure air free-fall under 9.81 m/s^2 gravity!
        pearlVy[i] -= CupSpace.gravity * dt;
      } else {
        // Splash coupling on first liquid entry!
        if (_pearlSplashed[i] == 0 && pearlVy[i] < -0.10) {
          _pearlSplashed[i] = 1;
          _splashFluid(pearlX[i], pearlY[i], pearlZ[i], pearlVy[i]);
          pearlVy[i] *= 0.44;
          pearlVx[i] *= 0.65;
          pearlVz[i] *= 0.65;
        }
        // Archimedes buoyancy in milk tea (tapioca ~1.14 g/cm^3 vs milk tea ~1.03)
        final omega = yawRate;
        pearlVx[i] += (omega * omega * pearlX[i] + 2 * omega * pearlVz[i]) * dt;
        pearlVz[i] += (omega * omega * pearlZ[i] - 2 * omega * pearlVx[i]) * dt;
        pearlVy[i] -= CupSpace.gravity * 0.28 * dt;

        // Viscous quadratic + linear tea drag
        final spd = math.sqrt(
          pearlVx[i] * pearlVx[i] +
              pearlVy[i] * pearlVy[i] +
              pearlVz[i] * pearlVz[i],
        );
        final damp = math.exp(-(6.2 + 15.0 * spd) * dt);
        pearlVx[i] *= damp;
        pearlVy[i] *= damp;
        pearlVz[i] *= damp;

        // Couple gently to nearby PBF fluid current
        var sx = 0.0, sy = 0.0, sz = 0.0, w = 0.0;
        for (var n = 0; n < particleCount; n++) {
          final ddx = pearlX[i] - px[n];
          final ddy = pearlY[i] - py[n];
          final ddz = pearlZ[i] - pz[n];
          final d2 = ddx * ddx + ddy * ddy + ddz * ddz;
          if (d2 > 0.00028) continue;
          final weight = 1.0 - math.sqrt(d2) / 0.0167;
          sx += vx[n] * weight;
          sy += vy[n] * weight;
          sz += vz[n] * weight;
          w += weight;
        }
        if (w > 0) {
          pearlVx[i] += ((sx / w) - pearlVx[i]) * 0.14;
          pearlVy[i] += ((sy / w) - pearlVy[i]) * 0.08;
          pearlVz[i] += ((sz / w) - pearlVz[i]) * 0.14;
        }
      }

      pearlX[i] += pearlVx[i] * dt;
      pearlY[i] += pearlVy[i] * dt;
      pearlZ[i] += pearlVz[i] * dt;
    }

    for (var iter = 0; iter < 5; iter++) {
      for (var i = 0; i < pearlCount; i++) {
        if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
        _collidePearl(i, applyDamping: iter == 0);
        for (var j = i + 1; j < pearlCount; j++) {
          if (!pearlActive(j) || pearlInScoop[j] == 1) continue;
          _separatePearls(i, j);
        }
      }
    }
    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
      _collidePearl(i, applyDamping: false);
    }
  }

  void _splashFluid(double sx, double sy, double sz, double impactVy) {
    const splashR2 = 0.024 * 0.024;
    final mag = (-impactVy).clamp(0.1, 0.8);
    for (var n = 0; n < particleCount; n++) {
      final dy = py[n] - sy;
      if (dy.abs() > 0.024) continue;
      final ddx = px[n] - sx;
      final ddz = pz[n] - sz;
      final d2 = ddx * ddx + dy * dy + ddz * ddz;
      if (d2 >= splashR2 || d2 < 1e-10) continue;
      final d = math.sqrt(d2);
      final falloff = 1.0 - d / 0.024;
      vx[n] += (ddx / d) * mag * falloff * 0.55;
      vz[n] += (ddz / d) * mag * falloff * 0.55;
      vy[n] += mag * falloff * 0.35;
    }
  }

  bool pearlActive(int i) =>
      !_pearlPourElapsed.isFinite || _pearlPourElapsed >= pearlDelay[i];

  /// Legacy deterministic staggered pour above the drink (used by unit tests).
  void pourPearls({required int seed}) {
    final rng = math.Random(seed);
    final order = List<int>.generate(pearlCount, (i) => i)..shuffle(rng);
    for (var rank = 0; rank < order.length; rank++) {
      final i = order[rank];
      final angle = rng.nextDouble() * math.pi * 2;
      final radius = math.sqrt(rng.nextDouble()) * 0.012;
      pearlX[i] = math.cos(angle) * radius - 0.004;
      pearlY[i] = 0.168 + rng.nextDouble() * 0.008;
      pearlZ[i] = math.sin(angle) * radius;
      pearlVx[i] = (rng.nextDouble() - 0.5) * 0.055;
      pearlVy[i] = -0.04 - rng.nextDouble() * 0.06;
      pearlVz[i] = (rng.nextDouble() - 0.5) * 0.055;
      pearlDelay[i] = rank * 0.028 + rng.nextDouble() * 0.015;
      pearlInScoop[i] = 0;
      _pearlSplashed[i] = 0;
    }
    _pearlPourElapsed = 0;
  }

  void _collideParticle(
    int i,
    Float32List x,
    Float32List y,
    Float32List z,
    Float32List velX,
    Float32List velY,
    Float32List velZ,
  ) {
    final r = CupSpace.particleRadius;
    if (y[i] < CupSpace.floorY + r) {
      y[i] = CupSpace.floorY + r;
      if (velY[i] < 0) velY[i] *= -0.08;
    }
    if (y[i] > CupSpace.lidY - r) {
      y[i] = CupSpace.lidY - r;
      if (velY[i] > 0) velY[i] *= -0.04;
    }
    final maxR = CupSpace.innerRadiusAt(y[i]) - r;
    final rad = math.sqrt(x[i] * x[i] + z[i] * z[i]);
    if (rad > maxR && rad > 1e-8) {
      final scale = maxR / rad;
      final nx = x[i] / rad;
      final nz = z[i] / rad;
      x[i] *= scale;
      z[i] *= scale;
      final vn = velX[i] * nx + velZ[i] * nz;
      if (vn > 0) {
        velX[i] -= vn * nx * 1.15;
        velZ[i] -= vn * nz * 1.15;
      }
    }
  }

  void _collidePearl(int i, {required bool applyDamping}) {
    final r = CupSpace.pearlRadius;
    if (pearlY[i] < CupSpace.floorY + r) {
      pearlY[i] = CupSpace.floorY + r;
      if (applyDamping) {
        if (pearlVy[i] < 0) pearlVy[i] *= -0.10;
        pearlVx[i] *= 0.88;
        pearlVz[i] *= 0.88;
      }
    }
    // Only constrain inside cup wall when below or near the cup rim!
    if (pearlY[i] <= CupSpace.rimY + r * 0.5) {
      final maxR = CupSpace.innerRadiusAt(pearlY[i]) - r;
      final rad = math.sqrt(pearlX[i] * pearlX[i] + pearlZ[i] * pearlZ[i]);
      if (rad > maxR && rad > 1e-8) {
        final scale = maxR / rad;
        final nx = pearlX[i] / rad;
        final nz = pearlZ[i] / rad;
        pearlX[i] *= scale;
        pearlZ[i] *= scale;
        if (applyDamping) {
          final vn = pearlVx[i] * nx + pearlVz[i] * nz;
          if (vn > 0) {
            pearlVx[i] -= vn * nx * 1.12;
            pearlVz[i] -= vn * nz * 1.12;
          }
        }
      }
    }
  }

  void _separatePearls(int i, int j) {
    final ddx = pearlX[j] - pearlX[i];
    final ddy = pearlY[j] - pearlY[i];
    final ddz = pearlZ[j] - pearlZ[i];
    final dist = math.sqrt(ddx * ddx + ddy * ddy + ddz * ddz);
    final minDist = CupSpace.pearlRadius * 2;
    if (dist < 1e-8 || dist >= minDist) return;
    final overlap = minDist - dist;
    final nx = ddx / dist;
    final ny = ddy / dist;
    final nz = ddz / dist;
    final iShare = pearlY[i] < pearlY[j] - 0.001
        ? 0.25
        : (pearlY[j] < pearlY[i] - 0.001 ? 0.75 : 0.5);
    final jShare = 1.0 - iShare;
    pearlX[i] -= nx * overlap * iShare;
    pearlY[i] -= ny * overlap * iShare;
    pearlZ[i] -= nz * overlap * iShare;
    pearlX[j] += nx * overlap * jShare;
    pearlY[j] += ny * overlap * jShare;
    pearlZ[j] += nz * overlap * jShare;

    // Velocity exchange so pearls roll smoothly off tops into natural pockets
    final rvx = pearlVx[j] - pearlVx[i];
    final rvy = pearlVy[j] - pearlVy[i];
    final rvz = pearlVz[j] - pearlVz[i];
    final vn = rvx * nx + rvy * ny + rvz * nz;
    if (vn < 0) {
      final imp = -0.52 * vn;
      pearlVx[i] -= imp * nx;
      pearlVy[i] -= imp * ny;
      pearlVz[i] -= imp * nz;
      pearlVx[j] += imp * nx;
      pearlVy[j] += imp * ny;
      pearlVz[j] += imp * nz;
    }
  }

  void _solveLambdas() {
    final invRest = 1 / _restDensity;
    for (var i = 0; i < particleCount; i++) {
      final x = predX[i], y = predY[i], z = predZ[i];
      var density = _poly6Scale * _h2 * _h2 * _h2;
      var gradSum = 0.0, gx = 0.0, gy = 0.0, gz = 0.0;
      final end = _nearStart[i + 1];
      for (var n = _nearStart[i]; n < end; n++) {
        final j = _near[n];
        final sx = x - predX[j], sy = y - predY[j], sz = z - predZ[j];
        final r2 = sx * sx + sy * sy + sz * sz;
        if (r2 >= _h2) continue;
        final d = _h2 - r2;
        density += _poly6Scale * d * d * d;
        final r = math.sqrt(r2);
        if (r < 1e-8) continue;
        final g = _spikyScale * (_h - r) * (_h - r) / r;
        gx += g * sx;
        gy += g * sy;
        gz += g * sz;
        gradSum += g * g * r2;
      }
      gradSum += gx * gx + gy * gy + gz * gz;
      lambda[i] =
          -(density * invRest - 1.0) / (gradSum * invRest * invRest + 1e-5);
    }
  }

  void _solveDeltas() {
    final invRest = 1 / _restDensity;
    for (var i = 0; i < particleCount; i++) {
      final x = predX[i], y = predY[i], z = predZ[i], own = lambda[i];
      var ax = 0.0, ay = 0.0, az = 0.0;
      final end = _nearStart[i + 1];
      for (var n = _nearStart[i]; n < end; n++) {
        final j = _near[n];
        final sx = x - predX[j], sy = y - predY[j], sz = z - predZ[j];
        final r2 = sx * sx + sy * sy + sz * sz;
        if (r2 >= _h2 || r2 < 1e-16) continue;
        final r = math.sqrt(r2);
        final g =
            _spikyScale * (_h - r) * (_h - r) / r * (own + lambda[j]) * invRest;
        ax += g * sx;
        ay += g * sy;
        az += g * sz;
      }
      dx[i] = ax;
      dy[i] = ay;
      dz[i] = az;
    }
  }

  double _density(int i) {
    var density = _poly6Scale * _h2 * _h2 * _h2;
    final end = _nearStart[i + 1];
    for (var n = _nearStart[i]; n < end; n++) {
      final j = _near[n];
      final sx = px[i] - px[j], sy = py[i] - py[j], sz = pz[i] - pz[j];
      final d = _h2 - (sx * sx + sy * sy + sz * sz);
      if (d > 0) density += _poly6Scale * d * d * d;
    }
    return density;
  }

  void _applyViscosity() {
    _oldVx.setAll(0, vx);
    _oldVy.setAll(0, vy);
    _oldVz.setAll(0, vz);
    for (var i = 0; i < particleCount; i++) {
      var ax = 0.0, ay = 0.0, az = 0.0, w = 0.0;
      final end = _nearStart[i + 1];
      for (var n = _nearStart[i]; n < end; n++) {
        final j = _near[n];
        final sx = px[i] - px[j], sy = py[i] - py[j], sz = pz[i] - pz[j];
        final d = _h2 - (sx * sx + sy * sy + sz * sz);
        if (d <= 0) continue;
        final weight = d * d * d;
        ax += (_oldVx[j] - _oldVx[i]) * weight;
        ay += (_oldVy[j] - _oldVy[i]) * weight;
        az += (_oldVz[j] - _oldVz[i]) * weight;
        w += weight;
      }
      if (w > 0) {
        vx[i] += viscosity * ax / w;
        vy[i] += viscosity * ay / w;
        vz[i] += viscosity * az / w;
      }
    }
  }

  void _findNeighbors(Float32List x, Float32List y, Float32List z) {
    const reach2 = _h2 * 1.21;
    const inv = 1 / (_h * 1.1);
    _cellStart.fillRange(0, _cells + 1, 0);
    for (var i = 0; i < particleCount; i++) {
      final cx = ((x[i] * inv).floor() + _gridX ~/ 2).clamp(0, _gridX - 1);
      final cy = (y[i] * inv).floor().clamp(0, _gridY - 1);
      final cz = ((z[i] * inv).floor() + _gridZ ~/ 2).clamp(0, _gridZ - 1);
      final c = cx + _gridX * (cy + _gridY * cz);
      _cellOf[i] = c;
      _cellStart[c + 1]++;
    }
    for (var c = 0; c < _cells; c++) {
      _cellStart[c + 1] += _cellStart[c];
    }
    for (var i = particleCount - 1; i >= 0; i--) {
      _sorted[--_cellStart[_cellOf[i] + 1]] = i;
    }
    int startOf(int c) => _cellStart[c + 1];
    int endOf(int c) => c + 2 <= _cells ? _cellStart[c + 2] : particleCount;

    var count = 0;
    for (var i = 0; i < particleCount; i++) {
      _nearStart[i] = count;
      final c = _cellOf[i];
      final cx = c % _gridX;
      final cy = (c ~/ _gridX) % _gridY;
      final cz = c ~/ (_gridX * _gridY);
      if (_near.length < count + particleCount) {
        final grown = Int32List((count + particleCount) * 2);
        grown.setRange(0, count, _near);
        _near = grown;
      }
      for (
        var oz = math.max(0, cz - 1);
        oz <= math.min(_gridZ - 1, cz + 1);
        oz++
      ) {
        for (
          var oy = math.max(0, cy - 1);
          oy <= math.min(_gridY - 1, cy + 1);
          oy++
        ) {
          final row = _gridX * (oy + _gridY * oz);
          final last = endOf(row + math.min(_gridX - 1, cx + 1));
          for (var n = startOf(row + math.max(0, cx - 1)); n < last; n++) {
            final j = _sorted[n];
            if (j == i) continue;
            final sx = x[i] - x[j], sy = y[i] - y[j], sz = z[i] - z[j];
            if (sx * sx + sy * sy + sz * sz < reach2) _near[count++] = j;
          }
        }
      }
    }
    _nearStart[particleCount] = count;
  }

  bool particlesInsideCup() {
    for (var i = 0; i < particleCount; i++) {
      if (py[i] < CupSpace.floorY - 0.001) return false;
      final rad = math.sqrt(px[i] * px[i] + pz[i] * pz[i]);
      if (rad > CupSpace.innerRadiusAt(py[i]) + 0.002) return false;
    }
    return true;
  }

  double averageHeight() {
    var sum = 0.0;
    for (var i = 0; i < particleCount; i++) {
      sum += py[i];
    }
    return sum / particleCount;
  }
}
