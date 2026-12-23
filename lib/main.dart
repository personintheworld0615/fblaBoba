import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'cup/geom.dart';
import 'cup/glass_cup.dart';
import 'fluid/drinks.dart';
import 'hybrid/physics_cup.dart';

const _cream = Color(0xFFFFF9F0);
const _creamCard = Color(0xF2FFF8EE);
const _creamDeep = Color(0xFFEDE0CC);
const _ink = Color(0xFF281D15);
const _inkSoft = Color(0xFF6B5746);
const _woodDark = Color(0xFF4A2C17);
const _teaAmber = Color(0xFFD4883A);

void main() {
  runApp(const BobaCupApp());
}

class BobaCupApp extends StatelessWidget {
  const BobaCupApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Boba Bar',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFC9843A),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFD9BC96),
        useMaterial3: true,
        fontFamily: 'Nunito Sans',
      ),
      home: const BobaCupPage(),
    );
  }
}

class BobaCupPage extends StatefulWidget {
  const BobaCupPage({super.key});

  @override
  State<BobaCupPage> createState() => _BobaCupPageState();
}

class _BobaCupPageState extends State<BobaCupPage>
    with SingleTickerProviderStateMixin {
  final cup = PhysicsCup();
  final straw = Straw();
  final _frame = ValueNotifier(0);

  CupAssets? _assets;
  ui.FragmentShader? _shader;
  Object? _loadError;
  int drinkIndex = 0;
  bool _draggingFill = false;

  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastElapsed = Duration.zero;

  BobaDrink get drink => drinks[drinkIndex];

  @override
  void initState() {
    super.initState();
    _load();
    _ticker.start();
  }

  Future<void> _load() async {
    try {
      final assets = await CupAssets.load();
      if (!mounted) {
        assets.dispose();
        return;
      }
      setState(() {
        _assets = assets;
        _shader = assets.program.fragmentShader();
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _shader?.dispose();
    _assets?.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt =
        (_lastElapsed == Duration.zero
                ? 1 / 60
                : (elapsed - _lastElapsed).inMicroseconds / 1e6)
            .clamp(0.0, 1 / 24);
    _lastElapsed = elapsed;
    final wasBusy = cup.busy;
    cup.step(dt);
    straw.lift = cup.strawLift;
    if (!cup.busy && straw.lift < 0.02) {
      straw.restOnDrawn(cup.strawPearls());
    }
    _frame.value++;
    if (wasBusy != cup.busy && mounted) setState(() {});
  }

  void _startSimulation() {
    HapticFeedback.mediumImpact();
    setState(() {
      cup.startSimulation();
    });
  }

  void _selectDrink(int index) {
    if (cup.busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      drinkIndex = index;
      cup.setDrink(drinks[index]);
    });
  }

  void _pourDrink() {
    if (cup.busy) return;
    HapticFeedback.mediumImpact();
    setState(() {
      cup.startDrinkPour();
    });
  }

  void _selectTopping(ToppingType topping) {
    if (cup.busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      cup.setTopping(topping);
    });
  }

  void _onFillDragUpdate(double value) {
    if (cup.busy) return;
    setState(() {
      _draggingFill = true;
      cup.toppingScooped = false;
      cup.previewToppings(value);
    });
  }

  void _onFillDragEnd(double value) {
    if (cup.busy) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _draggingFill = false;
      cup.scoopToFill(value);
    });
  }

  void _selectIce(IceLevel level) {
    if (cup.busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      cup.setIceLevel(level);
    });
  }

  void _onDragSpin(DragUpdateDetails details) {
    cup.spin(details.primaryDelta ?? 0.0);
  }

  String _headerSubtitle(bool ready) {
    if (_loadError != null) return 'The cup could not load.';
    if (!ready) return 'Brewing drink…';
    return switch (cup.stage) {
      CraftStage.intro => 'Interactive 3D boba bar • Tap Start to craft',
      CraftStage.drink =>
        cup.pouringDrink
            ? 'Pouring ${drink.name.toLowerCase()}…'
            : (cup.drinkPoured
                  ? 'Drink poured! Switch to preview or continue'
                  : 'Step 1 of 3 • Pick a drink & pour'),
      CraftStage.topping =>
        cup.scooping
            ? 'Scooping ${cup.topping.label.toLowerCase()}…'
            : 'Step 2 of 3 • Slide from bottom & release to fill',
      CraftStage.ice => 'Step 3 of 3 • Choose your ice level',
      CraftStage.done =>
        '${cup.topping.label} • ${cup.iceLevel.label} • Drag cup to spin',
    };
  }

  @override
  Widget build(BuildContext context) {
    final assets = _assets;
    final shader = _shader;
    final ready = assets != null && shader != null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: ready ? _onDragSpin : null,
              child: ready
                  ? ValueListenableBuilder<int>(
                      valueListenable: _frame,
                      builder: (context, _, _) {
                        return CustomPaint(
                          size: Size.infinite,
                          painter: GlassCupPainter(
                            assets: assets,
                            shader: shader,
                            shot: cup.shot(),
                            drink: PhysicsCup.lookFor(drink),
                            straw: straw,
                            pixelRatio: MediaQuery.devicePixelRatioOf(context),
                            cupYaw: cup.cupYaw,
                            repaint: _frame,
                          ),
                        );
                      },
                    )
                  : Center(
                      child: _loadError == null
                          ? const CircularProgressIndicator()
                          : const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'The cup could not load. Restart the app.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                    ),
            ),

            // Live fill-height guide line across the cup while dragging the topping slider
            if (ready && cup.stage == CraftStage.topping && _draggingFill)
              IgnorePointer(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _FillGuidePainter(
                    fill: cup.toppingFill,
                    label: cup.toppingFill >= 0.99
                        ? 'MAX'
                        : '${(cup.toppingFill * 100).round()}%',
                  ),
                ),
              ),

            // Top-left header badge
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.topLeft,
                child: _HeaderBadge(
                  name: cup.stage == CraftStage.intro ? 'Boba Bar' : drink.name,
                  subtitle: _headerSubtitle(ready),
                ),
              ),
            ),

            // Live "Preview" badge while previewing inside the pitcher or scoop
            if (ready && cup.isPreviewing)
              SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Align(
                  alignment: Alignment.topRight,
                  child: _PreviewBadge(
                    label: cup.stage == CraftStage.drink
                        ? 'Preview in pitcher'
                        : 'Preview in scoop',
                  ),
                ),
              ),

            // Vertical bottom-up topping fill slider beside the cup during Step 2
            if (ready && cup.stage == CraftStage.topping)
              SafeArea(
                minimum: const EdgeInsets.fromLTRB(0, 72, 14, 210),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _BottomFillSlider(
                    value: cup.toppingFill,
                    enabled: !cup.busy,
                    topping: cup.topping,
                    onChanged: _onFillDragUpdate,
                    onChangeEnd: _onFillDragEnd,
                  ),
                ),
              ),

            // Bottom frosted-cream dock
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                        decoration: BoxDecoration(
                          color: _creamCard,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: const Color(0xB3FFFFFF)),
                        ),
                        child: _buildDockBody(ready),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDockBody(bool ready) {
    return switch (cup.stage) {
      CraftStage.intro => _buildIntroDock(ready),
      CraftStage.drink => _buildDrinkDock(ready),
      CraftStage.topping => _buildToppingDock(ready),
      CraftStage.ice => _buildIceDock(ready),
      CraftStage.done => _buildDoneDock(ready),
    };
  }

  Widget _buildIntroDock(bool ready) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            'Pour your tea, fill your toppings to the line, and add ice.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _inkSoft,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: ready ? _startSimulation : null,
            style: FilledButton.styleFrom(
              backgroundColor: _woodDark,
              foregroundColor: _cream,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Nunito Sans',
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            label: const Text('Start Simulation'),
          ),
        ),
      ],
    );
  }

  Widget _buildDrinkDock(bool ready) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepPills(currentStep: 0),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < drinks.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _DrinkChip(
                  drink: drinks[i],
                  selected: i == drinkIndex,
                  onTap: () => _selectDrink(i),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: ready && !cup.busy ? _pourDrink : null,
                style: FilledButton.styleFrom(
                  backgroundColor: _woodDark,
                  foregroundColor: _cream,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Nunito Sans',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: Icon(
                  cup.pouringDrink
                      ? Icons.water_drop_rounded
                      : Icons.local_cafe_rounded,
                  size: 18,
                ),
                label: Text(
                  cup.pouringDrink
                      ? 'Pouring…'
                      : (cup.drinkPoured ? 'Re-pour' : 'Pour ${drink.name}'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: ready && !cup.busy && cup.drinkPoured
                  ? () => setState(() => cup.goToToppings())
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: _teaAmber,
                foregroundColor: _cream,
                disabledBackgroundColor: const Color(0xFFE7DAC7),
                disabledForegroundColor: _inkSoft,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Nunito Sans',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 17),
              label: const Text('Toppings'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildToppingDock(bool ready) {
    final pct = (cup.toppingFill * 100).round();
    final isMax = cup.toppingFill >= 0.99;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepPills(currentStep: 1),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < ToppingType.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _ToppingChip(
                  topping: ToppingType.values[i],
                  selected: cup.topping == ToppingType.values[i],
                  onTap: cup.busy
                      ? null
                      : () => _selectTopping(ToppingType.values[i]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: ready && !cup.busy
                    ? () => setState(() => cup.scoopToFill(cup.toppingFill))
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: _woodDark,
                  foregroundColor: _cream,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Nunito Sans',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: Icon(
                  cup.scooping
                      ? Icons.motion_photos_on_rounded
                      : Icons.soup_kitchen_rounded,
                  size: 18,
                ),
                label: Text(
                  cup.scooping
                      ? 'Scooping…'
                      : 'Scoop (${isMax ? 'MAX' : '$pct%'})',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: ready && !cup.busy
                  ? () => setState(() => cup.goToIce())
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: _teaAmber,
                foregroundColor: _cream,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Nunito Sans',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 17),
              label: const Text('Ice'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIceDock(bool ready) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepPills(currentStep: 2),
        const SizedBox(height: 8),
        Container(
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFFF4E9D8),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _creamDeep),
          ),
          child: Row(
            children: [
              for (final level in IceLevel.values)
                Expanded(
                  child: GestureDetector(
                    onTap: cup.busy ? null : () => _selectIce(level),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cup.iceLevel == level
                            ? _teaAmber
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Text(
                        level.label,
                        style: TextStyle(
                          color: cup.iceLevel == level ? _cream : _ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: ready && !cup.busy
                ? () {
                    HapticFeedback.mediumImpact();
                    setState(() => cup.finishCraft());
                  }
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: _woodDark,
              foregroundColor: _cream,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Nunito Sans',
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            icon: const Icon(Icons.check_rounded, size: 19),
            label: const Text('Finish Drink'),
          ),
        ),
      ],
    );
  }

  Widget _buildDoneDock(bool ready) {
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${drink.name} Ready',
                style: const TextStyle(
                  color: _ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${cup.topping.label} • ${cup.iceLevel.label}',
                style: const TextStyle(
                  color: _inkSoft,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        FilledButton.icon(
          onPressed: ready ? _startSimulation : null,
          style: FilledButton.styleFrom(
            backgroundColor: _woodDark,
            foregroundColor: _cream,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Nunito Sans',
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          icon: const Icon(Icons.refresh_rounded, size: 17),
          label: const Text('Make Another'),
        ),
      ],
    );
  }
}

class _StepPills extends StatelessWidget {
  const _StepPills({required this.currentStep});

  final int currentStep;

  static const _labels = ['1 Drink', '2 Topping', '3 Ice'];

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 14,
                color: _inkSoft.withValues(alpha: 0.55),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: i == currentStep
                  ? _ink
                  : (i < currentStep
                        ? _teaAmber.withValues(alpha: 0.22)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _labels[i],
              style: TextStyle(
                color: i == currentStep ? _cream : _inkSoft,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Vertical fill-from-bottom slider with a MAX cap; releasing it automatically
/// scoops toppings up to the chosen fill level.
class _BottomFillSlider extends StatelessWidget {
  const _BottomFillSlider({
    required this.value,
    required this.enabled,
    required this.topping,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double value;
  final bool enabled;
  final ToppingType topping;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  static const double _trackHeight = 168.0;

  double _valueFromLocalY(double localY) {
    return (1.0 - (localY / _trackHeight)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final isMax = value >= 0.99;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          width: 56,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: const Color(0xDCFFF9F0),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xB3FFFFFF)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isMax ? _woodDark : const Color(0xFFEDE0CC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'MAX',
                  style: TextStyle(
                    color: isMax ? _cream : _ink,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: enabled
                    ? (d) => onChanged(_valueFromLocalY(d.localPosition.dy))
                    : null,
                onVerticalDragUpdate: enabled
                    ? (d) => onChanged(_valueFromLocalY(d.localPosition.dy))
                    : null,
                onVerticalDragEnd: enabled
                    ? (_) => onChangeEnd(value)
                    : null,
                onTapUp: enabled
                    ? (d) {
                        final v = _valueFromLocalY(d.localPosition.dy);
                        onChanged(v);
                        onChangeEnd(v);
                      }
                    : null,
                child: SizedBox(
                  width: 38,
                  height: _trackHeight,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Container(
                        width: 12,
                        height: _trackHeight,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE9DBC7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Container(
                        width: 12,
                        height: (_trackHeight * value).clamp(6.0, _trackHeight),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [_woodDark, _teaAmber],
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Positioned(
                        bottom: (_trackHeight - 24) * value,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: _cream,
                            shape: BoxShape.circle,
                            border: Border.all(color: _woodDark, width: 2.5),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33281D15),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${(value * 100).round()}%',
                style: const TextStyle(
                  color: _ink,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Projects a subtle dashed fill-level guide line across the cup while dragging
/// the vertical bottom-up topping slider.
class _FillGuidePainter extends CustomPainter {
  const _FillGuidePainter({required this.fill, required this.label});

  final double fill;
  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final cam = CounterCamera.forSize(size);
    final plate = cam.plateRect(size);
    // Target topping pile height in cup space: floorY up to 52mm above floor
    final targetY = CupGeom.floorY - 0.006 - fill.clamp(0.0, 1.0) * 0.052;
    final halfW = CupGeom.innerHalfAt(targetY) + 0.006;
    final left = cam.project(plate, -halfW, targetY, 0.02);
    final right = cam.project(plate, halfW, targetY, 0.02);

    final paint = Paint()
      ..color = const Color(0xE6FFF9F0)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    const dash = 7.0;
    const gap = 5.0;
    var x = left.dx;
    while (x < right.dx) {
      final endX = (x + dash).clamp(left.dx, right.dx);
      canvas.drawLine(Offset(x, left.dy), Offset(endX, left.dy), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_FillGuidePainter old) =>
      old.fill != fill || old.label != label;
}

class _PreviewBadge extends StatelessWidget {
  const _PreviewBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xE0281D15),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x55FFF9F0)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: _teaAmber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  color: _cream,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({required this.name, required this.subtitle});

  final String name;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xCCFFF9F0),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x99FFFFFF)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _inkSoft,
                  fontSize: 12,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrinkChip extends StatelessWidget {
  const _DrinkChip({
    required this.drink,
    required this.selected,
    required this.onTap,
  });

  final BobaDrink drink;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _ink : const Color(0xFFF6ECE0),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? _ink : _creamDeep),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [drink.liquid, drink.deep],
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                drink.name,
                style: TextStyle(
                  color: selected ? _cream : _ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToppingChip extends StatelessWidget {
  const _ToppingChip({
    required this.topping,
    required this.selected,
    required this.onTap,
  });

  final ToppingType topping;
  final bool selected;
  final VoidCallback? onTap;

  static (Color, Color, Color) _swatch(ToppingType t) {
    return switch (t) {
      ToppingType.boba => (
        const Color(0xFF4A2714),
        const Color(0xFF1A0C06),
        const Color(0xFF8C5328),
      ),
      ToppingType.mangoPopping => (
        const Color(0xFFFFB82E),
        const Color(0xFFE66408),
        const Color(0xFFFFE082),
      ),
      ToppingType.agarBoba => (
        const Color(0xFFFDFBF6),
        const Color(0xFFD8D2C6),
        const Color(0xFFFFFFFF),
      ),
      ToppingType.lycheeJelly => (
        const Color(0xFFFFF2F2),
        const Color(0xFFF0CFD2),
        const Color(0xFFFFFFFF),
      ),
      ToppingType.coconutJelly => (
        const Color(0xFFFFFCF3),
        const Color(0xFFE3DAC6),
        const Color(0xFFFFFFFF),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (top, bottom, border) = _swatch(topping);
    return Material(
      color: selected ? _woodDark : const Color(0xFFF6ECE0),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? _woodDark : _creamDeep),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: topping.isJelly ? 13 : 12,
                height: topping.isJelly ? 11 : 12,
                decoration: BoxDecoration(
                  shape: topping.isJelly
                      ? BoxShape.rectangle
                      : BoxShape.circle,
                  borderRadius: topping.isJelly
                      ? BorderRadius.circular(3.5)
                      : null,
                  border: Border.all(
                    color: selected ? border.withValues(alpha: 0.7) : border,
                    width: 1,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [top, bottom],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                topping.label,
                style: TextStyle(
                  color: selected ? _cream : _ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
