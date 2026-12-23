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
  late Float32List pearlR;
  late Float32List pearlStick;
  late Uint8List pearlLive;
  late Uint8List pearlKind;
  late Float32List pearlYaw, pearlTilt;
  late Float32List pearlYawVel, pearlTiltVel;
  late Float32List pearlSquash, pearlSquashVel;
  late Float32List pearlPhase;
  late math.Random _pourRng;
  int pourCount = 0;
  int activeKind = 0;
  double _clock = 0;
  double _pearlPourElapsed = double.infinity;

  double viscosity = 0.18;
  double yawRate = 0.24;
  double liquidSurfaceY = CupSpace.fillHeight;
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
    pearlR = Float32List(pearlCount);
    pearlStick = Float32List(pearlCount);
    pearlLive = Uint8List(pearlCount);
    pearlKind = Uint8List(pearlCount);
    pearlYaw = Float32List(pearlCount);
    pearlTilt = Float32List(pearlCount);
    pearlYawVel = Float32List(pearlCount);
    pearlTiltVel = Float32List(pearlCount);
    pearlSquash = Float32List(pearlCount);
    pearlSquashVel = Float32List(pearlCount);
    pearlPhase = Float32List(pearlCount);
    _pourRng = math.Random(1);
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

    // Start with a regular pile. Sizes vary, and extras stay hidden.
    pourCount = math.min(23, pearlCount);
    for (var p = 0; p < pearlCount; p++) {
      pearlR[p] = 0.0068 + _rng.nextDouble() * 0.0019;
      pearlStick[p] = _rng.nextDouble() < 0.28
          ? 0.55 + _rng.nextDouble() * 0.4
          : 0;
      pearlLive[p] = p < pourCount ? 1 : 0;
      pearlKind[p] = activeKind;
      pearlYaw[p] = _rng.nextDouble() * math.pi * 2;
      pearlTilt[p] = (_rng.nextDouble() - 0.5) * 0.35;
      pearlYawVel[p] = 0;
      pearlTiltVel[p] = 0;
      pearlSquash[p] = 1.0;
      pearlSquashVel[p] = 0;
      pearlPhase[p] = _rng.nextDouble() * math.pi * 2;
      final layer = p ~/ 11;
      final slot = p % 11;
      final y = CupSpace.floorY + pearlR[p] + layer * 0.0094;
      final wallR = CupSpace.innerRadiusAt(y) - pearlR[p] - 0.0003;
      final a =
          slot * (math.pi * 2 / 11) + layer * 0.47 + _rng.nextDouble() * 0.2;
      final r = wallR * (0.28 + _rng.nextDouble() * 0.70);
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
  void beginScoopPour({required int seed, int count = 23, int kind = 0}) {
    final rng = math.Random(seed);
    _pourRng = math.Random(seed ^ 0x51f15e);
    activeKind = kind;
    const bowlCenter = 0.0273;
    const bowlInner = 0.0255;
    final minCount = pearlCount < 8 ? pearlCount : 8;
    pourCount = count.clamp(minCount, pearlCount);

    final lx = Float32List(pearlCount);
    final ly = Float32List(pearlCount);
    final lz = Float32List(pearlCount);

    final isJelly = kind == 3 || kind == 4;
    for (var i = 0; i < pearlCount; i++) {
      pearlLive[i] = i < pourCount ? 1 : 0;
      pearlKind[i] = kind;
      pearlYaw[i] = rng.nextDouble() * math.pi * 2.0;
      pearlTilt[i] = (rng.nextDouble() - 0.5) * 0.85;
      pearlYawVel[i] = (rng.nextDouble() - 0.5) * (isJelly ? 4.5 : 1.5);
      pearlTiltVel[i] = (rng.nextDouble() - 0.5) * (isJelly ? 4.0 : 1.0);
      pearlSquash[i] = 1.0;
      pearlSquashVel[i] = 0.0;
      pearlPhase[i] = rng.nextDouble() * math.pi * 2.0;

      if (kind == 2) {
        // Agar boba: slightly smaller crisp crystal pearls
        pearlR[i] = 0.0064 + rng.nextDouble() * 0.0016;
        pearlStick[i] = 0;
      } else if (kind == 3) {
        // Lychee jelly: soft rectangular cubes/strips
        pearlR[i] = 0.0068 + rng.nextDouble() * 0.0015;
        pearlStick[i] = 0;
      } else if (kind == 4) {
        // Coconut jelly (nata de coco): firm cubic gel blocks
        pearlR[i] = 0.0070 + rng.nextDouble() * 0.0015;
        pearlStick[i] = 0;
      } else {
        // Tapioca boba & Mango popping balls: plump spheres
        pearlR[i] = 0.0068 + rng.nextDouble() * 0.0019;
        pearlStick[i] = kind == 0 && rng.nextDouble() < 0.32
            ? 0.45 + rng.nextDouble() * 0.55
            : 0;
      }
      pearlInScoop[i] = pearlLive[i];
      if (pearlLive[i] == 0) continue;
      final maxR = bowlInner - pearlR[i] - 0.0006;
      final a = rng.nextDouble() * math.pi * 2.0;
      final rr = math.sqrt(rng.nextDouble()) * maxR * 0.88;
      lx[i] = math.cos(a) * rr;
      lz[i] = math.sin(a) * rr;
      ly[i] =
          -maxR * (0.20 + 0.65 * rng.nextDouble()) + (i / pourCount) * 0.011;
    }

    // Relax 25 iterations inside the spherical scoop bowl so zero pearls overlap
    for (var iter = 0; iter < 25; iter++) {
      for (var i = 0; i < pearlCount; i++) {
        if (pearlLive[i] == 0) continue;
        ly[i] -= 0.0004;
        for (var j = i + 1; j < pearlCount; j++) {
          if (pearlLive[j] == 0) continue;
          final du = lx[j] - lx[i];
          final dv = ly[j] - ly[i];
          final dw = lz[j] - lz[i];
          final minD = (pearlR[i] + pearlR[j]) * 1.02;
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
        final maxR = bowlInner - pearlR[i] - 0.0006;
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

    // Shuffle the drop order so pearls do not always leave from the same side.
    final live = [
      for (var i = 0; i < pearlCount; i++)
        if (pearlLive[i] == 1) i,
    ]..shuffle(rng);

    for (var rank = 0; rank < live.length; rank++) {
      final idx = live[rank];
      pearlLocalX[idx] = bowlCenter + lx[idx];
      pearlLocalY[idx] = ly[idx];
      pearlLocalZ[idx] = lz[idx];
      final frac = live.length > 1 ? rank / (live.length - 1) : 0.0;
      // Sticky pearls cling longer, then fall later in the tilt.
      pearlSlipAngle[idx] =
          0.56 + frac * 0.50 + pearlStick[idx] * 0.12 + rng.nextDouble() * 0.04;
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
    const bowlCenter = 0.0273;
    const bowlInner = 0.0255;
    const handlePitch = 0.08;
    final cp = math.cos(handlePitch);
    final sp = math.sin(handlePitch);
    final cr = math.cos(scoopTilt);
    final sr = math.sin(scoopTilt);
    final cy = math.cos(-cupYaw);
    final sy = math.sin(-cupYaw);

    // Orthonormal bowl frame in CupSpace (Y-up) rolling sideways around U:
    // U  = (cp, sp, 0)
    // V0 = (-sp, cp, 0)   -> rolls toward +Z: V = V0 * cr + Z * sr
    // S0 = (0, 0, 1)      -> rolls toward -V0: S = -V0 * sr + Z * cr
    final vx = -sp * cr;
    final vy = cp * cr;
    final vz = sr;
    final sx = sp * sr;
    final syAxis = -cp * sr;
    final sz = cr;

    for (var i = 0; i < pearlCount; i++) {
      if (pearlInScoop[i] == 0 || pearlLive[i] == 0) continue;

      final crit = pearlSlipAngle[i];
      // Local offset from bowl center C
      final baseLx = pearlLocalX[i] - bowlCenter;
      final baseLy = pearlLocalY[i];
      final baseLz = pearlLocalZ[i];

      // Smoothly roll sideways toward the +Z pouring rim as roll nears crit.
      final lead = ((scoopTilt - (crit - 0.30)) / 0.30).clamp(0.0, 1.0);
      final slide = lead * lead * (3.0 - 2.0 * lead);
      final lx = baseLx * (1.0 - 0.45 * slide);
      final ly = baseLy + (0.0015 - baseLy) * slide;
      final lz = baseLz + ((bowlInner - pearlR[i]) * 0.90 - baseLz) * slide;

      final rx = cp * lx + vx * ly + sx * lz;
      final ry = sp * lx + vy * ly + syAxis * lz;
      final rz = vz * ly + sz * lz;

      final wx = lipWorldX + rx;
      final wy = lipWorldY + ry;
      final wz = lipWorldZ + rz;

      if (scoopTilt >= crit || scoopTilt >= 1.38) {
        // Release from the pearl's actual world position on the side rim.
        // Inherit the sideways roll velocity (omega x r, omega = U * angVel)
        // plus natural roll off the tilted bowl.
        pearlInScoop[i] = 0;
        pearlX[i] = wx * cy - wz * sy;
        pearlY[i] = wy;
        pearlZ[i] = wx * sy + wz * cy;

        final tangVx = scoopAngularVel * (-sp * rz);
        final tangVy = scoopAngularVel * (cp * rz);
        final tangVz = scoopAngularVel * (sp * rx - cp * ry);
        final rollSpeed = 0.06 + 0.06 * _pourRng.nextDouble();
        final worldVx =
            tangVx + sx * rollSpeed + (_pourRng.nextDouble() - 0.5) * 0.04;
        final worldVy =
            tangVy + syAxis * rollSpeed - 0.025 * _pourRng.nextDouble();
        final worldVz =
            tangVz + sz * rollSpeed * 0.5 + (_pourRng.nextDouble() - 0.5) * 0.03;

        pearlVx[i] = worldVx * cy - worldVz * sy;
        pearlVy[i] = worldVy;
        pearlVz[i] = worldVx * sy + worldVz * cy;
        continue;
      }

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

  /// Traces each active boba pearl's ballistic trajectory forward over a short
  /// horizon and replans velocities when a future collision (kinematic
  /// interception) with the cup wall/rim or another pearl is predicted.
  void _planPearlTrajectories() {
    const horizon = 0.075;
    const steps = 4;
    const dtPred = horizon / steps;

    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
      final speed2 =
          pearlVx[i] * pearlVx[i] +
          pearlVy[i] * pearlVy[i] +
          pearlVz[i] * pearlVz[i];
      if (speed2 < 0.0016 && pearlY[i] <= liquidSurfaceY) continue;

      final gI = pearlY[i] > liquidSurfaceY
          ? CupSpace.gravity
          : CupSpace.gravity * 0.25;

      // 1. Predict interception with the cup rim / inner wall and steer inward.
      for (var k = 1; k <= steps; k++) {
        final t = k * dtPred;
        final pxI = pearlX[i] + pearlVx[i] * t;
        final pyI = pearlY[i] + pearlVy[i] * t - 0.5 * gI * t * t;
        final pzI = pearlZ[i] + pearlVz[i] * t;

        if (pyI <= CupSpace.rimY + pearlR[i] && pyI >= CupSpace.floorY) {
          final maxR = CupSpace.innerRadiusAt(pyI) - pearlR[i];
          final rad = math.sqrt(pxI * pxI + pzI * pzI);
          if (rad > maxR && rad > 1e-6) {
            final nx = pxI / rad;
            final nz = pzI / rad;
            final vn = pearlVx[i] * nx + pearlVz[i] * nz;
            if (vn > 0) {
              final urgency = 1.0 - (t / (horizon + 0.015));
              final steer = (1.15 * vn) * urgency;
              pearlVx[i] -= steer * nx;
              pearlVz[i] -= steer * nz;
            }
            break;
          }
        }
      }

      // 2. Kinematic interception with other active pearls' predicted paths.
      for (var j = i + 1; j < pearlCount; j++) {
        if (!pearlActive(j) || pearlInScoop[j] == 1) continue;
        final gJ = pearlY[j] > liquidSurfaceY
            ? CupSpace.gravity
            : CupSpace.gravity * 0.25;
        final minDist = (pearlR[i] + pearlR[j]) * 1.06;

        for (var k = 1; k <= steps; k++) {
          final t = k * dtPred;
          final pxI = pearlX[i] + pearlVx[i] * t;
          final pyI = pearlY[i] + pearlVy[i] * t - 0.5 * gI * t * t;
          final pzI = pearlZ[i] + pearlVz[i] * t;

          final pxJ = pearlX[j] + pearlVx[j] * t;
          final pyJ = pearlY[j] + pearlVy[j] * t - 0.5 * gJ * t * t;
          final pzJ = pearlZ[j] + pearlVz[j] * t;

          final dx = pxJ - pxI;
          final dy = pyJ - pyI;
          final dz = pzJ - pzI;
          final d2 = dx * dx + dy * dy + dz * dz;
          if (d2 >= minDist * minDist || d2 < 1e-10) continue;

          final d = math.sqrt(d2);
          final nx = dx / d;
          final ny = dy / d;
          final nz = dz / d;
          final rvx = pearlVx[j] - pearlVx[i];
          final rvy = pearlVy[j] - pearlVy[i];
          final rvz = pearlVz[j] - pearlVz[i];
          final vn = rvx * nx + rvy * ny + rvz * nz;
          if (vn >= 0) continue;

          // Replan both trajectories along the predicted collision normal.
          final urgency = (1.0 - t / (horizon + 0.02)).clamp(0.15, 1.0);
          final imp = -0.45 * vn * urgency;
          pearlVx[i] -= imp * nx;
          pearlVy[i] -= imp * ny;
          pearlVz[i] -= imp * nz;
          pearlVx[j] += imp * nx;
          pearlVy[j] += imp * ny;
          pearlVz[j] += imp * nz;
          break;
        }
      }
    }
  }

  void _stepPearls(double dt) {
    _clock += dt;
    if (_pearlPourElapsed.isFinite) _pearlPourElapsed += dt;
    _planPearlTrajectories();
    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;

      final kind = pearlKind[i];
      final isLychee = kind == 3;
      final isCoconut = kind == 4;
      final isJelly = isLychee || isCoconut;
      final isAgar = kind == 2;

      // Damped elastic jiggle oscillator for jellies (and soft squash recovery for spheres)
      if (isJelly) {
        final kSpring = isLychee ? 210.0 : 300.0;
        final cDamp = isLychee ? 6.0 : 7.8;
        final acc = -kSpring * (pearlSquash[i] - 1.0) - cDamp * pearlSquashVel[i];
        pearlSquashVel[i] += acc * dt;
        pearlSquash[i] = (pearlSquash[i] + pearlSquashVel[i] * dt).clamp(0.74, 1.24);
      } else {
        pearlSquash[i] += (1.0 - pearlSquash[i]) * math.min(1.0, 9.5 * dt);
      }

      final inLiquid =
          liquidSurfaceY > CupSpace.floorY + 0.004 &&
          pearlY[i] <= liquidSurfaceY + pearlR[i] * 0.5;
      if (!inLiquid) {
        pearlVy[i] -= CupSpace.gravity * dt;
        if (isJelly) {
          pearlYaw[i] += pearlYawVel[i] * dt;
          pearlTilt[i] += pearlTiltVel[i] * dt;
        }
      } else {
        // Splash the tea when a piece enters, exciting jelly wobble!
        if (_pearlSplashed[i] == 0 && pearlVy[i] < -0.08) {
          _pearlSplashed[i] = 1;
          _splashFluid(pearlX[i], pearlY[i], pearlZ[i], pearlVy[i]);
          if (isJelly) {
            pearlVy[i] *= isLychee ? 0.28 : 0.34;
            pearlVx[i] *= 0.55;
            pearlVz[i] *= 0.55;
            pearlSquashVel[i] -= isLychee ? 2.8 : 2.2;
            pearlTiltVel[i] *= 0.55;
          } else {
            pearlVy[i] *= 0.40;
            pearlVx[i] *= 0.62;
            pearlVz[i] *= 0.62;
            pearlSquash[i] = 0.88;
          }
        }
        final omega = yawRate;
        pearlVx[i] += (omega * omega * pearlX[i] + 2 * omega * pearlVz[i]) * dt;
        pearlVz[i] += (omega * omega * pearlZ[i] - 2 * omega * pearlVx[i]) * dt;

        // Custom buoyancy & sink rate per topping:
        // Lychee & coconut jellies are much closer to neutral buoyancy than boba!
        final sinkFrac = isLychee
            ? 0.105
            : (isCoconut
                  ? 0.145
                  : (isAgar ? 0.22 : (0.28 - pearlStick[i] * 0.12)));
        pearlVy[i] -= CupSpace.gravity * sinkFrac * dt;

        // Anisotropic flat-plate flutter & tumble for sinking jellies!
        if (isJelly && pearlVy[i] < -0.012 && pearlY[i] > CupSpace.floorY + pearlR[i] * 1.5) {
          final flutter =
              math.sin(_clock * (isLychee ? 5.2 : 4.4) + pearlPhase[i]) *
              (-pearlVy[i]) *
              (isLychee ? 1.8 : 1.2);
          pearlVx[i] += math.cos(pearlYaw[i]) * flutter * dt;
          pearlVz[i] += math.sin(pearlYaw[i]) * flutter * dt;
          pearlTiltVel[i] += math.cos(_clock * 4.6 + pearlPhase[i]) * 2.4 * dt;
        }

        final spd = math.sqrt(
          pearlVx[i] * pearlVx[i] +
              pearlVy[i] * pearlVy[i] +
              pearlVz[i] * pearlVz[i],
        );
        final baseDrag = isLychee ? 7.8 : (isCoconut ? 6.8 : 6.2);
        final quadDrag = isJelly ? 22.0 : 15.0;
        final damp = math.exp(-(baseDrag + quadDrag * spd + pearlStick[i] * 5.5) * dt);
        pearlVx[i] *= damp;
        pearlVy[i] *= damp;
        pearlVz[i] *= damp;

        // Jellies tumble in the liquid and gently level out near the floor
        if (isJelly) {
          final rotDamp = math.exp(-3.4 * dt);
          pearlYawVel[i] *= rotDamp;
          pearlTiltVel[i] *= rotDamp;
          if (pearlY[i] < CupSpace.floorY + pearlR[i] * 1.6) {
            // Flat-face resting torque toward horizontal
            pearlTiltVel[i] -= pearlTilt[i] * 14.0 * dt;
            pearlTiltVel[i] *= math.exp(-5.0 * dt);
          }
          pearlYaw[i] += (pearlYawVel[i] + omega * 0.35) * dt;
          pearlTilt[i] = (pearlTilt[i] + pearlTiltVel[i] * dt).clamp(-1.1, 1.1);
        }

        // Couple to nearby PBF fluid current (lighter jellies swirl up easily!)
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
          final coupleXZ = isLychee ? 0.34 : (isCoconut ? 0.28 : 0.14);
          final coupleY = isJelly ? 0.18 : 0.08;
          pearlVx[i] += ((sx / w) - pearlVx[i]) * coupleXZ;
          pearlVy[i] += ((sy / w) - pearlVy[i]) * coupleY;
          pearlVz[i] += ((sz / w) - pearlVz[i]) * coupleXZ;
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
    const splashR2 = 0.030 * 0.030;
    final mag = (-impactVy).clamp(0.12, 0.95);
    for (var n = 0; n < particleCount; n++) {
      final dy = py[n] - sy;
      if (dy.abs() > 0.030) continue;
      final ddx = px[n] - sx;
      final ddz = pz[n] - sz;
      final d2 = ddx * ddx + dy * dy + ddz * ddz;
      if (d2 >= splashR2 || d2 < 1e-10) continue;
      final d = math.sqrt(d2);
      final falloff = 1.0 - d / 0.030;
      vx[n] += (ddx / d) * mag * falloff * 0.72;
      vz[n] += (ddz / d) * mag * falloff * 0.72;
      vy[n] += mag * falloff * 0.48;
    }
  }

  bool pearlActive(int i) =>
      pearlLive[i] == 1 &&
      (!_pearlPourElapsed.isFinite || _pearlPourElapsed >= pearlDelay[i]);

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
      pearlLive[i] = 1;
      pearlR[i] = CupSpace.pearlRadius;
      pearlStick[i] = 0;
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
    final kind = pearlKind[i];
    final isJelly = kind == 3 || kind == 4;
    final r = isJelly ? pearlR[i] * 0.88 : pearlR[i];
    if (pearlY[i] < CupSpace.floorY + r) {
      pearlY[i] = CupSpace.floorY + r;
      if (applyDamping) {
        final bounce = kind == 4
            ? 0.28
            : (kind == 3 ? 0.20 : (kind == 2 ? 0.22 : 0.10));
        if (pearlVy[i] < -0.05) {
          if (isJelly) {
            pearlSquashVel[i] -= (-pearlVy[i]).clamp(0.0, 0.5) * 9.0;
          } else {
            pearlSquash[i] = 0.86;
          }
          pearlVy[i] = -pearlVy[i] * bounce;
        } else if (pearlVy[i] < 0) {
          pearlVy[i] = 0;
        }
        // Slippery wet gel slides smoothly compared to sticky tapioca
        final floorFric = isJelly ? 0.94 : 0.88;
        pearlVx[i] *= floorFric;
        pearlVz[i] *= floorFric;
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
    final minDist = pearlR[i] + pearlR[j];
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
