import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Daylight boba-shop counter in one-point perspective.
/// The cup sits on the wood plane; the wall stays quiet behind it.
class ShopBackground {
  static void paint(Canvas canvas, Size size) {
    final horizon = size.height * 0.455;
    final vanish = Offset(size.width * 0.52, horizon);

    _paintWall(canvas, size, horizon);
    _paintShelves(canvas, size, horizon);
    _paintDaylight(canvas, size);
    _paintCounter(canvas, size, horizon, vanish);
    _paintCounterLip(canvas, size);
    _paintVignette(canvas, size);
  }

  static void _paintWall(Canvas canvas, Size size, double horizon) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width, 0),
          Offset(0, horizon),
          const [Color(0xFFFFF6EA), Color(0xFFF0DCC4), Color(0xFFE2C8A8)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Soft plaster variation so the wall is not a flat fill.
    final rng = math.Random(4);
    for (var i = 0; i < 18; i++) {
      final c = Offset(
        rng.nextDouble() * size.width,
        rng.nextDouble() * horizon,
      );
      canvas.drawCircle(
        c,
        40 + rng.nextDouble() * 90,
        Paint()
          ..color = Color.fromRGBO(255, 248, 236, 0.05 + rng.nextDouble() * 0.06)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
      );
    }

    canvas.drawRect(
      Rect.fromLTWH(0, horizon - 18, size.width, 36),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, horizon - 18),
          Offset(0, horizon + 18),
          const [Color(0x00000000), Color(0x332C2118), Color(0x00000000)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  static void _paintShelves(Canvas canvas, Size size, double horizon) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, horizon + 4));

    void shelf(double y, double inset) {
      final left = size.width * inset;
      final right = size.width * (1 - inset * 0.7);
      canvas.drawRRect(
        RRect.fromLTRBR(left, y, right, y + 10, const Radius.circular(2)),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(left, y),
            Offset(left, y + 10),
            const [Color(0xFFC99562), Color(0xFF8A5A32)],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6),
      );
      canvas.drawRect(
        Rect.fromLTWH(left, y + 10, right - left, 8),
        Paint()
          ..color = const Color(0x332C2118)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    void cup(Offset base, double h, Color body) {
      final w = h * 0.62;
      final path = Path()
        ..moveTo(base.dx - w * 0.42, base.dy - h)
        ..lineTo(base.dx - w * 0.50, base.dy)
        ..lineTo(base.dx + w * 0.50, base.dy)
        ..lineTo(base.dx + w * 0.42, base.dy - h)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = body
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(base.dx, base.dy - h),
          width: w * 0.86,
          height: h * 0.16,
        ),
        Paint()..color = Color.lerp(body, const Color(0xFFFFFFFF), 0.35)!,
      );
    }

    shelf(size.height * 0.16, 0.06);
    cup(Offset(size.width * 0.12, size.height * 0.16), 34, const Color(0xCCE8D2B0));
    cup(Offset(size.width * 0.18, size.height * 0.16), 28, const Color(0xCCC9843A));
    cup(Offset(size.width * 0.24, size.height * 0.16), 32, const Color(0xCCF3E6D4));

    shelf(size.height * 0.27, 0.70);
    cup(Offset(size.width * 0.78, size.height * 0.27), 30, const Color(0xCCC9843A));
    cup(Offset(size.width * 0.85, size.height * 0.27), 36, const Color(0xCCE8D2B0));
    cup(Offset(size.width * 0.91, size.height * 0.27), 26, const Color(0xFF8A5A32));

    // Soft hanging lights, out of focus.
    for (final x in [0.34, 0.50, 0.66]) {
      final c = Offset(size.width * x, size.height * 0.08);
      canvas.drawCircle(
        c,
        16,
        Paint()
          ..color = const Color(0x66FFF4D8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
      canvas.drawCircle(c, 4.5, Paint()..color = const Color(0xCCFFF8EE));
    }

    canvas.restore();
  }

  static void _paintDaylight(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.88, size.height * 0.02),
          size.width * 0.78,
          const [Color(0x66FFFDF8), Color(0x00FFFDF8)],
        ),
    );
  }

  static void _paintCounter(
    Canvas canvas,
    Size size,
    double horizon,
    Offset vanish,
  ) {
    final nearY = size.height;
    final farY = horizon;
    final plane = Path()
      ..moveTo(0, nearY)
      ..lineTo(size.width, nearY)
      ..lineTo(size.width * 0.92, farY)
      ..lineTo(size.width * 0.08, farY)
      ..close();

    canvas.drawPath(
      plane,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.8, farY),
          Offset(size.width * 0.2, nearY),
          const [Color(0xFFD7A56E), Color(0xFFC4894E), Color(0xFF8A5A32)],
          const [0.0, 0.45, 1.0],
        ),
    );

    canvas.save();
    canvas.clipPath(plane);

    // Perspective planks running toward the vanishing point.
    final plankPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x338A5A32);
    for (var i = -8; i <= 10; i++) {
      final nearX = size.width * (0.5 + i * 0.09);
      canvas.drawLine(Offset(nearX, nearY), vanish, plankPaint);
    }

    // Cross grain that compresses toward the horizon.
    final rng = math.Random(9);
    for (var i = 0; i < 16; i++) {
      final t = (i + 0.35) / 16;
      final y = ui.lerpDouble(farY + 8, nearY - 6, t * t)!;
      final spread = ui.lerpDouble(size.width * 0.18, size.width * 0.52, t)!;
      canvas.drawLine(
        Offset(vanish.dx - spread, y),
        Offset(vanish.dx + spread, y + rng.nextDouble() * 2),
        Paint()
          ..strokeWidth = 0.8 + t * 1.1
          ..color = Color.fromRGBO(92, 58, 32, 0.10 + t * 0.08),
      );
    }

    // Fine wood streaks.
    for (var i = 0; i < 40; i++) {
      final t = rng.nextDouble();
      final y = ui.lerpDouble(farY + 4, nearY, t)!;
      final x = rng.nextDouble() * size.width;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + 18 + rng.nextDouble() * 40, y + 1),
        Paint()
          ..strokeWidth = 0.7
          ..color = Color.fromRGBO(255, 232, 196, 0.08 + rng.nextDouble() * 0.08),
      );
    }

    // Daylight sheen across the wood from the top right.
    canvas.drawRect(
      Rect.fromLTWH(0, farY, size.width, nearY - farY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width, farY),
          Offset(size.width * 0.2, nearY),
          const [Color(0x33FFF6E4), Color(0x00FFFFFF), Color(0x22000000)],
          const [0.0, 0.45, 1.0],
        ),
    );
    canvas.restore();
  }

  static void _paintCounterLip(Canvas canvas, Size size) {
    final lipTop = size.height * 0.93;
    canvas.drawRect(
      Rect.fromLTWH(0, lipTop, size.width, size.height - lipTop),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, lipTop),
          Offset(0, size.height),
          const [Color(0xFF7A4E2C), Color(0xFF5C3A20)],
        ),
    );
    canvas.drawLine(
      Offset(0, lipTop),
      Offset(size.width, lipTop),
      Paint()
        ..strokeWidth = 2
        ..color = const Color(0x66FFE2B8),
    );
  }

  static void _paintVignette(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.42),
          size.height * 0.78,
          const [Color(0x00000000), Color(0x221C120C)],
        ),
    );
  }
}
