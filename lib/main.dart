import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart' hide Material;
import 'package:vector_math/vector_math.dart' as vm;

import 'fluid/cup_space.dart';
import 'fluid/drink_textures.dart';
import 'fluid/drinks.dart';
import 'fluid/liquid_mesh.dart';
import 'fluid/pbf_fluid.dart';
import 'fluid/scoop_rig.dart';

const _cream = Color(0xFFFFF9F0);
const _creamCard = Color(0xF2FFF8EE);
const _creamDeep = Color(0xFFEDE0CC);
const _ink = Color(0xFF281D15);
const _inkSoft = Color(0xFF6B5746);
const _woodDark = Color(0xFF4A2C17);

final _glassDefinition = FmatMaterial.define(
  PhysicallyBasedMaterial.source,
  features: const {
    PhysicallyBasedFeature.transmission,
    PhysicallyBasedFeature.clearcoat,
  },
);

void main() {
  runApp(const BobaCupApp());
}

class BobaCupApp extends StatelessWidget {
  const BobaCupApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Boba Bar 3D',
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

class _BobaCupPageState extends State<BobaCupPage> {
  Scene? scene;
  bool ready = false;
  String? loadError;
  int drinkIndex = 0;

  final fluid = PbfFluid();
  LiquidMesh? liquid;
  Node? cupRoot;
  Node? strawNode;
  Node? scoopNode;
  InstancedMesh? pearls;
  InstancedMesh? ice;
  PhysicallyBasedMaterial? liquidMat;
  PhysicallyBasedMaterial? strawMat;
  final Map<String, Texture2D> _drinkTextures = {};

  double cupYaw = 0;
  double _targetYawRate = 0.24;
  double _simClock = 0;
  double _pourTime = -1;
  double _strawLift = 0;
  late final List<double> _pearlScales;

  BobaDrink get drink => drinks[drinkIndex];

  @override
  void initState() {
    super.initState();
    final rng = math.Random(19);
    _pearlScales = List<double>.generate(
      fluid.pearlCount,
      (_) => 0.93 + rng.nextDouble() * 0.14,
    );
    _load();
  }

  Future<void> _load() async {
    try {
      FlutterScene.ensureInitialized();
      await Scene.initializeStaticResources();
      final loadedScene = Scene();
      scene = loadedScene;

      // Balanced studio/cafe exposure — crisp natural contrast, zero bloom haze
      loadedScene.environmentSettings = EnvironmentSettings(
        toneMapping: ToneMappingMode.aces,
        exposure: 0.48,
        colorGradingEnabled: true,
        saturation: 1.18,
        contrast: 1.08,
        bloomEnabled: false,
        bloomThreshold: 4.0,
        bloomIntensity: 0.0,
        bloomScatter: 0.3,
        ambientOcclusionEnabled: true,
        ambientOcclusionMethod: AmbientOcclusionMethod.groundTruth,
        ambientOcclusionBentNormals: true,
        ambientOcclusionSpecularMode: SpecularAmbientOcclusionMode.bentCone,
        ambientOcclusionIntensity: 1.0,
        screenSpaceReflectionsEnabled: true,
        screenSpaceReflectionsIntensity: 0.65,
        vignetteEnabled: true,
        vignetteIntensity: 0.08,
      );
      await loadedScene.loadEnvironment(
        'assets/three_d_room.hdr',
        showSkybox: false,
        intensity: 0.14,
        maxWidth: 1024,
      );
      loadedScene.directionalLight = DirectionalLight(
        direction: vm.Vector3(-0.74, -0.58, -0.34),
        intensity: 0.62,
        castsShadow: true,
      );

      // Clear café glass wall (front-face only so back wall doesn't double-veil the drink)
      final cupMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFFEAF5FA).withValues(alpha: 0.08).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.04
        ..transmission = 0.0
        ..ior = 1.50
        ..thickness = 0.002
        ..clearcoat = 0.85
        ..clearcoatRoughness = 0.025
        ..alphaMode = AlphaMode.blend
        ..doubleSided = false
        ..renderOrder = 10;

      // Crisp polished glass rim & heavy base foot ring so the cup silhouette reads clearly
      final rimGlassMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFFEAF4FA).withValues(alpha: 0.36).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.035
        ..ior = 1.52
        ..clearcoat = 0.90
        ..clearcoatRoughness = 0.02
        ..alphaMode = AlphaMode.blend
        ..renderOrder = 11;

      strawMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(drink.straw.toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.25
        ..clearcoat = 0.55
        ..clearcoatRoughness = 0.12;

      // Linear-calibrated marbled/tiger-stripe texture + per-vertex pearl windows!
      // Clearcoat = 0 so the liquid doesn't add a white specular veil over the pearls;
      // the glass cup wall provides the wet glossy reflection!
      liquidMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..baseColorTexture = _textureFor(drink)
        ..setBaseColor(const Color(0xFFFFFFFF).toRgba())
        ..vertexColorWeight = 1.0
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.58
        ..transmission = 0.0
        ..ior = 1.34
        ..thickness = 0.04
        ..clearcoat = 0.0
        ..alphaMode = AlphaMode.blend
        ..doubleSided = false
        ..renderOrder = 2;

      // Deep espresso-mahogany glossy syrup-coated tapioca pearls
      final pearlMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFF140703).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.08
        ..clearcoat = 1.0
        ..clearcoatRoughness = 0.03;

      // Brushed stainless steel + warm satin walnut wood for our perforated 3D scoop!
      final steelMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFFD2CDC6).toRgba())
        ..metallicFactor = 0.94
        ..roughnessFactor = 0.18
        ..clearcoat = 0.40
        ..clearcoatRoughness = 0.10
        ..doubleSided = true;

      final walnutMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFF4C2813).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.34
        ..clearcoat = 0.45
        ..clearcoatRoughness = 0.14;

      final root = Node();
      cupRoot = root;

      final cup = await loadScene('assets/models/boba_cup.glb');
      _paintAll(cup, cupMat);
      root.add(cup);
      root.add(Node(mesh: Mesh(ScoopRig.buildGlassRimAndFoot(), rimGlassMat)));

      final straw = await loadScene('assets/models/boba_straw.glb');
      _paintAll(straw, strawMat!);
      strawNode = straw;
      root.add(straw);

      final liquidMesh = LiquidMesh();
      liquid = liquidMesh;
      liquidMesh.update(fluid, drink: drink);
      root.add(Node(mesh: Mesh(liquidMesh.geometry, liquidMat!)));

      final pearlNode = await loadScene('assets/models/boba_pearl.glb');
      final pearlGeometry =
          _firstGeometry(pearlNode) ??
          SphereGeometry(radius: CupSpace.pearlRadius, segments: 18, rings: 12);
      pearls = InstancedMesh(geometry: pearlGeometry, material: pearlMat);
      for (var i = 0; i < fluid.pearlCount; i++) {
        pearls!.addInstance(_pearlMatrix(i));
      }
      root.add(Node()..addComponent(InstancedMeshComponent(pearls!)));

      // Sculpted translucent rounded ice cubes floating right at the milk-tea surface
      final iceMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFFEAF6FF).withValues(alpha: 0.48).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.04
        ..transmission = 0.65
        ..ior = 1.31
        ..thickness = 0.016
        ..clearcoat = 1.0
        ..clearcoatRoughness = 0.03
        ..alphaMode = AlphaMode.blend
        ..renderOrder = 6;
      final iceNode = await loadScene('assets/models/boba_ice.glb');
      final iceGeometry = _firstGeometry(iceNode);
      if (iceGeometry == null) {
        throw StateError('Ice model is missing geometry');
      }
      ice = InstancedMesh(geometry: iceGeometry, material: iceMat);
      for (var i = 0; i < _iceSpecs.length; i++) {
        ice!.addInstance(_iceMatrix(i, CupSpace.fillHeight, 0));
      }
      root.add(Node()..addComponent(InstancedMeshComponent(ice!)));

      // Subtle cold condensation droplets below the drink line
      final dropletMat = PhysicallyBasedMaterial(definition: _glassDefinition)
        ..setBaseColor(const Color(0xFFFFFFFF).withValues(alpha: 0.28).toRgba())
        ..metallicFactor = 0.0
        ..roughnessFactor = 0.02
        ..ior = 1.33
        ..clearcoat = 1.0
        ..clearcoatRoughness = 0.02
        ..alphaMode = AlphaMode.blend
        ..renderOrder = 12;
      final droplets = InstancedMesh(
        geometry: SphereGeometry(radius: 1.0, segments: 8, rings: 6),
        material: dropletMat,
      );
      final dropRng = math.Random(42);
      for (var i = 0; i < 84; i++) {
        final y = CupSpace.floorY + 0.010 + dropRng.nextDouble() * 0.102;
        final ang = dropRng.nextDouble() * math.pi * 2;
        final r = CupSpace.innerRadiusAt(y) + 0.0028;
        final s = 0.00050 + dropRng.nextDouble() * 0.00080;
        final stretch = 1.0 + dropRng.nextDouble() * 0.40;
        droplets.addInstance(
          vm.Matrix4.compose(
            vm.Vector3(math.cos(ang) * r, y, math.sin(ang) * r),
            vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), -ang),
            vm.Vector3(s * 0.55, s * stretch, s),
          ),
        );
      }
      root.add(Node()..addComponent(InstancedMeshComponent(droplets)));

      // Perforated steel & walnut 3D boba ladle pivoted at its pouring lip!
      final scoop = ScoopRig.build(
        steelMaterial: steelMat,
        woodMaterial: walnutMat,
      );
      scoop.scale = vm.Vector3.zero();
      scoopNode = scoop;
      loadedScene.add(scoop);

      loadedScene.add(root);
      await Scene.preload();

      if (!mounted) return;
      setState(() => ready = true);
    } catch (error) {
      if (!mounted) return;
      setState(() => loadError = error.toString());
    }
  }

  Texture2D _textureFor(BobaDrink d) {
    return _drinkTextures.putIfAbsent(d.id, () => DrinkTextures.build(d.id));
  }

  vm.Matrix4 _pearlMatrix(int i) {
    if (!fluid.pearlActive(i)) {
      return vm.Matrix4.diagonal3Values(0, 0, 0);
    }
    final s = _pearlScales[i];
    return vm.Matrix4.compose(
      vm.Vector3(fluid.pearlX[i], fluid.pearlY[i], fluid.pearlZ[i]),
      vm.Quaternion.identity(),
      vm.Vector3(s, s * 0.94, s),
    );
  }

  static const _iceSpecs = <(double, double, double, double, double, double)>[
    (-0.015, 0.010, 0.32, 0.15, 0.38, 0.0),
    (0.015, 0.008, -0.18, 0.42, 0.95, 1.4),
    (-0.002, -0.016, 0.22, -0.28, 0.58, 2.8),
    (-0.015, -0.011, 0.40, 0.12, 1.70, 4.2),
  ];

  static vm.Matrix4 _iceMatrix(int i, double surfaceY, double clock) {
    final (x, z, rx, ry, rz, phase) = _iceSpecs[i];
    final bob = math.sin(clock * 2.2 + phase) * 0.0012;
    final tilt = math.cos(clock * 1.8 + phase) * 0.035;
    return vm.Matrix4.compose(
      vm.Vector3(x, surfaceY - 0.0038 + bob, z),
      vm.Quaternion.euler(ry + clock * 0.04, rx + tilt, rz - tilt),
      vm.Vector3.all(0.98),
    );
  }

  void _tick(Duration elapsed, double dt) {
    if (!ready || cupRoot == null) return;
    final step = dt <= 0 ? 1 / 60 : dt.clamp(1 / 120, 1 / 30);
    _simClock += step;

    fluid.yawRate += (_targetYawRate - fluid.yawRate) * math.min(1.0, step * 3.5);
    _targetYawRate += (0.24 - _targetYawRate) * math.min(1.0, step * 1.4);
    cupYaw += fluid.yawRate * step;
    cupRoot!.rotation = vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), cupYaw);

    _stepScoopAndStraw(step);
    fluid.step(step);
    liquid?.update(fluid, drink: drink);

    final surfY = liquid?.surfaceHeight ?? CupSpace.fillHeight;
    final iceMesh = ice;
    if (iceMesh != null) {
      iceMesh.updateInstanceTransforms((transforms) {
        for (var i = 0; i < _iceSpecs.length; i++) {
          transforms[i].setFrom(_iceMatrix(i, surfY, _simClock));
        }
      });
    }

    final mesh = pearls;
    if (mesh != null) {
      mesh.updateInstanceTransforms((transforms) {
        for (var i = 0; i < fluid.pearlCount; i++) {
          transforms[i].setFrom(_pearlMatrix(i));
        }
      });
    }
  }

  void _startPour() {
    if (_pourTime >= 0) return;
    HapticFeedback.mediumImpact();
    fluid.beginScoopPour(
      seed: DateTime.now().microsecondsSinceEpoch & 0x7fffffff,
    );
    setState(() {
      _pourTime = 0;
    });
  }

  /// Snappy 1.34-second barista scoop choreography:
  ///   0.00s - 0.30s: Brisk swoop in to 1.4cm above cup rim, tilted -10° back (zero early drops!)
  ///   0.30s - 0.96s: Crisp wrist-tilt around pouring lip (-10° -> +75°); pearls slip physically as tilt > 35°..71°
  ///   0.96s - 1.34s: Empty ladle flicks upright & zips out while straw lowers smoothly
  void _stepScoopAndStraw(double dt) {
    final scoop = scoopNode;
    final straw = strawNode;
    if (scoop == null) return;

    if (_pourTime < 0) {
      if (_strawLift > 0 && straw != null) {
        _strawLift = math.max(0.0, _strawLift - dt * 2.2);
        straw.position = vm.Vector3(
          0,
          Curves.easeOutCubic.transform(_strawLift) * 0.22,
          0,
        );
      }
      return;
    }

    _pourTime += dt;

    if (_pourTime < 1.15) {
      _strawLift = math.min(1.0, _strawLift + dt * 5.2);
    } else {
      _strawLift = math.max(0.0, _strawLift - dt * 2.2);
    }
    if (straw != null) {
      straw.position = vm.Vector3(
        0,
        Curves.easeInOutCubic.transform(_strawLift) * 0.22,
        0,
      );
    }

    const approachDur = 0.30;
    const tiltEnd = 0.96;
    const retreatEnd = 1.34;

    double lipX, lipY, lipZ, tilt, angVel;
    if (_pourTime < approachDur) {
      final t = Curves.easeOutCubic.transform(
        (_pourTime / approachDur).clamp(0.0, 1.0),
      );
      scoop.scale = vm.Vector3.all(1.0);
      lipX = 0.115 - 0.111 * t; // arrives at x = +0.004 (dead center of cup!)
      lipY = 0.186 - 0.027 * t; // arrives at y = 0.159 (just 1.4cm above rim!)
      lipZ = 0.004;
      tilt = -0.18 + 0.24 * t; // tilted slightly BACK while carrying (-10° -> +3.4°)
      angVel = 0.4;
    } else if (_pourTime < tiltEnd) {
      final raw = ((_pourTime - approachDur) / (tiltEnd - approachDur)).clamp(
        0.0,
        1.0,
      );
      final t = Curves.easeInOutCubic.transform(raw);
      final shake = math.sin(raw * math.pi) * math.sin(raw * 22.0) * 0.0014;
      scoop.scale = vm.Vector3.all(1.0);
      lipX = 0.004 - 0.008 * t; // sweeps across center (+4mm -> -4mm)
      lipY = 0.159 - 0.003 * t + shake;
      lipZ = 0.004;
      tilt = 0.06 + 1.26 * t; // decisive tilt from +3.4° up to +75.6°!
      angVel = 1.9;
    } else if (_pourTime < retreatEnd) {
      final t = Curves.easeInCubic.transform(
        ((_pourTime - tiltEnd) / (retreatEnd - tiltEnd)).clamp(0.0, 1.0),
      );
      scoop.scale = vm.Vector3.all(1.0);
      lipX = -0.004 + 0.145 * t;
      lipY = 0.156 + 0.055 * t;
      lipZ = 0.004;
      tilt = 1.32 - 0.85 * t;
      angVel = 0.0;
    } else {
      scoop.scale = vm.Vector3.zero();
      scoop.rotation = vm.Quaternion.identity();
      setState(() => _pourTime = -1);
      return;
    }

    scoop.position = vm.Vector3(lipX, lipY, lipZ);
    scoop.rotation = vm.Quaternion.axisAngle(vm.Vector3(0, 0, 1), tilt);

    fluid.updateScoopPearls(
      lipWorldX: lipX,
      lipWorldY: lipY,
      lipWorldZ: lipZ,
      scoopTilt: tilt,
      scoopAngularVel: angVel,
      cupYaw: cupYaw,
    );
  }

  void _selectDrink(int index) {
    HapticFeedback.selectionClick();
    setState(() => drinkIndex = index);
    fluid.viscosity = drink.viscosity;
    liquidMat?.baseColorTexture = _textureFor(drink);
    strawMat?.setBaseColor(drink.straw.toRgba());
  }

  void _onDragSpin(DragUpdateDetails details) {
    final dx = details.primaryDelta ?? 0.0;
    if (dx.abs() < 0.3) return;
    _targetYawRate = (dx * 0.065).clamp(-5.5, 5.5);
    fluid.yawRate = _targetYawRate;
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isPortrait =
                constraints.maxHeight > constraints.maxWidth * 1.05;
            final backdrop = isPortrait
                ? 'assets/two_d/counter_plate_mobile.jpg'
                : 'assets/three_d_counter.png';
            final camera = isPortrait
                ? PerspectiveCamera(
                    fovRadiansY: 37.0 * vm.degrees2Radians,
                    fovNear: 0.01,
                    position: vm.Vector3(0.0, 0.202, 0.620),
                    target: vm.Vector3(0.0, 0.042, 0.0),
                  )
                : PerspectiveCamera(
                    fovRadiansY: 28.0 * vm.degrees2Radians,
                    fovNear: 0.01,
                    position: vm.Vector3(0.0, 0.239, 0.638),
                    target: vm.Vector3(0.0, 0.068, 0.0),
                  );

            return Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  backdrop,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                ),
                if (ready && scene != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: _onDragSpin,
                    child: SceneView(
                      scene!,
                      reducedMotion: ReducedMotionPolicy.ignore,
                      warmUp: true,
                      onTick: _tick,
                      camera: camera,
                    ),
                  )
                else
                  Center(
                    child: loadError == null
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              loadError!,
                              textAlign: TextAlign.center,
                            ),
                          ),
                  ),
                SafeArea(
                  minimum: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: _HeaderBadge(
                      name: drink.name,
                      subtitle: loadError ??
                          (ready
                              ? 'Drag cup to spin & swirl • Real-time 3D fluid'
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
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x363A2210),
                                  blurRadius: 26,
                                  offset: Offset(0, 10),
                                ),
                              ],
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
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: ready && _pourTime < 0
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
                                      _pourTime < 0
                                          ? Icons.soup_kitchen_rounded
                                          : Icons.motion_photos_on_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _pourTime < 0
                                          ? 'Scoop fresh pearls'
                                          : 'Scooping…',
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
            );
          },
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
                  border: Border.all(
                    color: selected ? _cream : const Color(0x332C2118),
                    width: 1.2,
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

void _paintAll(Node node, PhysicallyBasedMaterial material) {
  final mesh = node.mesh;
  if (mesh != null) {
    for (final primitive in mesh.primitives) {
      primitive.material = material;
    }
  }
  for (final child in node.children) {
    _paintAll(child, material);
  }
}

Geometry? _firstGeometry(Node node) {
  final mesh = node.mesh;
  if (mesh != null && mesh.primitives.isNotEmpty) {
    return mesh.primitives.first.geometry;
  }
  for (final child in node.children) {
    final found = _firstGeometry(child);
    if (found != null) return found;
  }
  return null;
}
