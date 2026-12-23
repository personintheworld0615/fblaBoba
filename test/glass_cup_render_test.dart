import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fbla/two_d/glass_cup.dart';
import 'package:fbla/two_d/pearl_sim.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the cup offscreen in both desktop landscape and mobile portrait.
/// Set CUP_FRAMES to a folder to also save PNGs:
///   CUP_FRAMES=/tmp/frames flutter test test/glass_cup_render_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ByteData> render(
    String name, {
    PearlSim? sim,
    double teaFill = 0.73,
    double lift = 0,
    MilkTea drink = MilkTea.brownSugar,
    Size canvasSize = const Size(1280, 720),
  }) async {
    final folder = Platform.environment['CUP_FRAMES'];
    final assets = await CupAssets.load();
    final straw = Straw()..lift = lift;
    if (sim != null) straw.restOn(sim.pearls);
    final recorder = ui.PictureRecorder();
    GlassCupPainter(
      assets: assets,
      shader: assets.program.fragmentShader(),
      sim: sim,
      teaFill: teaFill,
      drink: drink,
      straw: straw,
      pixelRatio: 1.5,
    ).paint(Canvas(recorder), canvasSize);
    final image = await recorder.endRecording().toImage(
          canvasSize.width.toInt(),
          canvasSize.height.toInt(),
        );
    if (folder != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
    final bytes = (await image.toByteData())!;
    assets.dispose();
    return bytes;
  }

  PearlSim pour(BobaAmount amount, double seconds) {
    final sim = PearlSim(buildPour(amount: amount, seed: 42), teaFill: 0.72);
    final frames = (seconds * 60).round();
    for (var i = 0; i < frames; i++) {
      sim.teaFill = (0.72 + sim.pouredCount * 0.0034).clamp(0.72, 0.84);
      sim.step(1 / 60);
    }
    return sim;
  }

  testWidgets('traces the cup, 3D scoop, and drinks in landscape and portrait', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final empty = await render('empty');
      final scoopArrive = await render(
        'scoop_arrive',
        sim: pour(BobaAmount.some, 0.42),
        lift: 1,
      );
      final scoopPour = await render(
        'scoop_pour',
        sim: pour(BobaAmount.some, 0.84),
        lift: 1,
      );
      final settled = await render('settled', sim: pour(BobaAmount.some, 5.0));
      await render('lots', sim: pour(BobaAmount.lots, 5.0));
      for (final drink in MilkTea.values) {
        await render(
          'drink_${drink.name}',
          sim: pour(BobaAmount.some, 5.0),
          drink: drink,
        );
        await render(
          'mobile_${drink.name}',
          sim: pour(BobaAmount.some, 5.0),
          drink: drink,
          canvasSize: const Size(540, 960),
        );
      }
      await render(
        'mobile_scoop_pour',
        sim: pour(BobaAmount.some, 0.84),
        lift: 1,
        canvasSize: const Size(540, 960),
      );

      // Bottom of the drink, where the pearl mound settles, turns darker than empty milk tea.
      int brightness(ByteData data) {
        final offset = (505 * 1280 + 640) * 4;
        return data.getUint8(offset) + data.getUint8(offset + 1);
      }

      expect(brightness(settled), lessThan(brightness(empty)));
      expect(scoopArrive.lengthInBytes, 1280 * 720 * 4);
      expect(scoopPour.lengthInBytes, 1280 * 720 * 4);
    });
  });
}
