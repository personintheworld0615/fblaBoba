import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'fluid/drinks.dart';
import 'hybrid/physics_cup.dart';
import 'cup/geom.dart';
import 'cup/glass_cup.dart';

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
    final wasScooping = cup.scooping;
    cup.step(dt);
    straw.lift = cup.strawLift;
    if (!cup.scooping && straw.lift < 0.02) {
      straw.restOnDrawn(cup.strawPearls());
    }
    _frame.value++;
    if (wasScooping != cup.scooping && mounted) setState(() {});
  }

  void _startPour() {
    if (cup.scooping) return;
    HapticFeedback.mediumImpact();
    cup.startPour();
    setState(() {});
  }

  void _selectDrink(int index) {
    HapticFeedback.selectionClick();
    setState(() => drinkIndex = index);
    cup.setDrink(drinks[index]);
  }

  void _selectAmount(BobaAmount amount) {
    HapticFeedback.selectionClick();
    setState(() => cup.amount = amount);
  }

  void _onDragSpin(DragUpdateDetails details) {
    cup.spin(details.primaryDelta ?? 0.0);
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
                          : Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'The cup could not load. Restart the app.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                    ),
            ),
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.topLeft,
                child: _HeaderBadge(
                  name: drink.name,
                  subtitle: _loadError != null
                      ? 'The cup could not load.'
                      : (ready
                            ? 'Drag cup to spin • Scoop fresh pearls'
                            : 'Brewing drink…'),
                ),
              ),
            ),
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
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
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
                            _AmountSelector(
                              amount: cup.amount,
                              onChanged: cup.scooping ? null : _selectAmount,
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: ready && !cup.scooping
                                    ? _startPour
                                    : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: _woodDark,
                                  foregroundColor: _cream,
                                  minimumSize: const Size(0, 46),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  textStyle: const TextStyle(
                                    fontFamily: 'Nunito Sans',
                                    fontSize: 15,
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
                                      : 'Scoop fresh pearls',
                                ),
                              ),
                            ),
                          ],
                        ),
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
          constraints: const BoxConstraints(maxWidth: 300),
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

class _AmountSelector extends StatelessWidget {
  const _AmountSelector({required this.amount, required this.onChanged});

  final BobaAmount amount;
  final ValueChanged<BobaAmount>? onChanged;

  static const _labels = {
    BobaAmount.few: 'Light',
    BobaAmount.some: 'Regular',
    BobaAmount.lots: 'Extra',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF4E9D8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _creamDeep),
      ),
      child: Row(
        children: [
          for (final item in BobaAmount.values)
            Expanded(
              child: GestureDetector(
                onTap: onChanged == null ? null : () => onChanged!(item),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: item == amount ? _teaAmber : Colors.transparent,
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: item == amount
                        ? const [
                            BoxShadow(
                              color: Color(0x283A2210),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    _labels[item]!,
                    style: TextStyle(
                      color: item == amount ? _cream : _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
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
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? _ink : _creamDeep),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 14,
                height: 14,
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
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
