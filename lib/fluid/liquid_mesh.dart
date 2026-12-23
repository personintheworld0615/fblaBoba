import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';

import 'cup_space.dart';
import 'drinks.dart';
import 'pbf_fluid.dart';

/// Closed 3D liquid volume with analytical smooth normals, seamless UVs,
/// capillary meniscus, and per-vertex subsurface pearl-window shading so
/// pearls pressing against the glass appear dark, glossy, and 3D rather than
/// washed out by alpha-blended milk.
class LiquidMesh {
  LiquidMesh() {
    _buildTopology();
    _fillRestPose();
    geometry = MeshGeometry.fromArrays(
      positions: positions,
      normals: normals,
      texCoords: texCoords,
      colors: colors,
      indices: indices,
      storage: GeometryStorage.updatable,
    );
  }

  static const int rings = 12;
  static const int sideRings = 26;
  static const int sectors = 52;

  late final MeshGeometry geometry;
  late final Float32List positions;
  late final Float32List normals;
  late final Float32List texCoords;
  late final Float32List colors;
  late final List<int> indices;

  double surfaceHeight = CupSpace.fillHeight;

  int get _surfaceCount => 1 + rings * sectors;
  int get _sideCols => sectors + 1;
  int get _sideCount => (sideRings + 1) * _sideCols;

  static final double _taperSlope =
      (CupSpace.topInnerRadius - CupSpace.bottomInnerRadius) / CupSpace.rimY;

  void _buildTopology() {
    final surface = _surfaceCount;
    final side = _sideCount;
    final bottom = 1 + sectors;
    final total = surface + side + bottom;
    positions = Float32List(total * 3);
    normals = Float32List(total * 3);
    texCoords = Float32List(total * 2);
    colors = Float32List(total * 4);

    for (var i = 0; i < total; i++) {
      colors[i * 4] = 1.0;
      colors[i * 4 + 1] = 1.0;
      colors[i * 4 + 2] = 1.0;
      colors[i * 4 + 3] = 0.99;
    }

    // Matches scene3d CylinderGeometry: v = 0.0 is row 0 (top milk surface),
    // v = 1.0 is row size-1 (bottom syrup/compote).
    texCoords[0] = 0.5;
    texCoords[1] = 0.01;
    for (var r = 1; r <= rings; r++) {
      final frac = r / rings;
      for (var s = 0; s < sectors; s++) {
        final idx = 1 + (r - 1) * sectors + s;
        texCoords[idx * 2] = s / sectors;
        texCoords[idx * 2 + 1] = 0.01 + frac * 0.03;
      }
    }

    final sideStart = surface;
    for (var r = 0; r <= sideRings; r++) {
      final v = r / sideRings;
      for (var s = 0; s < _sideCols; s++) {
        final idx = sideStart + r * _sideCols + s;
        texCoords[idx * 2] = s / sectors;
        texCoords[idx * 2 + 1] = v;
      }
    }

    final bottomStart = surface + side;
    texCoords[bottomStart * 2] = 0.5;
    texCoords[bottomStart * 2 + 1] = 0.99;
    for (var s = 0; s < sectors; s++) {
      final idx = bottomStart + 1 + s;
      texCoords[idx * 2] = s / sectors;
      texCoords[idx * 2 + 1] = 0.98;
    }

    final tris = <int>[];
    // Top surface, facing +Y (CCW when viewed from +Y).
    for (var s = 0; s < sectors; s++) {
      final a = 1 + s;
      final b = 1 + (s + 1) % sectors;
      tris.addAll([0, b, a]);
    }
    for (var r = 1; r < rings; r++) {
      for (var s = 0; s < sectors; s++) {
        final i0 = 1 + (r - 1) * sectors + s;
        final i1 = 1 + (r - 1) * sectors + (s + 1) % sectors;
        final i2 = 1 + r * sectors + s;
        final i3 = 1 + r * sectors + (s + 1) % sectors;
        tris.addAll([i0, i1, i2, i1, i3, i2]);
      }
    }

    // Side cylinder wall, facing outward (CCW when viewed from outside).
    for (var r = 0; r < sideRings; r++) {
      for (var s = 0; s < sectors; s++) {
        final i0 = sideStart + r * _sideCols + s;
        final i1 = sideStart + r * _sideCols + s + 1;
        final i2 = sideStart + (r + 1) * _sideCols + s;
        final i3 = sideStart + (r + 1) * _sideCols + s + 1;
        tris.addAll([i0, i1, i2, i1, i3, i2]);
      }
    }

    // Bottom disc, facing -Y (CCW when viewed from -Y).
    final bottomCenter = bottomStart;
    for (var s = 0; s < sectors; s++) {
      final a = bottomStart + 1 + s;
      final b = bottomStart + 1 + (s + 1) % sectors;
      tris.addAll([bottomCenter, a, b]);
    }

    indices = tris;
  }

  void _writePosNorm(
    int idx,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
  ) {
    final o = idx * 3;
    positions[o] = x;
    positions[o + 1] = y;
    positions[o + 2] = z;
    normals[o] = nx;
    normals[o + 1] = ny;
    normals[o + 2] = nz;
  }

  void _fillRestPose() {
    final heights = List<double>.filled(_surfaceCount, CupSpace.fillHeight);
    _writeGeometryFromHeights(heights);
  }

  void _writeGeometryFromHeights(List<double> heights) {
    // Top surface vertices + wave-tilted upward normals
    _writePosNorm(0, 0, heights[0], 0, 0, 1, 0);
    for (var r = 1; r <= rings; r++) {
      final frac = r / rings;
      for (var s = 0; s < sectors; s++) {
        final idx = 1 + (r - 1) * sectors + s;
        final a = s * math.pi * 2 / sectors;
        final ca = math.cos(a);
        final sa = math.sin(a);
        final y = heights[idx];
        final radius = CupSpace.innerRadiusAt(y) * frac * 0.994;

        // Approximate radial & tangential wave slope for glistening liquid specular!
        final innerIdx = r == 1 ? 0 : (1 + (r - 2) * sectors + s);
        final dr = math.max(0.002, radius / r);
        final slopeR = (y - heights[innerIdx]) / dr;
        final nx = -ca * slopeR;
        final nz = -sa * slopeR;
        final inv = 1.0 / math.sqrt(nx * nx + 1.0 + nz * nz);
        _writePosNorm(idx, ca * radius, y, sa * radius, nx * inv, inv, nz * inv);
      }
    }

    // Side cone wall vertices + true outward cone normals
    final sideStart = _surfaceCount;
    final nInv = 1.0 / math.sqrt(1.0 + _taperSlope * _taperSlope);
    final nyWall = -_taperSlope * nInv;
    for (var r = 0; r <= sideRings; r++) {
      final t = r / sideRings;
      for (var s = 0; s < _sideCols; s++) {
        final sWrap = s % sectors;
        final a = sWrap * math.pi * 2 / sectors;
        final ca = math.cos(a);
        final sa = math.sin(a);
        final top = heights[1 + (rings - 1) * sectors + sWrap];
        final y = CupSpace.floorY + (top - CupSpace.floorY) * (1 - t);
        final radius = CupSpace.innerRadiusAt(y) * 0.994;
        _writePosNorm(
          sideStart + r * _sideCols + s,
          ca * radius,
          y,
          sa * radius,
          ca * nInv,
          nyWall,
          sa * nInv,
        );
      }
    }

    // Bottom disc vertices + downward normal
    final bottomStart = sideStart + _sideCount;
    _writePosNorm(bottomStart, 0, CupSpace.floorY + 0.0005, 0, 0, -1, 0);
    for (var s = 0; s < sectors; s++) {
      final a = s * math.pi * 2 / sectors;
      final radius = CupSpace.innerRadiusAt(CupSpace.floorY) * 0.994;
      _writePosNorm(
        bottomStart + 1 + s,
        math.cos(a) * radius,
        CupSpace.floorY + 0.0005,
        math.sin(a) * radius,
        0,
        -1,
        0,
      );
    }
  }

  void update(PbfFluid fluid, {BobaDrink? drink}) {
    final ys = [for (var i = 0; i < fluid.particleCount; i++) fluid.py[i]]
      ..sort();
    final bulk = math
        .max(
          CupSpace.fillHeight,
          ys[(ys.length * 0.9).floor()] + CupSpace.particleRadius,
        )
        .clamp(CupSpace.floorY + 0.02, CupSpace.lidY - 0.006);
    surfaceHeight = bulk;

    final heights = List<double>.filled(_surfaceCount, bulk);
    heights[0] = bulk * 0.84 + _sampleHeight(fluid, 0, 0) * 0.16;
    for (var r = 1; r <= rings; r++) {
      final frac = r / rings;
      final meniscus = frac > 0.80
          ? math.pow((frac - 0.80) / 0.20, 2) * 0.0024
          : 0.0;
      for (var s = 0; s < sectors; s++) {
        final a = s * math.pi * 2 / sectors;
        final radius =
            CupSpace.innerRadiusAt(CupSpace.fillHeight) * frac * 0.985;
        heights[1 + (r - 1) * sectors + s] =
            bulk * 0.84 +
            _sampleHeight(fluid, math.cos(a) * radius, math.sin(a) * radius) *
                0.16 +
            meniscus;
      }
    }
    _smooth(heights);
    _writeGeometryFromHeights(heights);
    _shadePearlWindows(fluid, bulk);

    geometry.updatePositions(positions);
    geometry.updateNormals(normals);
    geometry.updateColors(colors);
  }

  /// Computes subsurface pearl occlusion & thin-film milk window on the outer
  /// liquid wall so pearls pressed near the glass read dark, glossy, and 3D
  /// instead of turning into chalky white ghosts behind opaque milk!
  void _shadePearlWindows(PbfFluid fluid, double bulk) {
    // Top surface stays creamy opaque
    for (var i = 0; i < _surfaceCount; i++) {
      colors[i * 4] = 1.0;
      colors[i * 4 + 1] = 1.0;
      colors[i * 4 + 2] = 1.0;
      colors[i * 4 + 3] = 0.99;
    }

    const pr = CupSpace.pearlRadius;
    const outerHalo = pr * 2.45;
    const outerHalo2 = outerHalo * outerHalo;

    final sideStart = _surfaceCount;
    final sideEnd = sideStart + _sideCount;
    for (var idx = sideStart; idx < sideEnd; idx++) {
      final vx = positions[idx * 3];
      final vy = positions[idx * 3 + 1];
      final vz = positions[idx * 3 + 2];

      // Subtle natural vertical depth shading (slightly richer toward cup floor)
      final hFrac = ((vy - CupSpace.floorY) / (bulk - CupSpace.floorY)).clamp(
        0.0,
        1.0,
      );
      var shade = 0.84 + 0.16 * hFrac;
      var alpha = 0.96;

      // Only check pearls when below surface
      if (vy < bulk + pr) {
        var minD2 = outerHalo2;
        for (var p = 0; p < fluid.pearlCount; p++) {
          if (!fluid.pearlActive(p)) continue;
          final dy = fluid.pearlY[p] - vy;
          if (dy.abs() > outerHalo) continue;
          final dx = fluid.pearlX[p] - vx;
          final dz = fluid.pearlZ[p] - vz;
          final d2 = dx * dx + dy * dy + dz * dz;
          if (d2 < minD2) minD2 = d2;
        }

        if (minD2 < outerHalo2) {
          final d = math.sqrt(minD2);
          final close = (1.0 - (d - pr * 0.88) / (outerHalo - pr * 0.88))
              .clamp(0.0, 1.0);
          final smooth = close * close * (3.0 - 2.0 * close);
          // Warm dark subsurface shadow halo + thinned milk right over front pearls
          shade *= 1.0 - 0.52 * smooth;
          alpha = 0.96 - 0.72 * (smooth * smooth);
        }
      }

      colors[idx * 4] = shade;
      colors[idx * 4 + 1] = shade * 0.98;
      colors[idx * 4 + 2] = shade * 0.95;
      colors[idx * 4 + 3] = alpha;
    }

    final bottomStart = sideEnd;
    final total = colors.length ~/ 4;
    for (var idx = bottomStart; idx < total; idx++) {
      colors[idx * 4] = 0.72;
      colors[idx * 4 + 1] = 0.70;
      colors[idx * 4 + 2] = 0.68;
      colors[idx * 4 + 3] = 0.99;
    }
  }

  double _sampleHeight(PbfFluid fluid, double x, double z) {
    final nearby = <double>[];
    for (var i = 0; i < fluid.particleCount; i++) {
      final dx = fluid.px[i] - x;
      final dz = fluid.pz[i] - z;
      final d2 = dx * dx + dz * dz;
      if (d2 > 0.00038) continue;
      nearby.add(fluid.py[i]);
    }
    if (nearby.isEmpty) return CupSpace.fillHeight;
    nearby.sort();
    final top =
        nearby[(nearby.length * 0.88).floor().clamp(0, nearby.length - 1)];
    return (top + CupSpace.particleRadius).clamp(
      CupSpace.floorY + 0.018,
      CupSpace.lidY - 0.003,
    );
  }

  void _smooth(List<double> heights) {
    for (var pass = 0; pass < 2; pass++) {
      final copy = List<double>.from(heights);
      heights[0] = copy[0];
      for (var s = 0; s < sectors; s++) {
        heights[0] += copy[1 + s];
      }
      heights[0] /= 1 + sectors;
      for (var r = 1; r <= rings; r++) {
        for (var s = 0; s < sectors; s++) {
          final i = 1 + (r - 1) * sectors + s;
          final prev = 1 + (r - 1) * sectors + (s - 1 + sectors) % sectors;
          final next = 1 + (r - 1) * sectors + (s + 1) % sectors;
          heights[i] = copy[i] * 0.46 + (copy[prev] + copy[next]) * 0.27;
        }
      }
    }
  }
}
