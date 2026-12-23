/// Inner cup volume, in meters, matching the exported boba cup GLB.
class CupSpace {
  static const double floorY = 0.004;
  static const double rimY = 0.145;
  static const double lidY = 0.141;
  static const double bottomInnerRadius = 0.0288;
  static const double topInnerRadius = 0.0424;
  static const double fillHeight = 0.122;
  static const double pearlRadius = 0.0056;
  static const double particleRadius = 0.0044;
  static const double gravity = 9.81;

  static double innerRadiusAt(double y) {
    final t = ((y - 0.0) / rimY).clamp(0.0, 1.0);
    return bottomInnerRadius + (topInnerRadius - bottomInnerRadius) * t;
  }
}
