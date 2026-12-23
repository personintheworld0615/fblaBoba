import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';

/// Generates seamless 256x256 RGBA8888 procedural textures for the 3D liquid.
///
/// IMPORTANT: `Texture2D.fromPixels` creates an `r8g8b8a8UNorm` (LINEAR) GPU
/// texture in Flutter GPU, so sRGB palette values MUST be gamma-decoded
/// (`pow(c, 2.2)`) before packing into 0..255 bytes; otherwise midtones and
/// creamy milk blow out 4x brighter than PBR scene lighting expects!
class DrinkTextures {
  DrinkTextures._();

  static const int size = 256;

  static int _toLinearByte(double srgb) {
    final lin = math.pow(srgb.clamp(0.0, 1.0), 2.2).toDouble();
    return (lin.clamp(0.0, 1.0) * 255.0).round();
  }

  static Texture2D build(String drinkId, {int seed = 17}) {
    final pixels = Uint8List(size * size * 4);
    for (var py = 0; py < size; py++) {
      // Row 0 is v = 0.0 (top surface of liquid, h = 0.0);
      // Row size-1 is v = 1.0 (bottom cup floor, h = 1.0).
      final h = py / (size - 1);
      for (var px = 0; px < size; px++) {
        final u = px / size;
        final ang = u * math.pi * 2.0;
        final cx = math.cos(ang);
        final cz = math.sin(ang);

        final (r, g, b) = _sampleSrgb(drinkId, cx, cz, h, seed.toDouble());
        final off = (py * size + px) * 4;
        pixels[off] = _toLinearByte(r);
        pixels[off + 1] = _toLinearByte(g);
        pixels[off + 2] = _toLinearByte(b);
        pixels[off + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      pixels,
      size,
      size,
      content: TextureContent.color,
    );
  }

  /// Generates a subtle 256x256 tangent-space normal map for cold condensation
  /// micro-beads on the lower 75% of the glass cup (no floating white dots!).
  static Texture2D buildCondensationNormalMap() {
    final pixels = Uint8List(size * size * 4);
    final rng = math.Random(77);
    final beads = <(double, double, double)>[];
    for (var i = 0; i < 160; i++) {
      beads.add((
        rng.nextDouble(),
        0.22 + rng.nextDouble() * 0.74,
        0.008 + rng.nextDouble() * 0.013,
      ));
    }

    for (var py = 0; py < size; py++) {
      final v = py / (size - 1);
      for (var px = 0; px < size; px++) {
        final u = px / size;
        var nx = 0.0;
        var ny = 0.0;
        for (final (bu, bv, br) in beads) {
          var du = u - bu;
          if (du > 0.5) du -= 1.0;
          if (du < -0.5) du += 1.0;
          final dv = (v - bv) * 0.85;
          final d2 = du * du + dv * dv;
          if (d2 < br * br) {
            final d = math.sqrt(d2) / br;
            final strength = (1.0 - d * d) * 0.55;
            nx += (du / br) * strength;
            ny += (dv / br) * strength;
          }
        }
        final inv = 1.0 / math.sqrt(nx * nx + ny * ny + 1.0);
        final off = (py * size + px) * 4;
        pixels[off] = ((nx * inv * 0.5 + 0.5).clamp(0.0, 1.0) * 255).round();
        pixels[off + 1] =
            ((ny * inv * 0.5 + 0.5).clamp(0.0, 1.0) * 255).round();
        pixels[off + 2] = ((inv * 0.5 + 0.5).clamp(0.0, 1.0) * 255).round();
        pixels[off + 3] = 255;
      }
    }
    return Texture2D.fromPixels(
      pixels,
      size,
      size,
      content: TextureContent.data,
    );
  }

  static (double, double, double) _sampleSrgb(
    String id,
    double cx,
    double cz,
    double h,
    double seed,
  ) {
    final warp =
        _fbm(cx * 2.4 + seed * 0.13, cz * 2.4, h * 3.2 + seed * 0.07) - 0.5;
    final swirl = _fbm(
      cx * 3.8 + warp * 1.35,
      cz * 3.8 - warp * 1.15,
      h * 4.4 + seed * 0.19,
    );
    final fine = _noise(
      cx * 8.2 + warp * 0.7,
      cz * 8.2,
      h * 7.0 + seed * 0.31,
    );

    switch (id) {
      case 'brown-sugar':
        // Warm velvety ivory milk on top + rich golden-amber & caramelized
        // dark-molasses tiger stripes surging up from the bottom!
        const milk = (0.95, 0.90, 0.81);
        const caramel = (0.72, 0.40, 0.14);
        const molasses = (0.30, 0.12, 0.035);

        final wave =
            0.5 + 0.5 * math.sin(h * 22.0 + warp * 6.2 + fine * 2.6);
        final cols = _smoothstep(0.28, 0.68, swirl);
        final topFade = _smoothstep(0.10, 0.34 + 0.18 * fine, h);
        final tiger =
            (wave * 0.54 + swirl * 0.46) * cols * topFade +
            _smoothstep(0.68, 0.98, h) * swirl * 0.38;

        final halo = _smoothstep(0.28, 0.52, tiger);
        final core = _smoothstep(0.54, 0.78, tiger);

        final grad = _smoothstep(0.45, 0.98, h + warp * 0.20);
        var c = _mix3(milk, caramel, grad * 0.72);
        c = _mix3(c, caramel, halo * 0.74);
        c = _mix3(c, molasses, core * 0.82);
        return c;

      case 'thai':
        // Saturated spiced Thai iced tea orange + condensed-milk top swirls
        const cream = (0.94, 0.84, 0.69);
        const thaiMid = (0.85, 0.42, 0.12);
        const thaiDeep = (0.58, 0.20, 0.04);

        final grad = _smoothstep(0.06, 0.92, h + warp * 0.20);
        var c = _mix3(thaiMid, thaiDeep, grad);
        final topEnv = 1.0 - _smoothstep(0.04, 0.44, h + warp * 0.22);
        final ribbon = _smoothstep(0.34, 0.66, swirl) * topEnv;
        c = _mix3(c, cream, ribbon * 0.82);
        return c;

      case 'taro':
        // Velvety lavender milk + rich ube-taro puree clouds below
        const milkLav = (0.85, 0.78, 0.92);
        const taroMid = (0.64, 0.49, 0.80);
        const taroDeep = (0.40, 0.24, 0.58);

        final grad = _smoothstep(0.10, 0.90, h + warp * 0.24);
        var c = _mix3(milkLav, taroMid, grad);
        final smear =
            _smoothstep(0.32, 0.64, swirl) *
            _smoothstep(0.16, 0.66, h + warp * 0.20);
        c = _mix3(c, taroDeep, smear * 0.85);
        return c;

      case 'strawberry':
        const milkPink = (0.93, 0.80, 0.83);
        const berryMid = (0.84, 0.44, 0.52);
        const berryDeep = (0.60, 0.15, 0.24);

        final grad = _smoothstep(0.16, 0.94, h + warp * 0.24);
        var c = _mix3(milkPink, berryMid, grad);
        final compote =
            _smoothstep(0.34, 0.66, swirl) *
            _smoothstep(0.28, 0.80, h + warp * 0.18);
        c = _mix3(c, berryDeep, compote * 0.86);
        return c;

      case 'matcha':
        const matchaTop = (0.34, 0.54, 0.20);
        const matchaMid = (0.55, 0.70, 0.39);
        const oatMilk = (0.90, 0.86, 0.77);

        final t = _smoothstep(0.16, 0.74, h + warp * 0.26);
        var c = t < 0.45
            ? _mix3(matchaTop, matchaMid, t / 0.45)
            : _mix3(matchaMid, oatMilk, (t - 0.45) / 0.55);
        final wisp =
            _smoothstep(0.36, 0.66, swirl) * (1.0 - _smoothstep(0.35, 0.80, h));
        c = _mix3(c, matchaTop, wisp * 0.48);
        return c;

      default: // milk-tea
        const teaTop = (0.83, 0.67, 0.47);
        const teaMid = (0.69, 0.48, 0.27);
        const teaDeep = (0.44, 0.26, 0.12);

        final grad = _smoothstep(0.06, 0.94, h + warp * 0.22);
        return grad < 0.55
            ? _mix3(teaTop, teaMid, grad / 0.55)
            : _mix3(teaMid, teaDeep, (grad - 0.55) / 0.45);
    }
  }

  static (double, double, double) _mix3(
    (double, double, double) a,
    (double, double, double) b,
    double t,
  ) {
    final k = t.clamp(0.0, 1.0);
    return (
      a.$1 + (b.$1 - a.$1) * k,
      a.$2 + (b.$2 - a.$2) * k,
      a.$3 + (b.$3 - a.$3) * k,
    );
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _hash(int x, int y, int z) {
    var n = x * 374761393 + y * 668265263 + z * 2147483647;
    n = (n ^ (n >> 13)) * 1274126177;
    return ((n ^ (n >> 16)) & 0x7fffffff) / 0x7fffffff;
  }

  static double _noise(double x, double y, double z) {
    final ix = x.floor(), iy = y.floor(), iz = z.floor();
    final fx = x - ix, fy = y - iy, fz = z - iz;
    final ux = fx * fx * (3 - 2 * fx);
    final uy = fy * fy * (3 - 2 * fy);
    final uz = fz * fz * (3 - 2 * fz);
    double lerp(double a, double b, double t) => a + (b - a) * t;

    final c000 = _hash(ix, iy, iz);
    final c100 = _hash(ix + 1, iy, iz);
    final c010 = _hash(ix, iy + 1, iz);
    final c110 = _hash(ix + 1, iy + 1, iz);
    final c001 = _hash(ix, iy, iz + 1);
    final c101 = _hash(ix + 1, iy, iz + 1);
    final c011 = _hash(ix, iy + 1, iz + 1);
    final c111 = _hash(ix + 1, iy + 1, iz + 1);

    final x00 = lerp(c000, c100, ux);
    final x10 = lerp(c010, c110, ux);
    final x01 = lerp(c001, c101, ux);
    final x11 = lerp(c011, c111, ux);
    return lerp(lerp(x00, x10, uy), lerp(x01, x11, uy), uz);
  }

  static double _fbm(double x, double y, double z) {
    return _noise(x, y, z) * 0.56 +
        _noise(x * 2.1 + 7.3, y * 2.1 + 3.1, z * 2.1 + 5.7) * 0.30 +
        _noise(x * 4.3 + 1.9, y * 4.3 + 8.4, z * 4.3 + 2.3) * 0.14;
  }
}
