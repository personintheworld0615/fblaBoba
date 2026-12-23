import 'package:fbla/fluid/pbf_fluid.dart';

/// Prints solver time per 60 Hz frame. Run: dart run tool/fluid_bench.dart
void main() {
  final fluid = PbfFluid();
  for (var i = 0; i < 60; i++) {
    fluid.step(1 / 60);
  }
  final watch = Stopwatch()..start();
  for (var i = 0; i < 300; i++) {
    fluid.step(1 / 60);
  }
  final ms = watch.elapsedMicroseconds / 300 / 1000;
  final ys = [...fluid.py]..sort();
  print('${ms.toStringAsFixed(2)} ms/frame, '
      'surface p90 ${ys[(ys.length * 0.9).floor()].toStringAsFixed(4)}, '
      'inside ${fluid.particlesInsideCup()}');
}
