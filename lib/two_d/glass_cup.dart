import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'pearl_sim.dart';

/// Camera parameters matching `tool/two_d/render_counter.py`.
/// Automatically selects the 9:16 mobile portrait camera on portrait screens
/// and the 16:9 landscape camera on wide screens so refraction aligns 1:1.
class CounterCamera {
  const CounterCamera._({
    required this.pitch,
    required this.distance,
    required this.verticalFov,
    required this.targetHeight,
    required this.plateAspect,
    required this.isPortrait,
  });

  static const double wallDistance = 0.56;
  static const double foot = 0.008;
  static const double _rimHeight = CupGeom.floorY + foot;

  static const CounterCamera landscape = CounterCamera._(
    pitch: 15.0 * math.pi / 180.0,
    distance: 0.66,
    verticalFov: 28.0 * math.pi / 180.0,
    targetHeight: 0.068,
    plateAspect: 16.0 / 9.0,
    isPortrait: false,
  );

  static const CounterCamera portrait = CounterCamera._(
    pitch: 14.5 * math.pi / 180.0,
    distance: 0.64,
    verticalFov: 37.0 * math.pi / 180.0,
    targetHeight: 0.042,
    plateAspect: 9.0 / 16.0,
    isPortrait: true,
  );

  static CounterCamera forSize(Size size) {
    return size.height > size.width * 1.05 ? portrait : landscape;
  }

  final double pitch;
  final double distance;
  final double verticalFov;
  final double targetHeight;
  final double plateAspect;
  final bool isPortrait;

  double get y => _rimHeight - targetHeight - distance * math.sin(pitch);
  double get z => distance * math.cos(pitch);
  double get tanHalfFov => math.tan(verticalFov / 2.0);

  /// Where the backdrop plate lands when covering [size], like BoxFit.cover.
  Rect plateRect(Size size) {
    final height = math.max(size.height, size.width / plateAspect);
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: height * plateAspect,
      height: height,
    );
  }

  Offset project(Rect plate, double px, double py, double pz) {
    final dy = py - y;
    final dz = pz - z;
    final depth = dy * math.sin(pitch) - dz * math.cos(pitch);
    final up = -dy * math.cos(pitch) - dz * math.sin(pitch);
    final span = depth * 2.0 * tanHalfFov;
    return Offset(
      plate.left + plate.width * (0.5 + px / (span * plateAspect)),
      plate.top + plate.height * (0.5 - up / span),
    );
  }
}

/// Three-phase creamy milk tea recipes in linear light:
/// [milk] top creamy phase -> [mid] body / caramel halo -> [syrup] deep base.
enum MilkTea {
  brownSugar(
    label: 'Brown Sugar',
    subtitle: 'Caramelized tiger stripes & fresh whole milk',
    milk: [0.90, 0.83, 0.72],
    mid: [0.56, 0.23, 0.050],
    syrup: [0.16, 0.048, 0.012],
    absorb: [16.0, 35.0, 68.0],
    cloud: 132.0,
    streaks: 1.0,
    streakReach: 0.095,
    blendFrom: 0.34,
    blendTo: 0.98,
    swirl: 0.44,
    style: 0.0,
  ),
  thai(
    label: 'Thai Tea',
    subtitle: 'Spiced Ceylon brew with sweet condensed milk swirl',
    milk: [0.88, 0.43, 0.125],
    mid: [0.74, 0.24, 0.042],
    syrup: [0.46, 0.11, 0.016],
    absorb: [14.0, 48.0, 112.0],
    cloud: 136.0,
    streaks: 0.92,
    streakReach: 0.075,
    blendFrom: 0.05,
    blendTo: 0.92,
    swirl: 0.38,
    style: 1.0,
  ),
  taro(
    label: 'Taro Milk',
    subtitle: 'Velvety ube-taro purée & sweet lavender cream',
    milk: [0.80, 0.70, 0.89],
    mid: [0.54, 0.38, 0.72],
    syrup: [0.30, 0.165, 0.48],
    absorb: [38.0, 52.0, 26.0],
    cloud: 138.0,
    streaks: 0.88,
    streakReach: 0.075,
    blendFrom: 0.12,
    blendTo: 0.90,
    swirl: 0.38,
    style: 2.0,
  ),
  strawberry(
    label: 'Strawberry',
    subtitle: 'Crushed ruby berry compote & creamy blush milk',
    milk: [0.92, 0.76, 0.79],
    mid: [0.80, 0.34, 0.42],
    syrup: [0.52, 0.075, 0.14],
    absorb: [14.0, 62.0, 56.0],
    cloud: 134.0,
    streaks: 0.92,
    streakReach: 0.080,
    blendFrom: 0.20,
    blendTo: 0.92,
    swirl: 0.40,
    style: 3.0,
  ),
  matcha(
    label: 'Matcha',
    subtitle: 'Ceremonial Uji matcha layered over velvety oat milk',
    milk: [0.22, 0.48, 0.11],
    mid: [0.50, 0.66, 0.28],
    syrup: [0.90, 0.85, 0.74],
    absorb: [54.0, 24.0, 74.0],
    cloud: 142.0,
    streaks: 0.85,
    streakReach: 0.070,
    blendFrom: 0.16,
    blendTo: 0.78,
    swirl: 0.42,
    style: 4.0,
  ),
  milkTea(
    label: 'Milk Tea',
    subtitle: 'Roasted Assam black tea & silky honey cream',
    milk: [0.82, 0.60, 0.34],
    mid: [0.64, 0.38, 0.16],
    syrup: [0.38, 0.18, 0.06],
    absorb: [20.0, 42.0, 82.0],
    cloud: 134.0,
    streaks: 0.55,
    streakReach: 0.065,
    blendFrom: 0.08,
    blendTo: 0.94,
    swirl: 0.34,
    style: 5.0,
  );

  const MilkTea({
    required this.label,
    required this.subtitle,
    required this.milk,
    required this.mid,
    required this.syrup,
    required this.absorb,
    required this.cloud,
    required this.streaks,
    required this.streakReach,
    required this.blendFrom,
    required this.blendTo,
    required this.swirl,
    required this.style,
  });

  final String label;
  final String subtitle;
  final List<double> milk;
  final List<double> mid;
  final List<double> syrup;
  final List<double> absorb;
  final double cloud;
  final double streaks;
  final double streakReach;
  final double blendFrom;
  final double blendTo;
  final double swirl;
  final double style;
}

/// Compiled shader and rendered cafe plates (landscape + mobile portrait).
class CupAssets {
  CupAssets._(this.program, this.plate, this.mobilePlate, this.room);

  final ui.FragmentProgram program;
  final ui.Image plate;
  final ui.Image mobilePlate;
  final ui.Image room;

  static Future<CupAssets> load() async {
    final (program, plate, mobilePlate, room) = await (
      ui.FragmentProgram.fromAsset('shaders/glass_cup.frag'),
      _image('assets/two_d/counter_plate.jpg'),
      _imageWithFallback(
        'assets/two_d/counter_plate_mobile.jpg',
        fallback: 'assets/two_d/counter_plate.jpg',
      ),
      _image('assets/two_d/room_reflection.png'),
    ).wait;
    return CupAssets._(program, plate, mobilePlate, room);
  }

  static Future<ui.Image> _image(String key) async {
    final data = await rootBundle.load(key);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return (await codec.getNextFrame()).image;
  }

  static Future<ui.Image> _imageWithFallback(
    String key, {
    required String fallback,
  }) async {
    try {
      return await _image(key);
    } catch (_) {
      return _image(fallback);
    }
  }

  void dispose() {
    if (!identical(mobilePlate, plate)) {
      mobilePlate.dispose();
    }
    plate.dispose();
    room.dispose();
  }
}

/// One pearl ready for the ray-traced cup.
/// In-cup pearls stay in cup space. Scoop pearls stay in world space.
class DrawnPearl {
  const DrawnPearl({
    required this.x,
    required this.y,
    required this.z,
    required this.radius,
    this.squash = 1,
    this.inScoop = false,
  });

  final double x;
  final double y;
  final double z;
  final double radius;
  final double squash;
  final bool inScoop;
}

/// Live cup contents for the sharp glass drawing.
class CupShot {
  const CupShot({
    required this.pearls,
    required this.scoopUniforms,
    required this.scoopVisible,
    required this.teaTop,
    required this.swirlAngle,
    required this.stripeSeed,
    required this.ripples,
  });

  final List<DrawnPearl> pearls;
  final List<double> scoopUniforms;
  final bool scoopVisible;
  final double teaTop;
  final double swirlAngle;
  final int stripeSeed;
  final List<Ripple> ripples;
}

/// Wide boba straw leaning on the rim. Lifts out while the scoop pours pearls,
/// then glides back down to rest on the pearl mound.
class Straw {
  static const double radius = 0.0058;
  static const double _length = 0.178;
  static const double _travel = 0.21;

  // Passes inside the back-right rim and leans toward the front-left, clear of
  // the three floating ice cubes.
  static const double _rimX = 0.0295;
  static const double _rimZ = -0.0185;
  static final double _norm = math.sqrt(0.38 * 0.38 + 1 + 0.16 * 0.16);
  static final double _ax = -0.38 / _norm;
  static final double _ay = 1 / _norm;
  static final double _az = 0.16 / _norm;

  /// 0 is resting in the drink, 1 is lifted out of frame.
  double lift = 0;

  double _depth = _deepest(const []);

  void restOn(List<Pearl> pearls) => restOnDrawn([
        for (final pearl in pearls)
          if (pearl.spawned)
            DrawnPearl(
              x: pearl.x,
              y: pearl.y,
              z: pearl.z,
              radius: pearl.radius,
              squash: pearl.squash,
              inScoop: pearl.inScoop,
            ),
      ]);

  void restOnDrawn(List<DrawnPearl> pearls) => _depth = _deepest(pearls);

  static double _deepest(List<DrawnPearl> pearls) {
    const step = 0.001;
    var depth = 0.0;
    while (depth < 0.2) {
      final next = depth + step;
      final x = _rimX + _ax * next;
      final y = _ay * next;
      final z = _rimZ + _az * next;
      if (y + radius * 0.5 > CupGeom.floorY) break;
      if (math.sqrt(x * x + z * z) + radius > CupGeom.innerHalfAt(y)) break;
      final blocked = pearls.any((pearl) {
        if (pearl.inScoop) return false;
        final dx = pearl.x - x;
        final dy = pearl.y - y;
        final dz = pearl.z - z;
        final reach = pearl.radius + radius * 0.8;
        return dx * dx + dy * dy + dz * dz < reach * reach;
      });
      if (blocked) break;
      depth = next;
    }
    return depth;
  }

  List<double> uniforms({double yaw = 0.0}) {
    final tip = _depth - lift * _travel;
    final end = tip - _length;
    final c = math.cos(yaw);
    final s = math.sin(yaw);
    final bx = _rimX + _ax * tip;
    final bz = _rimZ + _az * tip;
    final tx = _rimX + _ax * end;
    final tz = _rimZ + _az * end;
    return [
      bx * c - bz * s,
      _ay * tip,
      bx * s + bz * c,
      radius,
      tx * c - tz * s,
      _ay * end,
      tx * s + tz * c,
      lift < 1 ? 1 : 0,
    ];
  }
}

class GlassCupPainter extends CustomPainter {
  GlassCupPainter({
    required this.assets,
    required this.shader,
    this.sim,
    this.shot,
    required this.teaFill,
    required this.drink,
    required this.straw,
    required this.pixelRatio,
    this.cupYaw = 0.0,
    this.idleSwirl = 0.0,
    this.idleSlosh = 0.0,
    this.idleRipples = const [],
    super.repaint,
  });

  static const int _maxPearls = 36;
  static const int _maxRipples = 8;

  final CupAssets assets;
  final ui.FragmentShader shader;
  final PearlSim? sim;
  final CupShot? shot;
  final double teaFill;
  final MilkTea drink;
  final Straw straw;
  final double pixelRatio;
  final double cupYaw;
  final double idleSwirl;
  final double idleSlosh;
  final List<Ripple> idleRipples;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final cam = CounterCamera.forSize(size);
    final plateImg = cam.isPortrait ? assets.mobilePlate : assets.plate;
    final plate = cam.plateRect(size);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawImageRect(
      plateImg,
      Offset.zero &
          Size(plateImg.width.toDouble(), plateImg.height.toDouble()),
      plate,
      Paint()..filterQuality = FilterQuality.medium,
    );

    _setUniforms(cam, plate, plateImg);
    final scoopActive = shot?.scoopVisible ?? sim?.scoop.visible ?? false;
    canvas.drawRect(
      _cupBounds(cam, plate, scoopActive: scoopActive)
          .intersect(Offset.zero & size),
      Paint()..shader = shader,
    );
    canvas.restore();
  }

  /// Bounding rect of pixels the cup, straw, or incoming boba scoop can touch.
  Rect _cupBounds(
    CounterCamera cam,
    Rect plate, {
    required bool scoopActive,
  }) {
    const reach = CupGeom.topInnerHalf + 0.010;
    final left = cam.project(plate, -reach, 0, reach).dx;
    final rightReach = scoopActive ? 0.25 : (reach + 0.016);
    final right = cam.project(plate, rightReach, -0.09, 0.02).dx;
    final bottom = cam
        .project(plate, 0, CupGeom.floorY + CounterCamera.foot, reach)
        .dy;
    return Rect.fromLTRB(left - 4, plate.top, right + 6, bottom + 4);
  }

  void _setUniforms(CounterCamera cam, Rect plate, ui.Image plateImg) {
    final sim = this.sim;
    final shot = this.shot;
    final pearls = shot != null
        ? shot.pearls
        : [
            for (final pearl in sim?.pearls ?? const <Pearl>[])
              if (pearl.spawned)
                DrawnPearl(
                  x: pearl.x,
                  y: pearl.y,
                  z: pearl.z,
                  radius: pearl.radius,
                  squash: pearl.squash,
                  inScoop: pearl.inScoop,
                ),
          ];
    final count = math.min(pearls.length, _maxPearls);
    final ripples = shot?.ripples ?? (sim != null ? sim.ripples : idleRipples);

    var index = 0;
    void put(Iterable<double> values) {
      for (final value in values) {
        shader.setFloat(index++, value);
      }
    }

    final teaSurface = shot?.teaTop ??
        (sim != null
            ? sim.teaTop
            : CupGeom.teaTopForFill(teaFill) + idleSlosh * 0.0035);
    final totalSwirl =
        cupYaw + (shot?.swirlAngle ?? sim?.swirlAngle ?? 0.0) + idleSwirl;

    put([plate.left, plate.top, plate.width, plate.height]);
    put([
      cam.y,
      cam.z,
      math.sin(cam.pitch),
      math.cos(cam.pitch),
    ]);
    put([
      cam.tanHalfFov,
      cam.plateAspect,
      CounterCamera.wallDistance,
      1.0 / pixelRatio,
    ]);
    put([
      CupGeom.topInnerHalf,
      CupGeom.bottomInnerHalf,
      CupGeom.floorY,
      CounterCamera.foot,
    ]);
    put([
      teaSurface,
      ((shot?.stripeSeed ?? sim?.plan.stripeSeed ?? 17) % 97).toDouble(),
      pixelRatio >= 1.5 ? 2.0 : 4.0,
      count.toDouble(),
    ]);
    put([...drink.milk, drink.streakReach]);
    put([...drink.syrup, drink.streaks]);
    put([...drink.mid, drink.style]);
    put([...drink.absorb, drink.cloud]);
    put([drink.blendFrom, drink.blendTo, drink.swirl, totalSwirl]);
    put(straw.uniforms(yaw: cupYaw));
    put(
      shot?.scoopUniforms ??
          (sim != null
              ? sim.scoop.uniforms()
              : const [0, -0.1, 0, 0.0285, 1, 0, 0, 0.0301, 0, -1, 0, 0]),
    );

    for (var i = 0; i < _maxRipples; i++) {
      final at = ripples.length - 1 - i;
      put(
        at < 0
            ? const [0, 0, 0, 0]
            : [
                ripples[at].x * math.cos(cupYaw) -
                    ripples[at].z * math.sin(cupYaw),
                ripples[at].x * math.sin(cupYaw) +
                    ripples[at].z * math.cos(cupYaw),
                ripples[at].age,
                ripples[at].strength,
              ],
      );
    }

    final useScoop = shot != null || (sim?.plan.useScoop ?? true);
    final cosY = math.cos(cupYaw);
    final sinY = math.sin(cupYaw);
    for (var i = 0; i < _maxPearls; i++) {
      if (i >= count) {
        put(const [0, 0, 0, 0]);
        continue;
      }
      final pearl = pearls[i];
      final grown = useScoop
          ? 1.0
          : ((pearl.y - CupGeom.spawnY) / 0.006 + 0.15).clamp(0.0, 1.0);
      final microns = (pearl.radius * grown * 1e6).floorToDouble();
      // Rotate in-cup pearls with the 3D cup spin; keep pearls riding inside the
      // scoop locked to the world-space ladle!
      final px = pearl.inScoop
          ? pearl.x
          : (pearl.x * cosY - pearl.z * sinY);
      final pz = pearl.inScoop
          ? pearl.z
          : (pearl.x * sinY + pearl.z * cosY);
      put([
        px,
        pearl.y,
        pz,
        microns + pearl.squash.clamp(0.7, 1.2) / 2.0,
      ]);
    }

    shader.setImageSampler(0, plateImg, filterQuality: FilterQuality.low);
    shader.setImageSampler(1, assets.room, filterQuality: FilterQuality.low);
  }

  @override
  bool shouldRepaint(GlassCupPainter old) => true;
}
