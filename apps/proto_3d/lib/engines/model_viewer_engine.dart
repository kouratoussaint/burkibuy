import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'engine.dart';

/// Candidat 1 : model_viewer_plus (composant web `<model-viewer>` dans une WebView Android).
///
/// Les mesures sont faites dans la page : `requestAnimationFrame` compte les images de la
/// WebView, et les messages remontent par le canal JavaScript « Mesure ».
class ModelViewerEngineView extends StatefulWidget {
  const ModelViewerEngineView({super.key, required this.onReady, required this.onError});

  final ValueChanged<EngineController> onReady;
  final ValueChanged<Object> onError;

  @override
  State<ModelViewerEngineView> createState() => _ModelViewerEngineViewState();
}

const _script = r'''
(function () {
  const mv = document.getElementById('mv');
  const post = (o) => Mesure.postMessage(JSON.stringify(o));
  const afterFrames = (n, cb) => (n <= 0 ? cb() : requestAnimationFrame(() => afterFrames(n - 1, cb)));
  mv.addEventListener('load', () => afterFrames(2, () => post({ type: 'ready', ua: navigator.userAgent })));
  mv.addEventListener('error', (e) => post({ type: 'error', message: 'chargement : ' + JSON.stringify(e.detail || {}) }));
  window.mmRotate = function (ms) {
    mv.autoRotateDelay = 0;
    mv.rotationPerSecond = '90deg';
    mv.autoRotate = true;
    let frames = 0, worst = 0, last = performance.now();
    const start = last;
    const tick = (now) => {
      frames++;
      worst = Math.max(worst, now - last);
      last = now;
      if (now - start < ms) requestAnimationFrame(tick);
      else { mv.autoRotate = false; post({ type: 'fps', frames, ms: now - start, worst }); }
    };
    requestAnimationFrame(tick);
  };
  window.mmTexture = async function (id, url) {
    try {
      const texture = await mv.createTexture(url);
      mv.model.materials[0].pbrMetallicRoughness.baseColorTexture.setTexture(texture);
      afterFrames(2, () => post({ type: 'texture', id }));
    } catch (e) {
      post({ type: 'error', id, message: String(e) });
    }
  };
})();
''';

class _ModelViewerEngineViewState extends State<ModelViewerEngineView> implements EngineController {
  WebViewController? _web;
  bool _ready = false;
  String? _userAgent;
  Completer<FpsSample>? _fps;
  final _textures = <int, Completer<void>>{};
  int _nextTexture = 0;

  @override
  EngineKind get kind => EngineKind.modelViewer;

  @override
  bool get wantsPng => true;

  @override
  Map<String, Object?> get details => {'webview': _userAgent};

  void _onMessage(JavaScriptMessage message) {
    final data = jsonDecode(message.message) as Map<String, dynamic>;
    switch (data['type']) {
      case 'ready':
        _userAgent = data['ua'] as String?;
        if (!_ready) {
          _ready = true;
          widget.onReady(this);
        }
      case 'fps':
        _fps?.complete(
          FpsSample(
            frames: (data['frames'] as num).toInt(),
            elapsedMs: (data['ms'] as num).toDouble(),
            worstFrameMs: (data['worst'] as num).toDouble(),
            method: 'requestAnimationFrame dans la WebView',
          ),
        );
        _fps = null;
      case 'texture':
        _textures.remove(data['id'])?.complete();
      case 'error':
        final id = data['id'];
        final error = StateError('model-viewer : ${data['message']}');
        if (id is int && _textures.containsKey(id)) {
          _textures.remove(id)!.completeError(error);
        } else if (!_ready) {
          widget.onError(error);
        }
    }
  }

  @override
  Future<FpsSample> measureRotation(Duration duration) async {
    final completer = _fps = Completer<FpsSample>();
    await _web!.runJavaScript('mmRotate(${duration.inMilliseconds})');
    return completer.future.timeout(duration + const Duration(seconds: 10));
  }

  @override
  Future<void> applyTexture(Uint8List bytes, int width, int height) async {
    final id = _nextTexture++;
    final completer = _textures[id] = Completer<void>();
    await _web!.runJavaScript('mmTexture($id, "data:image/png;base64,${base64Encode(bytes)}")');
    return completer.future.timeout(const Duration(seconds: 20));
  }

  @override
  Widget build(BuildContext context) {
    return ModelViewer(
      id: 'mv',
      src: 'assets/tshirt.glb',
      backgroundColor: const Color(0xFFEDEDED),
      cameraControls: true,
      disableZoom: true,
      disablePan: true,
      autoRotate: false,
      loading: Loading.eager,
      interactionPrompt: InteractionPrompt.none,
      relatedJs: _script,
      javascriptChannels: {JavascriptChannel('Mesure', onMessageReceived: _onMessage)},
      onWebViewCreated: (controller) => _web = controller,
    );
  }
}
