import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'pearl_sim.dart';
import 'shop_background.dart';

/// Simulated key light from the top right. No drawn window.
const Offset kLight = Offset(0.62, -0.78);

class CupView {
  CupView(this.size)
    : scale = (size.height * 0.40) / CupGeom.floorY,
      origin = Offset(size.width / 2, size.height * 0.40);

  final Size size;
  final double scale;
  final Offset origin;

  /// Camera matched to the shop still: 3/4, looking slightly down.
  static const double yScale = 0.88;
  static const double zScale = 0.32;
  static const double yaw = 0.08;

  Offset project(double x, double y, double z) => Offset(
    origin.dx + x * scale + z * scale * yaw,
    origin.dy + y * scale * yScale + z * scale * zScale,
  );

  Offset toScreen(double x, double y) => project(x, y, 0);

  double toPx(double meters) => meters * scale;

  double depthScale(double z) => (1.0 + z * 4.2).clamp(0.74, 1.28);

  Rect ellipseAt(double y, double halfWidth) {
    final pts = ring(y, halfWidth);
    var minX = pts.first.dx;
    var maxX = pts.first.dx;
    var minY = pts.first.dy;
    var maxY = pts.first.dy;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  List<Offset> ring(double y, double halfWidth, {int samples = 56}) {
    return [
      for (var i = 0; i < samples; i++)
        project(
          math.cos(i / samples * math.pi * 2) * halfWidth,
          y,
          math.sin(i / samples * math.pi * 2) * halfWidth,
        ),
    ];
  }

  Path ringPath(double y, double halfWidth) {
    final pts = ring(y, halfWidth);
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    return path;
  }
}

class BobaCupPainter extends CustomPainter {
  BobaCupPainter({
    required this.sim,
    required this.teaFill,
    this.paintBackground = true,
  });

  final PearlSim? sim;
  final double teaFill;
  final bool paintBackground;

  @override
  void paint(Canvas canvas, Size size) {
    final view = CupView(size);
    if (paintBackground) {
      ShopBackground.paint(canvas, size);
    }
    _paintDropShadow(canvas, view);
    _paintCylinderBody(canvas, view);
    _paintInnerCavity(canvas, view);
    _paintTigerStripes(canvas, view);
    _paintTeaVolume(canvas, view);
    _paintSubmerged(canvas, view);
    _paintTeaSurface(canvas, view);
    _paintSurfaceContents(canvas, view);
    _paintFrontGlass(canvas, view);
    _paintCondensation(canvas, view);
    _paintRims(canvas, view);
  }

  double get _teaTop => sim?.teaTop ?? CupGeom.teaTopForFill(teaFill);

  Path _cylinderPath(CupView view, {required bool inner}) {
    final topHalf = inner
        ? CupGeom.topInnerHalf
        : CupGeom.outerHalfAt(CupGeom.mouthY);
    final botHalf = inner
        ? CupGeom.bottomInnerHalf
        : CupGeom.outerHalfAt(CupGeom.floorY);
    return _silhouette(
      view.ring(CupGeom.mouthY, topHalf),
      view.ring(CupGeom.floorY, botHalf),
      frontOnly: false,
    );
  }

  Path _frontWallPath(CupView view) {
    return _silhouette(
      view.ring(CupGeom.mouthY, CupGeom.outerHalfAt(CupGeom.mouthY)),
      view.ring(CupGeom.floorY, CupGeom.outerHalfAt(CupGeom.floorY)),
      frontOnly: true,
    );
  }

  Path _silhouette(
    List<Offset> top,
    List<Offset> bot, {
    required bool frontOnly,
  }) {
    int extreme(List<Offset> pts, {required bool left}) {
      var best = 0;
      for (var i = 1; i < pts.length; i++) {
        if (left ? pts[i].dx < pts[best].dx : pts[i].dx > pts[best].dx) {
          best = i;
        }
      }
      return best;
    }

    List<Offset> arc(
      List<Offset> pts,
      int from,
      int to, {
      required bool front,
    }) {
      List<Offset> walk(int step) {
        final out = <Offset>[pts[from]];
        var i = from;
        while (i != to) {
          i = (i + step + pts.length) % pts.length;
          out.add(pts[i]);
        }
        return out;
      }

      final a = walk(1);
      final b = walk(-1);
      double avgY(List<Offset> path) =>
          path.fold<double>(0, (sum, p) => sum + p.dy) / path.length;
      if (front) return avgY(a) >= avgY(b) ? a : b;
      return avgY(a) <= avgY(b) ? a : b;
    }

    final leftTop = extreme(top, left: true);
    final rightTop = extreme(top, left: false);
    final leftBot = extreme(bot, left: true);
    final rightBot = extreme(bot, left: false);
    final path = Path()..moveTo(top[leftTop].dx, top[leftTop].dy);
    path.lineTo(bot[leftBot].dx, bot[leftBot].dy);
    for (final p in arc(bot, leftBot, rightBot, front: true).skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.lineTo(top[rightTop].dx, top[rightTop].dy);
    final closeArc = frontOnly
        ? arc(top, rightTop, leftTop, front: true)
        : arc(top, rightTop, leftTop, front: false);
    for (final p in closeArc.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    return path;
  }

  void _paintFrontRing(Canvas canvas, List<Offset> pts, Paint paint) {
    _paintRingHalf(canvas, pts, paint, front: true);
  }

  void _paintBackRing(Canvas canvas, List<Offset> pts, Paint paint) {
    _paintRingHalf(canvas, pts, paint, front: false);
  }

  void _paintRingHalf(
    Canvas canvas,
    List<Offset> pts,
    Paint paint, {
    required bool front,
  }) {
    var left = 0;
    var right = 0;
    for (var i = 1; i < pts.length; i++) {
      if (pts[i].dx < pts[left].dx) left = i;
      if (pts[i].dx > pts[right].dx) right = i;
    }

    List<Offset> walk(int step) {
      final out = <Offset>[pts[left]];
      var i = left;
      while (i != right) {
        i = (i + step + pts.length) % pts.length;
        out.add(pts[i]);
      }
      return out;
    }

    final a = walk(1);
    final b = walk(-1);
    double avgY(List<Offset> path) =>
        path.fold<double>(0, (sum, p) => sum + p.dy) / path.length;
    final chosen = front
        ? (avgY(a) >= avgY(b) ? a : b)
        : (avgY(a) <= avgY(b) ? a : b);
    final path = Path()..moveTo(chosen.first.dx, chosen.first.dy);
    for (final p in chosen.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, paint);
  }

  void _paintDropShadow(Canvas canvas, CupView view) {
    final floor = view.ellipseAt(
      CupGeom.floorY + 0.006,
      CupGeom.outerHalfAt(CupGeom.floorY) * 1.18,
    );
    canvas.drawOval(
      floor.shift(Offset(-view.toPx(0.008), view.toPx(0.006))),
      Paint()
        ..color = const Color(0x552C2118)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: view.project(0, CupGeom.floorY + 0.002, 0.004),
        width: floor.width * 0.92,
        height: floor.height * 0.72,
      ),
      Paint()
        ..color = const Color(0x66201008)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
    );
  }

  void _paintCylinderBody(Canvas canvas, CupView view) {
    final body = _cylinderPath(view, inner: false);
    final bounds = body.getBounds();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(bounds.left, bounds.center.dy),
          Offset(bounds.right, bounds.center.dy),
          const [
            Color(0x886E8796),
            Color(0x55D5E8F2),
            Color(0x33FFFFFF),
            Color(0x66B7CDD8),
            Color(0x886A8292),
          ],
          const [0.0, 0.22, 0.48, 0.76, 1.0],
        ),
    );

    final rim = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(
        view.ringPath(CupGeom.mouthY, CupGeom.outerHalfAt(CupGeom.mouthY)),
        Offset.zero,
      )
      ..addPath(
        view.ringPath(CupGeom.mouthY, CupGeom.topInnerHalf),
        Offset.zero,
      );
    canvas.drawPath(rim, Paint()..color = const Color(0x99E7F4FA));
  }

  void _paintInnerCavity(Canvas canvas, CupView view) {
    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));

    final floor = view.ellipseAt(CupGeom.floorY, CupGeom.bottomInnerHalf);
    canvas.drawPath(
      view.ringPath(CupGeom.floorY, CupGeom.bottomInnerHalf),
      Paint()
        ..shader = ui.Gradient.radial(
          floor.center.translate(floor.width * 0.12, -floor.height * 0.1),
          floor.width * 0.55,
          const [Color(0xFF7A4520), Color(0xFF3A1C0C)],
        ),
    );

    _paintBackRing(
      canvas,
      view.ring(CupGeom.mouthY, CupGeom.topInnerHalf),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.006)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x88F4FBFF),
    );

    final cavity = _cylinderPath(view, inner: true).getBounds();
    canvas.drawRect(
      cavity,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(cavity.left, cavity.center.dy),
          Offset(cavity.right, cavity.center.dy),
          const [Color(0x33D7EEF8), Color(0x11FFFFFF), Color(0x28B7CDD8)],
          const [0.0, 0.55, 1.0],
        ),
    );
    canvas.restore();
  }

  void _paintTigerStripes(Canvas canvas, CupView view) {
    final seed = sim?.plan.stripeSeed ?? 11;
    final rng = math.Random(seed);
    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));
    for (var i = 0; i < 10; i++) {
      final backWall = i < 6;
      var y = 0.028 + rng.nextDouble() * 0.07;
      final path = Path();
      var started = false;
      for (var s = 0; s < 6; s++) {
        final half = CupGeom.innerHalfAt(y) - 0.003;
        final x = (i.isEven ? -1.0 : 1.0) * (half - rng.nextDouble() * 0.005);
        final z = backWall
            ? -math.sqrt(math.max(0, half * half - x * x)) * 0.92
            : math.sqrt(math.max(0, half * half - x * x)) * 0.55;
        final p = view.project(x, y, z);
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
        y += 0.012 + rng.nextDouble() * 0.01;
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = view.toPx(0.004 + rng.nextDouble() * 0.004)
          ..strokeCap = StrokeCap.round
          ..color = Color.fromRGBO(
            92,
            42,
            16,
            backWall ? 0.58 : 0.3 + rng.nextDouble() * 0.16,
          ),
      );
    }
    canvas.restore();
  }

  void _paintTeaVolume(Canvas canvas, CupView view) {
    final teaTop = _teaTop;
    if (teaTop >= CupGeom.floorY) return;
    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));

    final topHalf = CupGeom.innerHalfAt(teaTop);
    final surface = view.ellipseAt(teaTop, topHalf);
    final floor = view.ellipseAt(CupGeom.floorY, CupGeom.bottomInnerHalf);
    final tea = _silhouette(
      view.ring(teaTop, topHalf),
      view.ring(CupGeom.floorY, CupGeom.bottomInnerHalf),
      frontOnly: true,
    );

    canvas.drawPath(
      tea,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(surface.center.dx, surface.top),
          Offset(floor.center.dx, floor.bottom),
          const [
            Color(0xDDE8C07A),
            Color(0xE0C9843A),
            Color(0xE89A5420),
            Color(0xF06B3412),
          ],
          const [0.0, 0.28, 0.66, 1.0],
        ),
    );

    canvas.drawPath(
      tea,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(surface.left, surface.center.dy),
          Offset(surface.right, surface.center.dy),
          const [Color(0x7730180C), Color(0x11FFFFFF), Color(0x5530180C)],
          const [0.0, 0.52, 1.0],
        ),
    );
    canvas.restore();
  }

  List<Pearl> _spawnedPearls() {
    final pearls = sim?.pearls.where((pearl) => pearl.spawned).toList() ?? [];
    pearls.sort((a, b) {
      final depth = a.z.compareTo(b.z);
      return depth != 0 ? depth : b.y.compareTo(a.y);
    });
    return pearls;
  }

  void _paintSubmerged(Canvas canvas, CupView view) {
    final teaTop = _teaTop;
    final pearls = _spawnedPearls();

    for (final pearl in pearls) {
      if (pearl.y < CupGeom.mouthY) {
        _paintPearl(canvas, view, pearl, pearls, submerged: false);
      }
    }

    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));
    for (final pearl in pearls) {
      if (pearl.y < CupGeom.mouthY) continue;
      if (pearl.y - pearl.radius > teaTop) {
        _paintPearl(canvas, view, pearl, pearls, submerged: true);
      }
    }
    canvas.restore();
  }

  void _paintSurfaceContents(Canvas canvas, CupView view) {
    final teaTop = _teaTop;
    final pearls = _spawnedPearls();
    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));

    for (final pearl in pearls) {
      if (pearl.y < CupGeom.mouthY) continue;
      if (pearl.y - pearl.radius <= teaTop) {
        _paintPearl(canvas, view, pearl, pearls, submerged: false);
      }
    }

    _paintStraw(canvas, view);
    canvas.restore();
  }

  void _paintPearl(
    Canvas canvas,
    CupView view,
    Pearl pearl,
    List<Pearl> all, {
    required bool submerged,
  }) {
    final center = view.project(pearl.x, pearl.y, pearl.z);
    final r = view.toPx(pearl.radius) * view.depthScale(pearl.z);
    final squash = pearl.squash.clamp(0.78, 1.08);
    final back = ((-pearl.z + 0.04) / 0.08).clamp(0.0, 1.0);
    final floorGap = (CupGeom.floorY - pearl.radius - pearl.y).abs();
    final onFloor = floorGap < 0.0022;

    for (final other in all) {
      if (identical(other, pearl) || !other.spawned) continue;
      final dx = other.x - pearl.x;
      final dy = other.y - pearl.y;
      final dz = other.z - pearl.z;
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (dist > pearl.radius + other.radius + 0.0012) continue;
      if (other.z > pearl.z) continue;
      final mid = view.project(
        (pearl.x + other.x) / 2,
        (pearl.y + other.y) / 2,
        (pearl.z + other.z) / 2,
      );
      canvas.drawOval(
        Rect.fromCenter(center: mid, width: r * 0.92, height: r * 0.4),
        Paint()
          ..color = const Color(0x77201008)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8),
      );
    }

    final shadowCenter = onFloor
        ? view.project(pearl.x, CupGeom.floorY - pearl.radius * 0.15, pearl.z)
        : center.translate(r * 0.08, r * 0.72);
    canvas.drawOval(
      Rect.fromCenter(
        center: shadowCenter,
        width: r * (onFloor ? 2.05 : 1.7),
        height: r * (onFloor ? 0.62 : 0.5),
      ),
      Paint()
        ..color = Color.fromRGBO(20, 10, 6, onFloor ? 0.46 : 0.30 + back * 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
    );

    final wallHalf = CupGeom.innerHalfAt(pearl.y) - pearl.radius;
    final radial = math.sqrt(pearl.x * pearl.x + pearl.z * pearl.z);
    if (wallHalf - radial < 0.0024 && radial > 0) {
      final wall = view.project(
        pearl.x / radial * (wallHalf + pearl.radius * 0.35),
        pearl.y,
        pearl.z / radial * (wallHalf + pearl.radius * 0.35),
      );
      canvas.drawOval(
        Rect.fromCenter(center: wall, width: r * 0.7, height: r * 1.15),
        Paint()
          ..color = const Color(0x55201008)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
      );
    }

    // Soft warm halo so black tapioca still separates from the tea.
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: r * 2.35,
        height: r * 2.35 * squash,
      ),
      Paint()
        ..color = Color.lerp(
          const Color(0x443A2418),
          const Color(0x44281810),
          pearl.tone,
        )!
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
    );

    final body = Rect.fromCenter(
      center: center,
      width: r * 2,
      height: r * 2 * squash,
    );

    final lit = Color.lerp(
      const Color(0xFF4A342C),
      const Color(0xFF3A2822),
      pearl.tone,
    )!;
    final mid = Color.lerp(
      const Color(0xFF241814),
      const Color(0xFF1A100C),
      pearl.tone,
    )!;
    final deep = Color.lerp(
      const Color(0xFF0E0A08),
      const Color(0xFF080605),
      pearl.tone,
    )!;

    canvas.save();
    canvas.clipPath(Path()..addOval(body));

    canvas.drawOval(
      body,
      Paint()
        ..shader = ui.Gradient.radial(
          center.translate(r * kLight.dx * 0.42, r * kLight.dy * 0.42),
          r * 1.35,
          [
            Color.lerp(lit, const Color(0xFF2A1C18), back * 0.42)!,
            Color.lerp(mid, const Color(0xFF100C0A), back * 0.35)!,
            deep,
          ],
          const [0.0, 0.46, 1.0],
        ),
    );

    // Terminator on the lower-left, opposite the top-right key.
    canvas.drawOval(
      Rect.fromCenter(
        center: center.translate(-r * 0.28, r * 0.34),
        width: r * 1.7,
        height: r * 1.7 * squash,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          center.translate(-r * 0.28, r * 0.34),
          r * 0.95,
          const [Color(0x88201008), Color(0x00000000)],
        ),
    );

    // Thin warm rim so the black pearls keep a cooked, glossy edge.
    canvas.drawArc(
      body.deflate(r * 0.06),
      0.55,
      1.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.16
        ..color = const Color(0x665A3A2A)
        ..strokeCap = StrokeCap.round,
    );

    if (submerged) {
      canvas.drawOval(body, Paint()..color = const Color(0x33201008));
    }
    canvas.restore();

    // Tight specular from the top-right daylight.
    final spec = center.translate(r * 0.30, -r * 0.32 * squash);
    canvas.drawOval(
      Rect.fromCenter(
        center: spec,
        width: r * (0.34 + pearl.gloss * 0.18),
        height: r * 0.16,
      ),
      Paint()..color = Color.fromRGBO(255, 248, 236, 0.62 + pearl.gloss * 0.28),
    );
    canvas.drawCircle(
      spec.translate(-r * 0.07, r * 0.04),
      r * 0.055,
      Paint()..color = const Color(0xF2FFFFFF),
    );
  }

  void _paintTeaSurface(Canvas canvas, CupView view) {
    final teaTop = _teaTop;
    canvas.save();
    canvas.clipPath(_cylinderPath(view, inner: true));
    final surface = view.ellipseAt(teaTop, CupGeom.innerHalfAt(teaTop));

    final teaRing = view.ringPath(teaTop, CupGeom.innerHalfAt(teaTop));
    canvas.drawPath(
      teaRing,
      Paint()
        ..shader = ui.Gradient.linear(
          surface.topRight,
          surface.bottomLeft,
          const [Color(0xAAF6D7A0), Color(0x88C9843A), Color(0x778A4A1C)],
          const [0.0, 0.5, 1.0],
        ),
    );
    canvas.drawPath(
      teaRing,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = const Color(0xBBFFF4DC),
    );

    final rng = math.Random(sim?.plan.seed ?? 3);
    for (var i = 0; i < 14; i++) {
      final x = (rng.nextDouble() * 2 - 1) * CupGeom.innerHalfAt(teaTop) * 0.7;
      final z = (rng.nextDouble() * 2 - 1) * CupGeom.innerHalfAt(teaTop) * 0.55;
      final p = view.project(x, teaTop, z);
      canvas.drawOval(
        Rect.fromCenter(
          center: p,
          width: view.toPx(0.006 + rng.nextDouble() * 0.006),
          height: view.toPx(0.0028),
        ),
        Paint()..color = const Color(0x88FFF6E4),
      );
    }

    for (final ripple in sim?.ripples ?? const <Ripple>[]) {
      final t = (ripple.age / 0.7).clamp(0.0, 1.0);
      final c = view.project(ripple.x, ripple.y, ripple.z);
      canvas.drawOval(
        Rect.fromCenter(
          center: c,
          width: view.toPx(0.012 + t * 0.032) * view.depthScale(ripple.z),
          height: view.toPx(0.006 + t * 0.016),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Color.fromRGBO(255, 236, 210, 0.55 * (1 - t)),
      );
    }
    canvas.restore();
  }

  void _paintStraw(Canvas canvas, CupView view) {
    final top = view.project(0.012, -0.075, 0.008);
    final surface = view.project(0.007, _teaTop, 0.004);
    final mid = view.project(0.007, _teaTop + 0.012, 0.004);
    final end = view.project(0.002, _teaTop + 0.058, -0.008);
    final w = view.toPx(0.0084);
    final refract = Offset(w * 0.28, w * 0.08);

    canvas.drawLine(
      top.translate(w * 0.18, w * 0.12),
      end.translate(w * 0.18, w * 0.12),
      Paint()
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x55201008)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
    );
    canvas.drawLine(
      top,
      surface,
      Paint()
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          top.translate(-w * 0.5, 0),
          top.translate(w * 0.5, 0),
          const [Color(0xFFD8BE90), Color(0xFFF3E2BE), Color(0xFFC4A06A)],
          const [0.0, 0.45, 1.0],
        ),
    );
    canvas.drawLine(
      surface.translate(refract.dx, refract.dy),
      end.translate(refract.dx, refract.dy),
      Paint()
        ..strokeWidth = w * 1.06
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xB8A86A32),
    );
    canvas.drawLine(
      surface.translate(refract.dx, refract.dy),
      mid.translate(refract.dx, refract.dy),
      Paint()
        ..strokeWidth = w * 0.42
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x66F3E2BE),
    );
    canvas.drawLine(
      top.translate(-w * 0.22, 0),
      surface.translate(-w * 0.22, 0),
      Paint()
        ..strokeWidth = w * 0.22
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xCCFFFFFF),
    );
    canvas.drawLine(
      top.translate(w * 0.28, 0),
      surface.translate(w * 0.28, 0),
      Paint()
        ..strokeWidth = w * 0.16
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x668A6A3A),
    );
    canvas.drawOval(
      Rect.fromCenter(center: top, width: w * 1.15, height: w * 0.55),
      Paint()..color = const Color(0xFFF3E2BE),
    );
    canvas.drawOval(
      Rect.fromCenter(center: top, width: w * 0.62, height: w * 0.28),
      Paint()..color = const Color(0xFF8A6A3A),
    );

    canvas.drawOval(
      Rect.fromCenter(
        center: surface.translate(refract.dx * 0.35, 0),
        width: w * 1.85,
        height: w * 0.72,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..color = const Color(0xDDFFF1D2),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: surface.translate(refract.dx * 0.35, w * 0.08),
        width: w * 1.45,
        height: w * 0.42,
      ),
      Paint()..color = const Color(0x66C9843A),
    );
  }

  void _paintFrontGlass(Canvas canvas, CupView view) {
    final front = _frontWallPath(view);
    final bounds = front.getBounds();
    canvas.drawPath(
      front,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(bounds.left, bounds.top),
          Offset(bounds.right, bounds.bottom),
          const [Color(0x2EFFFFFF), Color(0x14D7EEF8), Color(0x33FFFFFF)],
          const [0.0, 0.5, 1.0],
        ),
    );

    canvas.drawPath(
      front,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(bounds.left, bounds.center.dy),
          Offset(bounds.right, bounds.center.dy),
          const [Color(0x55081418), Color(0x00FFFFFF), Color(0x3A081418)],
          const [0.0, 0.5, 1.0],
        ),
    );
  }

  void _paintCondensation(Canvas canvas, CupView view) {
    canvas.save();
    canvas.clipPath(_frontWallPath(view));
    final rng = math.Random(21);
    for (var i = 0; i < 26; i++) {
      final y = 0.012 + rng.nextDouble() * 0.118;
      final half = CupGeom.outerHalfAt(y) - 0.0012;
      // Sit on the outer glass silhouette, heavier on the shaded left wall.
      final side = i < 16 ? -1.0 : 1.0;
      final x = side * (half * (0.90 + rng.nextDouble() * 0.08));
      final z = math.sqrt(math.max(0.0, half * half - x * x)) * 0.98;
      final p = view.project(x, y, z);
      final rw = view.toPx(0.0011 + rng.nextDouble() * 0.0015);
      canvas.drawOval(
        Rect.fromCenter(
          center: p.translate(rw * 0.12, rw * 0.18),
          width: rw * 1.25,
          height: rw * 1.7,
        ),
        Paint()..color = const Color(0x28081418),
      );
      canvas.drawOval(
        Rect.fromCenter(center: p, width: rw * 1.15, height: rw * 1.55),
        Paint()..color = const Color(0x66EAF6FF),
      );
      canvas.drawCircle(
        p.translate(rw * 0.22, -rw * 0.32),
        rw * 0.26,
        Paint()..color = const Color(0xDDFFFFFF),
      );
    }
    canvas.restore();
  }

  void _paintRims(Canvas canvas, CupView view) {
    final mouth = view.ellipseAt(
      CupGeom.mouthY,
      CupGeom.outerHalfAt(CupGeom.mouthY),
    );
    final outerRing = view.ringPath(
      CupGeom.mouthY,
      CupGeom.outerHalfAt(CupGeom.mouthY),
    );
    canvas.drawPath(
      outerRing,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.004)
        ..shader = ui.Gradient.linear(
          mouth.topRight,
          mouth.bottomLeft,
          const [Color(0xF5FFFFFF), Color(0x88C5D8E4)],
        ),
    );
    canvas.drawPath(
      view.ringPath(CupGeom.mouthY, CupGeom.topInnerHalf),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.0026)
        ..color = const Color(0xDDFFFFFF),
    );

    _paintFrontRing(
      canvas,
      view.ring(CupGeom.floorY, CupGeom.outerHalfAt(CupGeom.floorY)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.0034)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xBBF7FBFF),
    );

    canvas.drawArc(
      mouth.deflate(view.toPx(0.002)),
      -0.95,
      0.85,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.0042)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xF5FFFFFF),
    );

    final highlight = Path()
      ..moveTo(
        view.project(CupGeom.outerHalfAt(0.02) - 0.006, 0.02, 0.022).dx,
        view.project(CupGeom.outerHalfAt(0.02) - 0.006, 0.02, 0.022).dy,
      )
      ..lineTo(
        view.project(CupGeom.outerHalfAt(0.12) - 0.005, 0.12, 0.02).dx,
        view.project(CupGeom.outerHalfAt(0.12) - 0.005, 0.12, 0.02).dy,
      );
    canvas.drawPath(
      highlight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = view.toPx(0.0032)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xEEFFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant BobaCupPainter oldDelegate) => true;
}
