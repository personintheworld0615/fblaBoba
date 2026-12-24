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
  static const int traceLength = 8;
  late Float32List pearlTraceX, pearlTraceY, pearlTraceZ;
  late Int32List pearlTraceHead, pearlTraceCount;
  late Float32List _pearlAx, _pearlAy, _pearlAz;
  late math.Random _pourRng;
  int pourCount = 0;
  int activeKind = 0;
  double _clock = 0;
  double _pearlPourElapsed = double.infinity;

  double viscosity = 0.18;
  double yawRate = 0.24;
  double swirlRate = 0.18;
  double pendingSloshImpulse = 0.0;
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
    pearlTraceX = Float32List(pearlCount * traceLength);
    pearlTraceY = Float32List(pearlCount * traceLength);
    pearlTraceZ = Float32List(pearlCount * traceLength);
    pearlTraceHead = Int32List(pearlCount);
    pearlTraceCount = Int32List(pearlCount);
    _pearlAx = Float32List(pearlCount);
    _pearlAy = Float32List(pearlCount);
    _pearlAz = Float32List(pearlCount);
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

    // Sort front-to-back along +Z (and top-to-bottom) so pearls closest to the
    // pouring rim spill first and back pearls never pass through front ones.
    final live = [
      for (var i = 0; i < pearlCount; i++)
        if (pearlLive[i] == 1) i,
    ]..sort((a, b) {
        final scoreA = lz[a] + ly[a] * 0.4;
        final scoreB = lz[b] + ly[b] * 0.4;
        return scoreB.compareTo(scoreA);
      });

    for (var rank = 0; rank < live.length; rank++) {
      final idx = live[rank];
      pearlLocalX[idx] = bowlCenter + lx[idx];
      pearlLocalY[idx] = ly[idx];
      pearlLocalZ[idx] = lz[idx];
      final frac = live.length > 1 ? rank / (live.length - 1) : 0.0;
      // Front pearls spill early; back pearls roll forward after them.
      pearlSlipAngle[idx] =
          0.54 + frac * 0.56 + pearlStick[idx] * 0.10 + rng.nextDouble() * 0.025;
      pearlInScoop[idx] = 1;
      _pearlSplashed[idx] = 0;
      pearlDelay[idx] = 0;
      pearlVx[idx] = pearlVy[idx] = pearlVz[idx] = 0;
      pearlTraceHead[idx] = 0;
      pearlTraceCount[idx] = 0;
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

        // Right-handed omega x r where omega = (cp, sp, 0) * scoopAngularVel
        final tangVx = scoopAngularVel * (sp * rz);
        final tangVy = scoopAngularVel * (-cp * rz);
        final tangVz = scoopAngularVel * (cp * ry - sp * rx);
        final rollSpeed = 0.06 + 0.06 * _pourRng.nextDouble();
        final worldVx =
            tangVx + sx * rollSpeed + (_pourRng.nextDouble() - 0.5) * 0.035;
        final worldVy =
            tangVy + syAxis * rollSpeed - 0.03 * _pourRng.nextDouble();
        final worldVz =
            tangVz + sz * rollSpeed * 0.5 + (_pourRng.nextDouble() - 0.5) * 0.025;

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
    if (liquidSurfaceY <= CupSpace.floorY + 0.008) return;
    final ys = [for (var i = 0; i < particleCount; i++) py[i]]..sort();
    final surface = ys[(ys.length * 0.9).floor()];
    final target = liquidSurfaceY * 0.97;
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
    final omega = yawRate + swirlRate * 0.35;
    velX[i] += (omega * omega * x + 2 * omega * velZ[i] - swirlRate * z * 0.45) * dt;
    velZ[i] += (omega * omega * z - 2 * omega * velX[i] + swirlRate * x * 0.45) * dt;
    velY[i] -= CupSpace.gravity * dt;
  }

  static const double _wallSlope =
      (CupSpace.topInnerRadius - CupSpace.bottomInnerRadius) / CupSpace.rimY;
  static final double _invWallNormLen =
      1.0 / math.sqrt(1.0 + _wallSlope * _wallSlope);

  void _recordPearlTrace(int i) {
    final head = pearlTraceHead[i];
    final slot = i * traceLength + head;
    pearlTraceX[slot] = pearlX[i];
    pearlTraceY[slot] = pearlY[i];
    pearlTraceZ[slot] = pearlZ[i];
    pearlTraceHead[i] = (head + 1) % traceLength;
    if (pearlTraceCount[i] < traceLength) pearlTraceCount[i]++;
  }

  /// Returns the recent (x, y, z) position trace for pearl [i], oldest first.
  List<(double, double, double)> pearlTrace(int i) {
    final count = pearlTraceCount[i];
    final out = <(double, double, double)>[];
    final start = (pearlTraceHead[i] - count + traceLength) % traceLength;
    for (var k = 0; k < count; k++) {
      final slot = i * traceLength + ((start + k) % traceLength);
      out.add((pearlTraceX[slot], pearlTraceY[slot], pearlTraceZ[slot]));
    }
    return out;
  }

  double _pearlSubmergedFrac(int i) {
    if (liquidSurfaceY <= CupSpace.floorY + 0.004) return 0.0;
    final r = pearlR[i];
    final h = ((liquidSurfaceY + r - pearlY[i]) / (2.0 * r)).clamp(0.0, 1.0);
    return h * h * (3.0 - 2.0 * h);
  }

  /// Exact Archimedes displaced volume (m^3) of all active toppings currently
  /// submerged below [surfaceY], used to raise the liquid level in real time.
  double submergedToppingVolume(double surfaceY) {
    if (surfaceY <= CupSpace.floorY + 0.004) return 0.0;
    var vol = 0.0;
    const fourThirdsPi = (4.0 / 3.0) * math.pi;
    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
      final r = pearlR[i];
      final h = ((surfaceY + r - pearlY[i]) / (2.0 * r)).clamp(0.0, 1.0);
      if (h <= 0.0) continue;
      final sub = h * h * (3.0 - 2.0 * h);
      vol += fourThirdsPi * r * r * r * sub;
    }
    return vol;
  }

  double _pearlDensityRatio(int kind) {
    // Fluid density / pearl density (Archimedes buoyancy ratio)
    return switch (kind) {
      3 => 0.915, // lychee jelly: near-neutral buoyancy, hovers gently near top
      4 => 0.870, // coconut jelly
      2 => 0.785, // agar boba
      _ => 0.720, // tapioca & mango boba
    };
  }

  double _pearlMass(int i) {
    final r = pearlR[i];
    final relDensity = 1.0 / _pearlDensityRatio(pearlKind[i]);
    return r * r * r * relDensity;
  }

  /// Computes net acceleration (gravity + air resistance + aerodynamic flutter
  /// + Archimedes buoyancy + cup normal force) for pearl [i] so trajectory
  /// prediction and integration share the exact same force model.
  void _computePearlForces(int i) {
    final kind = pearlKind[i];
    final isJelly = kind == 3 || kind == 4;
    final sub = _pearlSubmergedFrac(i);
    final airFrac = 1.0 - sub;
    final buoyRatio = _pearlDensityRatio(kind);
    final stickBuoy = (kind == 0) ? pearlStick[i] * 0.08 : 0.0;

    // 1. Gravity + Archimedes buoyancy
    var ax = 0.0;
    var ay = -CupSpace.gravity * (1.0 - sub * (buoyRatio + stickBuoy));
    var az = 0.0;

    // 2. Falling phase: aerodynamic drag + sinusoidal horizontal sway/flutter
    if (airFrac > 0.02) {
      final vxI = pearlVx[i], vyI = pearlVy[i], vzI = pearlVz[i];
      final spd = math.sqrt(vxI * vxI + vyI * vyI + vzI * vzI);
      final cAir = (isJelly ? 1.85 : 0.65) + (isJelly ? 4.8 : 1.8) * spd;
      ax -= cAir * airFrac * vxI;
      ay -= cAir * airFrac * vyI * (isJelly ? 0.82 : 0.40);
      az -= cAir * airFrac * vzI;

      final fallSpd = (-vyI).clamp(0.0, 1.35);
      if (fallSpd > 0.03) {
        final swayAmp = (isJelly ? 1.65 : 0.42) * fallSpd * airFrac;
        final freq1 = isJelly ? 7.4 : 5.8;
        final freq2 = isJelly ? 5.3 : 4.3;
        final sway1 = math.sin(_clock * freq1 + pearlPhase[i]) * swayAmp;
        final sway2 =
            math.cos(_clock * freq2 + pearlPhase[i] * 1.7) * swayAmp * 0.65;
        final cyaw = math.cos(pearlYaw[i]);
        final syaw = math.sin(pearlYaw[i]);
        ax += cyaw * sway1 - syaw * sway2;
        az += syaw * sway1 + cyaw * sway2;
      }
    }

    // 3. Centrifugal + Coriolis forces when cup is spinning (if submerged)
    if (sub > 0.05) {
      final omega = yawRate;
      ax += (omega * omega * pearlX[i] + 2.0 * omega * pearlVz[i]) * sub;
      az += (omega * omega * pearlZ[i] - 2.0 * omega * pearlVx[i]) * sub;
    }

    // 4. Cup floor normal force (cancels downward acceleration when resting)
    final r = isJelly ? pearlR[i] * 0.88 : pearlR[i];
    if (pearlY[i] <= CupSpace.floorY + r + 0.0004 && ay < 0) {
      ay = 0.0;
    }

    // 4. Tapered cup wall normal force:
    // Inward unit normal of cone R(y) = R0 + k*y is (-x/rad, k, -z/rad) / sqrt(1+k^2)
    if (pearlY[i] <= CupSpace.rimY + r * 0.5) {
      final maxR = CupSpace.innerRadiusAt(pearlY[i]) - r;
      final rad = math.sqrt(pearlX[i] * pearlX[i] + pearlZ[i] * pearlZ[i]);
      if (rad >= maxR - 0.0004 && rad > 1e-8) {
        final nx = -(pearlX[i] / rad) * _invWallNormLen;
        final ny = _wallSlope * _invWallNormLen;
        final nz = -(pearlZ[i] / rad) * _invWallNormLen;
        final an = ax * nx + ay * ny + az * nz;
        if (an < 0) {
          ax -= an * nx;
          ay -= an * ny;
          az -= an * nz;
        }
      }
    }

    _pearlAx[i] = ax;
    _pearlAy[i] = ay;
    _pearlAz[i] = az;
  }

  /// Traces each active boba pearl's position + force-predicted trajectory
  /// p(t) = p0 + v0*t + 0.5*a*t^2 and resolves predicted collisions with the
  /// cup wall/rim and other pearls using conservation of linear momentum.
  void _planPearlTrajectories() {
    const horizon = 0.075;
    const steps = 4;
    const dtPred = horizon / steps;

    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
      _recordPearlTrace(i);
      _computePearlForces(i);
    }

    for (var i = 0; i < pearlCount; i++) {
      if (!pearlActive(i) || pearlInScoop[i] == 1) continue;
      final speed2 =
          pearlVx[i] * pearlVx[i] +
          pearlVy[i] * pearlVy[i] +
          pearlVz[i] * pearlVz[i];
      if (speed2 < 0.0012 && pearlY[i] <= liquidSurfaceY) continue;

      final axI = _pearlAx[i], ayI = _pearlAy[i], azI = _pearlAz[i];

      // 1. Predict interception with the tapered cup wall / rim & resolve with momentum.
      for (var k = 1; k <= steps; k++) {
        final t = k * dtPred;
        final pxI = pearlX[i] + pearlVx[i] * t + 0.5 * axI * t * t;
        final pyI = pearlY[i] + pearlVy[i] * t + 0.5 * ayI * t * t;
        final pzI = pearlZ[i] + pearlVz[i] * t + 0.5 * azI * t * t;

        if (pyI <= CupSpace.rimY + pearlR[i] && pyI >= CupSpace.floorY) {
          final maxR = CupSpace.innerRadiusAt(pyI) - pearlR[i];
          final rad = math.sqrt(pxI * pxI + pzI * pzI);
          if (rad > maxR && rad > 1e-6) {
            final nx = -(pxI / rad) * _invWallNormLen;
            final ny = _wallSlope * _invWallNormLen;
            final nz = -(pzI / rad) * _invWallNormLen;
            final vxPred = pearlVx[i] + axI * t;
            final vyPred = pearlVy[i] + ayI * t;
            final vzPred = pearlVz[i] + azI * t;
            final vn = vxPred * nx + vyPred * ny + vzPred * nz;
            if (vn < 0) {
              const eWall = 0.22;
              final urgency = 1.0 - (t / (horizon + 0.015));
              final jImp = -(1.0 + eWall) * vn * urgency;
              pearlVx[i] += jImp * nx;
              pearlVy[i] += jImp * ny;
              pearlVz[i] += jImp * nz;
            }
            break;
          }
        }
      }

      // 2. Continuous swept-sphere kinematic interception + momentum response.
      final mI = _pearlMass(i);
      for (var j = i + 1; j < pearlCount; j++) {
        if (!pearlActive(j) || pearlInScoop[j] == 1) continue;
        final axJ = _pearlAx[j], ayJ = _pearlAy[j], azJ = _pearlAz[j];
        final minDist = (pearlR[i] + pearlR[j]) * 1.03;
        final mJ = _pearlMass(j);
        final invMassSum = (1.0 / mI) + (1.0 / mJ);

        // Analytical closest-approach time t* over [0, horizon]
        final dpX = pearlX[j] - pearlX[i];
        final dpY = pearlY[j] - pearlY[i];
        final dpZ = pearlZ[j] - pearlZ[i];
        final dvX = pearlVx[j] - pearlVx[i];
        final dvY = pearlVy[j] - pearlVy[i];
        final dvZ = pearlVz[j] - pearlVz[i];
        final dv2 = dvX * dvX + dvY * dvY + dvZ * dvZ;
        if (dv2 < 1e-8) continue;

        final tStar = (-(dpX * dvX + dpY * dvY + dpZ * dvZ) / dv2).clamp(
          0.0,
          horizon,
        );
        final dx = dpX + dvX * tStar + 0.5 * (axJ - axI) * tStar * tStar;
        final dy = dpY + dvY * tStar + 0.5 * (ayJ - ayI) * tStar * tStar;
        final dz = dpZ + dvZ * tStar + 0.5 * (azJ - azI) * tStar * tStar;
        final d2 = dx * dx + dy * dy + dz * dz;
        if (d2 >= minDist * minDist || d2 < 1e-10) continue;

        final d = math.sqrt(d2);
        final nx = dx / d;
        final ny = dy / d;
        final nz = dz / d;
        final rvx = dvX + (axJ - axI) * tStar;
        final rvy = dvY + (ayJ - ayI) * tStar;
        final rvz = dvZ + (azJ - azI) * tStar;
        final vn = rvx * nx + rvy * ny + rvz * nz;
        if (vn >= 0) continue;

        // Full momentum impulse if collision occurs within this substep;
        // smooth predictive deflection if further ahead in the horizon.
        const ePearl = 0.25;
        final urgency = tStar <= 0.012
            ? 1.0
            : (1.0 - tStar / (horizon + 0.02)).clamp(0.20, 1.0);
        final jImp = (-(1.0 + ePearl) * vn / invMassSum) * urgency;
        pearlVx[i] -= (jImp / mI) * nx;
        pearlVy[i] -= (jImp / mI) * ny;
        pearlVz[i] -= (jImp / mI) * nz;
        pearlVx[j] += (jImp / mJ) * nx;
        pearlVy[j] += (jImp / mJ) * ny;
        pearlVz[j] += (jImp / mJ) * nz;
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

      final sub = _pearlSubmergedFrac(i);
      final inLiquid = sub > 0.02;

      // Apply the exact force acceleration computed for this pearl (gravity +
      // Archimedes buoyancy + centrifugal/Coriolis + cup normal force).
      pearlVx[i] += _pearlAx[i] * dt;
      pearlVy[i] += _pearlAy[i] * dt;
      pearlVz[i] += _pearlAz[i] * dt;

      if (!inLiquid) {
        // Aerodynamic flutter & 3D rotation during free-fall
        if (isJelly) {
          pearlTiltVel[i] +=
              math.cos(_clock * 6.8 + pearlPhase[i]) * 4.2 * dt;
          pearlYaw[i] += pearlYawVel[i] * dt;
          pearlTilt[i] = (pearlTilt[i] + pearlTiltVel[i] * dt).clamp(-1.2, 1.2);
        } else {
          pearlYaw[i] += pearlYawVel[i] * 0.5 * dt;
          pearlTilt[i] += pearlTiltVel[i] * 0.5 * dt;
        }
      } else {
        // Surface impact: crisp vertical velocity dampening, splash slosh,
        // elastic squash wobble, and vortex swirl excitation!
        if (_pearlSplashed[i] == 0 && pearlVy[i] < -0.06) {
          _pearlSplashed[i] = 1;
          final impactVy = pearlVy[i];
          _splashFluid(pearlX[i], pearlY[i], pearlZ[i], impactVy);
          pendingSloshImpulse += (-impactVy) * pearlR[i] * 22.0;
          swirlRate = (swirlRate +
                  (pearlX[i] * pearlVz[i] - pearlZ[i] * pearlVx[i]) * 18.0 +
                  ((-impactVy) * 0.045 * (i.isEven ? 1.0 : -1.0)))
              .clamp(-3.2, 3.2);
          if (isJelly) {
            pearlVy[i] *= isLychee ? 0.14 : 0.20;
            pearlVx[i] *= 0.52;
            pearlVz[i] *= 0.52;
            pearlSquashVel[i] -= isLychee ? 3.1 : 2.5;
            pearlTiltVel[i] *= 0.50;
          } else {
            pearlVy[i] *= isAgar ? 0.30 : 0.34;
            pearlVx[i] *= 0.58;
            pearlVz[i] *= 0.58;
            pearlSquash[i] = 0.84;
          }
        }

        // Anisotropic flat-plate flutter & tumble for sinking jellies!
        if (isJelly &&
            pearlVy[i] < -0.010 &&
            pearlY[i] > CupSpace.floorY + pearlR[i] * 1.5) {
          final flutter =
              math.sin(_clock * (isLychee ? 5.2 : 4.4) + pearlPhase[i]) *
              (-pearlVy[i]) *
              (isLychee ? 2.1 : 1.4);
          pearlVx[i] += math.cos(pearlYaw[i]) * flutter * dt;
          pearlVz[i] += math.sin(pearlYaw[i]) * flutter * dt;
          pearlTiltVel[i] += math.cos(_clock * 4.6 + pearlPhase[i]) * 2.6 * dt;
        }

        // Sample nearby PBF fluid velocity + swirling vortex & gentle radial drift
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

        final radXZ = math.sqrt(
          pearlX[i] * pearlX[i] + pearlZ[i] * pearlZ[i],
        );
        final heightFrac =
            ((pearlY[i] - CupSpace.floorY) /
                    math.max(0.02, liquidSurfaceY - CupSpace.floorY))
                .clamp(0.0, 1.0);
        // Tangential vortex current + gentle radial secondary drift
        final swirlOmega = swirlRate * (0.45 + 0.55 * heightFrac);
        var currentVx = -pearlZ[i] * swirlOmega;
        var currentVz = pearlX[i] * swirlOmega;
        if (radXZ > 1e-5) {
          final rx = pearlX[i] / radXZ;
          final rz = pearlZ[i] / radXZ;
          final radialBreath =
              math.sin(_clock * 2.1 + pearlPhase[i]) *
              (isJelly ? 0.016 : 0.007) *
              heightFrac;
          // Subtle inward Ekman drift near floor when swirling, gentle spread higher up
          final ekman = (heightFrac < 0.28 ? -0.010 : 0.005) * swirlRate.abs();
          final radialDrift = radialBreath + ekman;
          currentVx += rx * radialDrift;
          currentVz += rz * radialDrift;
        }

        final fluidVx = (w > 0 ? sx / w : 0.0) + currentVx;
        final fluidVy = w > 0 ? sy / w : 0.0;
        final fluidVz = (w > 0 ? sz / w : 0.0) + currentVz;
        final relVx = pearlVx[i] - fluidVx;
        final relVy = pearlVy[i] - fluidVy;
        final relVz = pearlVz[i] - fluidVz;
        final relSpd = math.sqrt(relVx * relVx + relVy * relVy + relVz * relVz);

        final baseDrag =
            (isLychee ? 7.2 : (isCoconut ? 6.4 : 5.6)) * (0.75 + viscosity * 1.4);
        final quadDrag = isJelly ? 20.0 : 14.0;
        final damp =
            math.exp(-(baseDrag + quadDrag * relSpd + pearlStick[i] * 5.0) * sub * dt);
        final dvx = relVx * (1.0 - damp);
        final dvy = relVy * (1.0 - damp);
        final dvz = relVz * (1.0 - damp);
        pearlVx[i] -= dvx;
        pearlVy[i] -= dvy;
        pearlVz[i] -= dvz;

        // Newton's 3rd law: transfer opposite drag momentum back into nearby fluid
        if (w > 0 && relSpd > 0.02) {
          final react = 0.08 * sub / math.max(w, 1.0);
          for (var n = 0; n < particleCount; n++) {
            final ddx = pearlX[i] - px[n];
            final ddy = pearlY[i] - py[n];
            final ddz = pearlZ[i] - pz[n];
            final d2 = ddx * ddx + ddy * ddy + ddz * ddz;
            if (d2 > 0.00028) continue;
            final weight = (1.0 - math.sqrt(d2) / 0.0167) * react;
            vx[n] += dvx * weight;
            vy[n] += dvy * weight;
            vz[n] += dvz * weight;
          }
        }

        // Jellies tumble in the liquid and gently level out near the floor
        if (isJelly) {
          final rotDamp = math.exp(-3.4 * dt);
          pearlYawVel[i] *= rotDamp;
          pearlTiltVel[i] *= rotDamp;
          if (pearlY[i] < CupSpace.floorY + pearlR[i] * 1.6) {
            pearlTiltVel[i] -= pearlTilt[i] * 14.0 * dt;
            pearlTiltVel[i] *= math.exp(-5.0 * dt);
          }
          pearlYaw[i] += (pearlYawVel[i] + yawRate * 0.35) * dt;
          pearlTilt[i] = (pearlTilt[i] + pearlTiltVel[i] * dt).clamp(-1.1, 1.1);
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

    // Momentum-based collision resolution using pearl masses and restitution
    final rvx = pearlVx[j] - pearlVx[i];
    final rvy = pearlVy[j] - pearlVy[i];
    final rvz = pearlVz[j] - pearlVz[i];
    final vn = rvx * nx + rvy * ny + rvz * nz;
    if (vn < 0) {
      final mI = _pearlMass(i);
      final mJ = _pearlMass(j);
      final invMassSum = (1.0 / mI) + (1.0 / mJ);
      const e = 0.18;
      final jImp = -(1.0 + e) * vn / invMassSum;
      pearlVx[i] -= (jImp / mI) * nx;
      pearlVy[i] -= (jImp / mI) * ny;
      pearlVz[i] -= (jImp / mI) * nz;
      pearlVx[j] += (jImp / mJ) * nx;
      pearlVy[j] += (jImp / mJ) * ny;
      pearlVz[j] += (jImp / mJ) * nz;

      // Tangential Coulomb friction so stacked pearls roll naturally
      final tx = rvx - vn * nx;
      final ty = rvy - vn * ny;
      final tz = rvz - vn * nz;
      final tLen = math.sqrt(tx * tx + ty * ty + tz * tz);
      if (tLen > 1e-6) {
        final jt = math.min(tLen * 0.25 / invMassSum, jImp * 0.22);
        final ux = tx / tLen, uy = ty / tLen, uz = tz / tLen;
        pearlVx[i] += (jt / mI) * ux;
        pearlVy[i] += (jt / mI) * uy;
        pearlVz[i] += (jt / mI) * uz;
        pearlVx[j] -= (jt / mJ) * ux;
        pearlVy[j] -= (jt / mJ) * uy;
        pearlVz[j] -= (jt / mJ) * uz;
      }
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
