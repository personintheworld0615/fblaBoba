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

enum CraftStage { intro, drink, topping, ice, done }

enum IceLevel {
  none(cubes: 0, label: 'No Ice'),
  light(cubes: 2, label: 'Light'),
  regular(cubes: 3, label: 'Regular'),
  extra(cubes: 5, label: 'Extra');

  const IceLevel({required this.cubes, required this.label});

  final int cubes;
  final String label;
}

enum ToppingType {
  boba(id: 0, label: 'Tapioca Boba', isJelly: false),
  mangoPopping(id: 1, label: 'Mango Popping', isJelly: false),
  agarBoba(id: 2, label: 'Agar Boba', isJelly: false),
  lycheeJelly(id: 3, label: 'Lychee Jelly', isJelly: true),
  coconutJelly(id: 4, label: 'Coconut Jelly', isJelly: true);

  const ToppingType({
    required this.id,
    required this.label,
    required this.isJelly,
  });

  final int id;
  final String label;
  final bool isJelly;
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
