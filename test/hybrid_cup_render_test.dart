import 'dart:io';
import 'dart:ui' as ui;

import 'package:fbla/fluid/drinks.dart';
import 'package:fbla/hybrid/physics_cup.dart';
import 'package:fbla/cup/geom.dart';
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

      // Render each new topping type in a complementary drink
      cup.setTopping(ToppingType.mangoPopping);
      drink = drinks[5]; // Milk Tea
      cup.setDrink(drink);
      for (var i = 0; i < 8; i++) {
        cup.step(1 / 60);
      }
      await save('mango_popping');

      cup.setTopping(ToppingType.agarBoba);
      drink = drinks[1]; // Taro
      cup.setDrink(drink);
      for (var i = 0; i < 8; i++) {
        cup.step(1 / 60);
      }
      await save('agar_boba');

      cup.setTopping(ToppingType.lycheeJelly);
      drink = drinks[3]; // Strawberry
      cup.setDrink(drink);
      for (var i = 0; i < 8; i++) {
        cup.step(1 / 60);
      }
      await save('lychee_jelly');

      cup.setTopping(ToppingType.coconutJelly);
      drink = drinks[4]; // Matcha
      cup.setDrink(drink);
      for (var i = 0; i < 8; i++) {
        cup.step(1 / 60);
      }
      await save('coconut_jelly');

      // Render diegetic pitcher preview (empty cup + tea gleaming inside pitcher)
      cup.startSimulation();
      drink = drinks[4]; // Matcha
      cup.setDrink(drink);
      cup.step(1 / 60);
      await save('pitcher_preview');

      // Render mid-pour with the 3D barista pitcher + falling stream
      drink = drinks[2]; // Thai tea
      cup.setDrink(drink);
      cup.startDrinkPour();
      for (var i = 0; i < 62; i++) {
        cup.step(1 / 60);
      }
      await save('drink_pourer');

      // Finish pour and render diegetic scoop preview (clean tea + toppings in ladle)
      for (var i = 0; i < 95; i++) {
        cup.step(1 / 60);
      }
      cup.goToToppings();
      cup.setTopping(ToppingType.mangoPopping);
      cup.step(1 / 60);
      await save('scoop_preview');

      // Render Extra Ice (5 cubes)
      cup.goToIce();
      cup.setIceLevel(IceLevel.extra);
      for (var i = 0; i < 30; i++) {
        cup.step(1 / 60);
      }
      await save('extra_ice');

      shader.dispose();
      assets.dispose();
    });
  });
}
