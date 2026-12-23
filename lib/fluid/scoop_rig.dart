import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'cup_space.dart';

/// Procedural high-detail 3D meshes for the boba strainer ladle (pivoted right
/// at its pouring lip `(0, 0, 0)` so wrist-tilting keeps the lip centered over
/// the cup mouth!) and crisp glass rim / thick glass base accents.
class ScoopRig {
  ScoopRig._();

  static const double bowlInnerRadius = 0.0255;
  static const double bowlOuterRadius = 0.0273;

  /// In scoop-local space, `(0, 0, 0)` is the pouring lip (`-X` edge of bowl),
  /// so the hemispherical bowl center sits at `(+bowlOuterRadius, 0, 0)`.
  static const double bowlCenterX = bowlOuterRadius;

  static Node build({
    required Material steelMaterial,
    required Material woodMaterial,
  }) {
    final root = Node();
    root.add(Node(mesh: Mesh(_buildPerforatedBowlAndNeck(), steelMaterial)));
    root.add(Node(mesh: Mesh(_buildWalnutHandle(), woodMaterial)));
    return root;
  }

  /// Builds a crisp rounded glass torus rim at `y = CupSpace.rimY` and a thick
  /// glass base ring at `y = 0.002` so the clear cup silhouette reads like
  /// real Café glassware with bright rim & base highlights.
  static MeshGeometry buildGlassRimAndFoot() {
    final pos = <double>[];
    final norm = <double>[];
    final idx = <int>[];

    void addTorus({
      required double yCenter,
      required double majorR,
      required double tubeR,
      double yScale = 1.0,
      int segs = 56,
      int tubeSegs = 14,
    }) {
      final baseVertex = pos.length ~/ 3;
      for (var i = 0; i <= segs; i++) {
        final u = (i / segs) * math.pi * 2.0;
        final cu = math.cos(u);
        final su = math.sin(u);
        for (var j = 0; j <= tubeSegs; j++) {
          final v = (j / tubeSegs) * math.pi * 2.0;
          final cv = math.cos(v);
          final sv = math.sin(v);
          final r = majorR + tubeR * cv;
          pos.addAll([cu * r, yCenter + tubeR * sv * yScale, su * r]);
          final nx = cu * cv;
          final ny = sv / yScale;
          final nz = su * cv;
          final inv = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz);
          norm.addAll([nx * inv, ny * inv, nz * inv]);
        }
      }
      final stride = tubeSegs + 1;
      for (var i = 0; i < segs; i++) {
        for (var j = 0; j < tubeSegs; j++) {
          final a = baseVertex + i * stride + j;
          final b = a + stride;
          final c = a + 1;
          final d = b + 1;
          idx.addAll([a, c, b, c, d, b]);
        }
      }
    }

    // Rounded polished top glass lip
    addTorus(
      yCenter: CupSpace.rimY,
      majorR: CupSpace.topInnerRadius + 0.0018,
      tubeR: 0.0020,
      yScale: 1.15,
    );
    // Heavy solid-glass foot ring at counter contact
    addTorus(
      yCenter: 0.0032,
      majorR: CupSpace.bottomInnerRadius + 0.0014,
      tubeR: 0.0030,
      yScale: 1.1,
    );

    return MeshGeometry.fromArrays(
      positions: Float32List.fromList(pos),
      normals: Float32List.fromList(norm),
      indices: idx,
    );
  }

  static bool _inDrainageHole(double dx, double dy, double dz, double rad) {
    // Normalize onto unit sphere centered at bowl
    final ux = dx / rad;
    final uy = dy / rad;
    final uz = dz / rad;
    if (uy > -0.36) return false;
    final qLen = math.sqrt(ux * ux + uz * uz);
    if (qLen < 0.13) return true;
    final ang = math.atan2(uz, ux);
    final sector = (ang / (math.pi / 3.0)).round() * (math.pi / 3.0);
    final hx = math.cos(sector) * 0.48;
    final hz = math.sin(sector) * 0.48;
    final dist = math.sqrt((ux - hx) * (ux - hx) + (uz - hz) * (uz - hz));
    return dist < 0.125;
  }

  static MeshGeometry _buildPerforatedBowlAndNeck() {
    final pos = <double>[];
    final norm = <double>[];
    final idx = <int>[];

    const latSegs = 22;
    const lonSegs = 44;

    // Build outer (shell=0) and inner (shell=1) hemispherical shells
    for (var shell = 0; shell < 2; shell++) {
      final rad = shell == 0 ? bowlOuterRadius : bowlInnerRadius;
      final sign = shell == 0 ? 1.0 : -1.0;
      final base = pos.length ~/ 3;

      for (var i = 0; i <= latSegs; i++) {
        // phi from 0 (rim y = +0.0015) down to -pi/2 (bottom pole y = -rad)
        final t = i / latSegs;
        final phi = 0.04 - t * (math.pi * 0.5 + 0.04);
        final cp = math.cos(phi);
        final sp = math.sin(phi);
        for (var j = 0; j <= lonSegs; j++) {
          final theta = (j / lonSegs) * math.pi * 2.0;
          final ct = math.cos(theta);
          final st = math.sin(theta);
          final dx = rad * cp * ct;
          final dy = rad * sp;
          final dz = rad * cp * st;
          pos.addAll([bowlCenterX + dx, dy, dz]);
          norm.addAll([cp * ct * sign, sp * sign, cp * st * sign]);
        }
      }

      final stride = lonSegs + 1;
      for (var i = 0; i < latSegs; i++) {
        for (var j = 0; j < lonSegs; j++) {
          final a = base + i * stride + j;
          final b = a + stride;
          final c = a + 1;
          final d = b + 1;

          // Check quad center for drainage strainer holes!
          final mx =
              (pos[a * 3] + pos[d * 3]) * 0.5 - bowlCenterX;
          final my = (pos[a * 3 + 1] + pos[d * 3 + 1]) * 0.5;
          final mz = (pos[a * 3 + 2] + pos[d * 3 + 2]) * 0.5;
          if (_inDrainageHole(mx, my, mz, rad)) continue;

          if (shell == 0) {
            idx.addAll([a, c, b, c, d, b]);
          } else {
            idx.addAll([a, b, c, c, b, d]);
          }
        }
      }
    }

    // Flat top rim annulus connecting inner and outer bowl lips
    final rimBase = pos.length ~/ 3;
    final rimY = bowlOuterRadius * math.sin(0.04);
    for (var j = 0; j <= lonSegs; j++) {
      final theta = (j / lonSegs) * math.pi * 2.0;
      final ct = math.cos(theta);
      final st = math.sin(theta);
      pos.addAll([
        bowlCenterX + bowlInnerRadius * ct,
        rimY,
        bowlInnerRadius * st,
      ]);
      norm.addAll([0, 1, 0]);
      pos.addAll([
        bowlCenterX + bowlOuterRadius * ct,
        rimY,
        bowlOuterRadius * st,
      ]);
      norm.addAll([0, 1, 0]);
    }
    for (var j = 0; j < lonSegs; j++) {
      final a = rimBase + j * 2;
      final b = a + 1;
      final c = a + 2;
      final d = a + 3;
      idx.addAll([a, c, b, c, d, b]);
    }

    // Angled stainless-steel neck collar welded to back (+X) of bowl
    _appendCylinder(
      pos: pos,
      norm: norm,
      idx: idx,
      start: vm.Vector3(bowlCenterX + bowlOuterRadius - 0.002, -0.002, 0),
      dir: vm.Vector3(0.89, 0.455, 0).normalized(),
      length: 0.034,
      r0: 0.0036,
      r1: 0.0044,
    );

    return MeshGeometry.fromArrays(
      positions: Float32List.fromList(pos),
      normals: Float32List.fromList(norm),
      indices: idx,
    );
  }

  static MeshGeometry _buildWalnutHandle() {
    final pos = <double>[];
    final norm = <double>[];
    final idx = <int>[];

    final dir = vm.Vector3(0.89, 0.455, 0).normalized();
    final neckStart = vm.Vector3(
      bowlCenterX + bowlOuterRadius - 0.002,
      -0.002,
      0,
    );
    final handleStart = neckStart + dir * 0.033;

    _appendCylinder(
      pos: pos,
      norm: norm,
      idx: idx,
      start: handleStart,
      dir: dir,
      length: 0.135,
      r0: 0.0054,
      r1: 0.0064,
      capStart: true,
      capEnd: true,
    );

    return MeshGeometry.fromArrays(
      positions: Float32List.fromList(pos),
      normals: Float32List.fromList(norm),
      indices: idx,
    );
  }

  static void _appendCylinder({
    required List<double> pos,
    required List<double> norm,
    required List<int> idx,
    required vm.Vector3 start,
    required vm.Vector3 dir,
    required double length,
    required double r0,
    required double r1,
    int segs = 20,
    bool capStart = false,
    bool capEnd = false,
  }) {
    final up = dir.y.abs() < 0.9 ? vm.Vector3(0, 1, 0) : vm.Vector3(1, 0, 0);
    final sideA = dir.cross(up).normalized();
    final sideB = dir.cross(sideA).normalized();

    final base = pos.length ~/ 3;
    for (var ring = 0; ring <= 1; ring++) {
      final along = ring * length;
      final r = ring == 0 ? r0 : r1;
      final center = start + dir * along;
      for (var s = 0; s <= segs; s++) {
        final a = (s / segs) * math.pi * 2.0;
        final ca = math.cos(a);
        final sa = math.sin(a);
        final radial = sideA * ca + sideB * sa;
        final p = center + radial * r;
        pos.addAll([p.x, p.y, p.z]);
        norm.addAll([radial.x, radial.y, radial.z]);
      }
    }
    final stride = segs + 1;
    for (var s = 0; s < segs; s++) {
      final a = base + s;
      final b = a + stride;
      final c = a + 1;
      final d = b + 1;
      idx.addAll([a, c, b, c, d, b]);
    }

    if (capStart) {
      final cIdx = pos.length ~/ 3;
      pos.addAll([start.x, start.y, start.z]);
      norm.addAll([-dir.x, -dir.y, -dir.z]);
      for (var s = 0; s <= segs; s++) {
        final a = (s / segs) * math.pi * 2.0;
        final p = start + (sideA * math.cos(a) + sideB * math.sin(a)) * r0;
        pos.addAll([p.x, p.y, p.z]);
        norm.addAll([-dir.x, -dir.y, -dir.z]);
      }
      for (var s = 0; s < segs; s++) {
        idx.addAll([cIdx, cIdx + 2 + s, cIdx + 1 + s]);
      }
    }
    if (capEnd) {
      final end = start + dir * length;
      final cIdx = pos.length ~/ 3;
      pos.addAll([end.x, end.y, end.z]);
      norm.addAll([dir.x, dir.y, dir.z]);
      for (var s = 0; s <= segs; s++) {
        final a = (s / segs) * math.pi * 2.0;
        final p = end + (sideA * math.cos(a) + sideB * math.sin(a)) * r1;
        pos.addAll([p.x, p.y, p.z]);
        norm.addAll([dir.x, dir.y, dir.z]);
      }
      for (var s = 0; s < segs; s++) {
        idx.addAll([cIdx, cIdx + 1 + s, cIdx + 2 + s]);
      }
    }
  }
}
