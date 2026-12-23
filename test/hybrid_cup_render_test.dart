import 'dart:io';
import 'dart:ui' as ui;

import 'package:fbla/fluid/drinks.dart';
import 'package:fbla/hybrid/physics_cup.dart';
import 'package:fbla/cup/glass_cup.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('draws the physics cup with the sharp glass look', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final assets = await CupAssets.load();
      final shader = assets.program.fragmentShader();
      final cup = PhysicsCup();
      final straw = Straw();

      var drink = drinks.first;
      Future<void> save(String name) async {
        straw.lift = cup.strawLift;
        if (!cup.scooping) straw.restOnDrawn(cup.strawPearls());
        const size = Size(1280, 720);
        final recorder = ui.PictureRecorder();
        GlassCupPainter(
          assets: assets,
          shader: shader,
          shot: cup.shot(),
          drink: PhysicsCup.lookFor(drink),
          straw: straw,
          pixelRatio: 1.5,
          cupYaw: cup.cupYaw,
        ).paint(Canvas(recorder), size);
        final image = await recorder.endRecording().toImage(1280, 720);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final folder = Platform.environment['CUP_FRAMES'] ?? '/tmp/hybrid_cup';
        Directory(folder).createSync(recursive: true);
        File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      }

      for (var i = 0; i < 30; i++) {
        cup.step(1 / 60);
      }
      await save('rest');

      cup.startPour();
      for (var i = 0; i < 28; i++) {
        cup.step(1 / 60);
      }
      await save('scoop');

      for (var i = 0; i < 18; i++) {
        cup.step(1 / 60);
      }
      await save('pour');

      for (var i = 0; i < 28; i++) {
        cup.step(1 / 60);
      }
      await save('sprinkle');

      for (var i = 0; i < 90; i++) {
        cup.step(1 / 60);
      }
      await save('settled');
      drink = drinks[1];
      cup.setDrink(drink);
      await save('taro');

      shader.dispose();
      assets.dispose();
    });
  });
}
