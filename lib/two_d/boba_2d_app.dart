import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'glass_cup.dart';
import 'pearl_sim.dart';

const _cream = Color(0xFFFFF9F0);
const _creamCard = Color(0xF4FFF8EE);
const _creamDeep = Color(0xFFEDE0CC);
const _ink = Color(0xFF281D15);
const _inkSoft = Color(0xFF6B5746);
const _teaAmber = Color(0xFFD4883A);
const _woodDark = Color(0xFF4A2C17);

class Boba2dApp extends StatelessWidget {
  const Boba2dApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Boba Bar 2.5D',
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
      home: const Boba2dPage(),
    );
  }
}

class Boba2dPage extends StatefulWidget {
  const Boba2dPage({super.key});

  @override
  State<Boba2dPage> createState() => _Boba2dPageState();
}

class _Boba2dPageState extends State<Boba2dPage>
    with SingleTickerProviderStateMixin {
  /// The straw lowers smoothly once the scoop retreats and pearls settle.
  static const double _strawDelay = 0.68;
  static const double _strawOut = 0.24;
  static const double _strawIn = 0.62;

  /// Stop ticking once the pile, ripples, and swirl come to rest.
  static const double _restAfter = 5.5;

  BobaAmount amount = BobaAmount.some;
  MilkTea drink = MilkTea.brownSugar;
  PearlSim? sim;
  int _poured = 0;

  // Live 3D cup spin & fluid swirl inertia
  double _cupYaw = 0;
  double _cupYawVel = 0;
  double _idleSwirl = 0;
  double _idleSwirlOmega = 0;
  double _idleSlosh = 0;
  double _idleSloshV = 0;
  final List<Ripple> _idleRipples = [];

  CupAssets? _assets;
  ui.FragmentShader? _shader;
  Object? _loadError;

  final Straw _straw = Straw();
  final ValueNotifier<int> _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastElapsed = Duration.zero;
  double _sinceAllPoured = 0;

  @override
  void initState() {
    super.initState();
    _load();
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
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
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

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastElapsed == Duration.zero
            ? 1 / 60
            : (elapsed - _lastElapsed).inMicroseconds / 1e6)
        .clamp(0.0, 1 / 24);
    _lastElapsed = elapsed;

    // Smoothly integrate 3D cup spin velocity with gentle damping
    _cupYaw += _cupYawVel * dt;
    _cupYawVel *= math.exp(-3.2 * dt);
    if (_cupYawVel.abs() < 0.005) _cupYawVel = 0;

    final sim = this.sim;
    if (sim != null) {
      sim.teaFill = _teaFill;
      sim.step(dt);
      if (sim.allSpawned && !sim.scoop.visible) {
        _sinceAllPoured += dt;
      }
      _moveStraw(sim, dt);

      final poured = sim.pouredCount;
      if (poured != _poured) setState(() => _poured = poured);

      final moving = _cupYawVel.abs() > 0.01 ||
          sim.swirlOmega.abs() > 0.02 ||
          sim.ripples.isNotEmpty;
      if (_sinceAllPoured > _restAfter && !moving) {
        _ticker.stop();
      }
    } else {
      // Step idle swirl & ripples when spinning/swiping an empty cup.
      _idleSloshV += (-18.0 * _idleSlosh - 4.2 * _idleSloshV) * dt;
      _idleSlosh = (_idleSlosh + _idleSloshV * dt).clamp(-1.0, 1.0);
      _idleSwirlOmega *= math.exp(-1.85 * dt);
      _idleSwirl += _idleSwirlOmega * dt;
      for (final r in _idleRipples) {
        r.age += dt;
      }
      _idleRipples.removeWhere((r) => r.age > 0.78);
      if (_cupYawVel.abs() < 0.01 &&
          _idleSwirlOmega.abs() < 0.01 &&
          _idleSlosh.abs() < 0.005 &&
          _idleRipples.isEmpty) {
        _idleSwirlOmega = 0;
        _ticker.stop();
      }
    }

    _frame.value++;
  }

  void _moveStraw(PearlSim sim, double dt) {
    final jump = MediaQuery.disableAnimationsOf(context);
    if (!sim.allSpawned || sim.scoop.visible || _sinceAllPoured < _strawDelay) {
      _straw.lift = jump ? 1 : math.min(1, _straw.lift + dt / _strawOut);
      return;
    }
    final t = (_sinceAllPoured - _strawDelay) / _strawIn;
    if (_straw.lift >= 0.99) _straw.restOn(sim.pearls);
    _straw.lift = jump || t >= 1
        ? 0
        : math.min(0.999, 1 - Curves.easeOutQuart.transform(t));
  }

  void _scoopIn() {
    HapticFeedback.mediumImpact();
    final seed = DateTime.now().microsecondsSinceEpoch;
    _ticker.stop();
    setState(() {
      sim = PearlSim(buildPour(amount: amount, seed: seed), teaFill: 0.73);
      _poured = 0;
      _sinceAllPoured = 0;
      _lastElapsed = Duration.zero;
    });
    _ticker.start();
  }

  void _onCupSwipe(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0.0;
    if (delta.abs() < 0.3) return;
    // Spin the 3D cup directly with finger drag + impart inertial fluid swirl
    _cupYaw += delta * 0.012;
    _cupYawVel = (delta * 0.14).clamp(-7.0, 7.0);
    final impulse = (delta * 0.055).clamp(-2.8, 2.8);
    if (sim != null) {
      sim!.addSwirl(impulse);
      if (_sinceAllPoured > _restAfter - 1.5) {
        _sinceAllPoured = _restAfter - 1.5;
      }
    } else {
      _idleSwirlOmega = (_idleSwirlOmega + impulse).clamp(-10.0, 10.0);
      _idleSloshV = (_idleSloshV + impulse * 0.14).clamp(-1.4, 1.4);
      if (_idleRipples.length < 8) {
        _idleRipples.add(
          Ripple(
            x: impulse.sign * 0.014,
            z: 0.006,
            y: CupGeom.teaTopForFill(_teaFill),
            strength: (impulse.abs() * 0.045).clamp(0.06, 0.26),
          ),
        );
      }
    }
    _ensureTickerRunning();
  }

  double get _teaFill =>
      sim == null ? 0.73 : (0.72 + _poured * 0.0034).clamp(0.72, 0.84);

  bool get _isScooping => sim != null && (sim!.scoop.visible || !sim!.allSpawned);

  String get _status {
    if (_loadError != null) return 'The cup could not load. Restart the app.';
    final total = sim?.pearls.length;
    if (total == null) return 'Drag cup to spin in 3D • Tap Scoop to add boba';
    if (_isScooping) {
      return _poured == 0
          ? 'Scooping fresh warm pearls…'
          : 'Scooping $_poured of $total pearls';
    }
    return '$total glossy pearls • Drag cup to spin & swirl';
  }

  @override
  Widget build(BuildContext context) {
    final assets = _assets;
    final shader = _shader;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: assets == null ? null : _onCupSwipe,
              child: AnimatedOpacity(
                opacity: assets == null ? 0 : 1,
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOut,
                child: assets == null || shader == null
                    ? const SizedBox.expand()
                    : Semantics(
                        image: true,
                        label:
                            'A glass of ${drink.label.toLowerCase()} with ice '
                            'on a sunlit boba cafe counter. $_status',
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: GlassCupPainter(
                              assets: assets,
                              shader: shader,
                              sim: sim,
                              teaFill: _teaFill,
                              drink: drink,
                              straw: _straw,
                              pixelRatio:
                                  MediaQuery.devicePixelRatioOf(context),
                              cupYaw: _cupYaw,
                              idleSwirl: _idleSwirl,
                              idleSlosh: _idleSlosh,
                              idleRipples: _idleRipples,
                              repaint: _frame,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            // Subtle floating cafe title badge at top-left (stays clear of incoming scoop on right)
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.topLeft,
                child: _HeaderBadge(drink: drink),
              ),
            ),
            // Compact mobile-first bottom control dock
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _MobileControlSheet(
                  drink: drink,
                  onDrinkChanged: (value) {
                    HapticFeedback.selectionClick();
                    setState(() => drink = value);
                    _frame.value++;
                  },
                  status: _status,
                  amount: amount,
                  isScooping: _isScooping,
                  onAmountChanged: (value) {
                    HapticFeedback.selectionClick();
                    setState(() => amount = value);
                  },
                  onScoop: assets == null ? null : _scoopIn,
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
  const _HeaderBadge({required this.drink});

  final MilkTea drink;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 290),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xCCFFF9F0),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x99FFFFFF)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1E3A2210),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                drink.label,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                drink.subtitle,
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

class _MobileControlSheet extends StatelessWidget {
  const _MobileControlSheet({
    required this.drink,
    required this.onDrinkChanged,
    required this.status,
    required this.amount,
    required this.isScooping,
    required this.onAmountChanged,
    required this.onScoop,
  });

  final MilkTea drink;
  final ValueChanged<MilkTea> onDrinkChanged;
  final String status;
  final BobaAmount amount;
  final bool isScooping;
  final ValueChanged<BobaAmount> onAmountChanged;
  final VoidCallback? onScoop;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _creamCard,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: const Color(0xB3FFFFFF)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x363A2210),
                  blurRadius: 26,
                  offset: Offset(0, 10),
                ),
                BoxShadow(
                  color: Color(0x183A2210),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Single-row flavor selector tailored for narrow phone screens
                  _DrinkRow(selected: drink, onChanged: onDrinkChanged),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _AmountSelector(
                          amount: amount,
                          onChanged: onAmountChanged,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _ScoopButton(
                        onPressed: onScoop,
                        isScooping: isScooping,
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _inkSoft,
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrinkRow extends StatelessWidget {
  const _DrinkRow({required this.selected, required this.onChanged});

  final MilkTea selected;
  final ValueChanged<MilkTea> onChanged;

  // Two-tone layered swatches (top phase + rich base tea/compote)
  static const _swatches = {
    MilkTea.brownSugar: [Color(0xFFF6ECDC), Color(0xFF6B2D0E)],
    MilkTea.thai: [Color(0xFFF8E5C8), Color(0xFFD95B16)],
    MilkTea.taro: [Color(0xFFEDE3F6), Color(0xFF7B57A8)],
    MilkTea.strawberry: [Color(0xFFFBE2E6), Color(0xFFC8344B)],
    MilkTea.matcha: [Color(0xFF5D8F35), Color(0xFFF4ECDD)],
    MilkTea.milkTea: [Color(0xFFE3B986), Color(0xFF8B5628)],
  };

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < MilkTea.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            _DrinkPill(
              drink: MilkTea.values[i],
              colors: _swatches[MilkTea.values[i]]!,
              isSelected: MilkTea.values[i] == selected,
              onTap: () => onChanged(MilkTea.values[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _DrinkPill extends StatelessWidget {
  const _DrinkPill({
    required this.drink,
    required this.colors,
    required this.isSelected,
    required this.onTap,
  });

  final MilkTea drink;
  final List<Color> colors;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? _ink : const Color(0xFFF6ECE0),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? _ink : _creamDeep,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: colors,
                      stops: const [0.35, 0.95],
                    ),
                    border: Border.all(
                      color: isSelected ? _cream : const Color(0x33000000),
                      width: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  drink.label,
                  style: TextStyle(
                    color: isSelected ? _cream : _ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AmountSelector extends StatelessWidget {
  const _AmountSelector({required this.amount, required this.onChanged});

  final BobaAmount amount;
  final ValueChanged<BobaAmount> onChanged;

  static const _labels = {
    BobaAmount.few: 'Light',
    BobaAmount.some: 'Regular',
    BobaAmount.lots: 'Extra',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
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
                onTap: () => onChanged(item),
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

class _ScoopButton extends StatelessWidget {
  const _ScoopButton({required this.onPressed, required this.isScooping});

  final VoidCallback? onPressed;
  final bool isScooping;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: _woodDark,
        foregroundColor: _cream,
        minimumSize: const Size(124, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16),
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
        isScooping ? Icons.motion_photos_on_rounded : Icons.soup_kitchen_rounded,
        size: 18,
      ),
      label: Text(isScooping ? 'Scooping' : 'Scoop'),
    );
  }
}
