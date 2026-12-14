import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:thermion_flutter/thermion_flutter.dart' as t;

import 'engine.dart';

/// Thermion est présent dans cette version (APK arm64).
const thermionAvailable = true;

/// Candidat 2 : Thermion 0.8 (moteur Filament natif, Android arm64 uniquement).
///
/// La texture est envoyée en RGBA 8 bits bruts (pas de PNG). La fluidité est comptée en
/// images Flutter pendant la rotation : la vue Thermion est une texture composée par
/// Flutter à chaque image.
class ThermionEngineView extends StatefulWidget {
  const ThermionEngineView({super.key, required this.onReady, required this.onError});

  final ValueChanged<EngineController> onReady;
  final ValueChanged<Object> onError;

  @override
  State<ThermionEngineView> createState() => _ThermionEngineViewState();
}

class _ThermionEngineViewState extends State<ThermionEngineView>
    with SingleTickerProviderStateMixin
    implements EngineController {
  t.ThermionViewer? _viewer;
  t.ThermionAsset? _asset;
  t.MaterialInstance? _material;
  t.Texture? _texture;
  t.TextureSampler? _sampler;
  late final Ticker _ticker = createTicker(_onTick);
  t.InputHandler? _input;

  // Rotation en cours.
  Duration? _lastTick;
  int _frames = 0;
  double _worstMs = 0;
  bool _transformPending = false;
  double _angle = 0;

  @override
  EngineKind get kind => EngineKind.thermion;

  @override
  bool get wantsPng => false;

  @override
  Map<String, Object?> get details => {'thermion': '0.8.0'};

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
      final viewer = await t.ThermionFlutterPlugin.createViewer();
      _viewer = viewer;
      await viewer.setPostProcessing(true);
      await viewer.setBackgroundColor(0.93, 0.93, 0.93, 1);
      await viewer.addDirectLight(
        t.DirectLight.sun(intensity: 90000, castShadows: false, direction: t.Vector3(0.3, -0.4, -1).normalized()),
      );
      await viewer.addDirectLight(
        t.DirectLight.sun(intensity: 45000, castShadows: false, direction: t.Vector3(-0.3, -0.2, 1).normalized()),
      );
      final asset = await viewer.loadGltf('assets/tshirt.glb');
      _asset = asset;
      _material = await _findMaterial(asset);
      final camera = await viewer.getActiveCamera();
      await camera.lookAt(t.Vector3(0, 0, 1.6));
      if (!mounted) return;
      setState(() {});
      await SchedulerBinding.instance.endOfFrame;
      await SchedulerBinding.instance.endOfFrame;
      if (mounted) widget.onReady(this);
    } on Object catch (error) {
      if (mounted) widget.onError(error);
    }
  }

  /// Le matériau du tissu est sur l'entité du maillage, pas forcément à la racine du glTF.
  Future<t.MaterialInstance> _findMaterial(t.ThermionAsset asset) async {
    final candidates = [asset.entity, ...await asset.getChildEntities()];
    for (final entity in candidates) {
      try {
        return await asset.getMaterialInstanceAt(entity: entity);
      } on Object {
        continue;
      }
    }
    throw StateError('Thermion : matériau du tee-shirt introuvable');
  }

  void _onTick(Duration elapsed) {
    final last = _lastTick;
    if (last != null) {
      _frames++;
      _worstMs = math.max(_worstMs, (elapsed - last).inMicroseconds / 1000);
    }
    _lastTick = elapsed;
    _angle = elapsed.inMicroseconds / 1e6 * math.pi / 2; // 90°/s, comme model-viewer.
    if (!_transformPending) {
      _transformPending = true;
      unawaited(_asset!.setTransform(t.Matrix4.rotationY(_angle)).whenComplete(() => _transformPending = false));
    }
  }

  @override
  Future<FpsSample> measureRotation(Duration duration) async {
    _frames = 0;
    _worstMs = 0;
    _lastTick = null;
    final watch = Stopwatch()..start();
    _ticker.start();
    await Future<void>.delayed(duration);
    _ticker.stop();
    watch.stop();
    return FpsSample(
      frames: _frames,
      elapsedMs: watch.elapsedMicroseconds / 1000,
      worstFrameMs: _worstMs,
      method: 'images Flutter (texture Thermion composée à chaque image)',
    );
  }

  @override
  Future<void> applyTexture(Uint8List bytes, int width, int height) async {
    final app = t.FilamentApp.instance!;
    final previous = (_texture, _sampler);
    final texture = await app.createTexture(width, height, textureFormat: t.TextureFormat.SRGB8_A8);
    await texture.setImage(0, bytes, width, height, t.PixelDataFormat.RGBA, t.PixelDataType.UBYTE);
    final sampler = await app.createTextureSampler();
    await _material!.setParameterTexture('baseColorMap', texture, sampler);
    _texture = texture;
    _sampler = sampler;
    await SchedulerBinding.instance.endOfFrame;
    await SchedulerBinding.instance.endOfFrame;
    // L'ancienne texture n'est libérée qu'une fois la nouvelle affichée.
    await previous.$1?.destroy();
    await previous.$2?.dispose();
  }

  @override
  void dispose() {
    _ticker.dispose();
    final viewer = _viewer;
    if (viewer != null) unawaited(viewer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewer = _viewer;
    if (viewer == null || _asset == null) return const Center(child: CircularProgressIndicator());
    // Orbite au doigt (caméra), en plus de la rotation automatique du modèle pendant les mesures.
    return t.ThermionListenerWidget(
      inputHandler: _input ??= t.DelegateInputHandler.fixedOrbit(viewer),
      child: t.ThermionWidget(viewer: viewer),
    );
  }
}
